require "../spec_helper"
require "../../src/selen/server/room"

# Helper to create a mock connection with an IO::Memory socket
def make_conn(fp : String, nick : String, color : Int32 = 6) : {Selen::Server::Connection, IO::Memory}
  io = IO::Memory.new
  conn = Selen::Server::Connection.new(fp, nick, color, "public_key_#{fp}", io)
  {conn, io}
end

describe Selen::Server::Room do
  describe "#add_user and #users" do
    it "adds a user and they appear in the user list" do
      room = Selen::Server::Room.new
      conn, _ = make_conn("FP1", "alice")
      room.add_user(conn).should be_true
      room.user_count.should eq(1)
      room.users.map(&.fingerprint).should contain("FP1")
    end

    it "returns false when the same fingerprint connects twice" do
      room = Selen::Server::Room.new
      conn1, _ = make_conn("FP1", "alice")
      conn2, _ = make_conn("FP1", "alice_dup")
      room.add_user(conn1).should be_true
      room.add_user(conn2).should be_false
      room.user_count.should eq(1)
    end

    it "can add multiple users" do
      room = Selen::Server::Room.new
      conn1, _ = make_conn("FP1", "alice")
      conn2, _ = make_conn("FP2", "bob")
      conn3, _ = make_conn("FP3", "charlie")
      room.add_user(conn1)
      room.add_user(conn2)
      room.add_user(conn3)
      room.user_count.should eq(3)
    end
  end

  describe "#remove_user" do
    it "removes a user by fingerprint" do
      room = Selen::Server::Room.new
      conn, _ = make_conn("FP1", "alice")
      room.add_user(conn)
      removed = room.remove_user("FP1")
      removed.should_not be_nil
      removed.not_nil!.nickname.should eq("alice")
      room.user_count.should eq(0)
    end

    it "returns nil for unknown fingerprint" do
      room = Selen::Server::Room.new
      room.remove_user("NONEXISTENT").should be_nil
    end
  end

  describe "#get_user" do
    it "returns the connection for a known fingerprint" do
      room = Selen::Server::Room.new
      conn, _ = make_conn("FP1", "alice")
      room.add_user(conn)
      room.get_user("FP1").should_not be_nil
      room.get_user("FP1").not_nil!.nickname.should eq("alice")
    end

    it "returns nil for unknown fingerprint" do
      room = Selen::Server::Room.new
      room.get_user("UNKNOWN").should be_nil
    end
  end

  describe "message buffer" do
    it "stores messages and returns them as history" do
      room = Selen::Server::Room.new(buffer_size: 10)
      msg = Selen::Protocol::ChatMessage.new(
        "FP1", "alice", 6,
        Selen::Protocol::MessagePayload.new("enc", ["FP1"])
      )
      room.store_message(msg)
      history = room.history
      history.size.should eq(1)
      history.first.sender_nick.should eq("alice")
    end

    it "keeps only the last N messages when buffer is full" do
      room = Selen::Server::Room.new(buffer_size: 50)
      60.times do |i|
        msg = Selen::Protocol::ChatMessage.new(
          "FP1", "msg#{i}", 6,
          Selen::Protocol::MessagePayload.new("enc#{i}", ["FP1"])
        )
        room.store_message(msg)
      end
      room.history.size.should eq(50)
      # Last 50 messages: msg10 through msg59
      room.history.first.sender_nick.should eq("msg10")
      room.history.last.sender_nick.should eq("msg59")
    end

    it "respects custom buffer size" do
      room = Selen::Server::Room.new(buffer_size: 5)
      10.times do |i|
        msg = Selen::Protocol::ChatMessage.new(
          "FP1", "m#{i}", 6,
          Selen::Protocol::MessagePayload.new("e", ["FP1"])
        )
        room.store_message(msg)
      end
      room.history.size.should eq(5)
    end
  end

  describe "#clear_history" do
    it "empties the buffer and returns the count" do
      room = Selen::Server::Room.new
      5.times do |i|
        msg = Selen::Protocol::ChatMessage.new(
          "FP1", "alice", 6,
          Selen::Protocol::MessagePayload.new("enc#{i}", ["FP1"])
        )
        room.store_message(msg)
      end
      count = room.clear_history
      count.should eq(5)
      room.history.should be_empty
    end

    it "returns 0 on empty buffer" do
      room = Selen::Server::Room.new
      room.clear_history.should eq(0)
    end
  end

  describe "#broadcast" do
    it "sends a frame to all connected users" do
      room = Selen::Server::Room.new
      conn1, io1 = make_conn("FP1", "alice")
      conn2, io2 = make_conn("FP2", "bob")
      conn3, io3 = make_conn("FP3", "charlie")
      room.add_user(conn1)
      room.add_user(conn2)
      room.add_user(conn3)

      room.broadcast(%({"type":"PING"}))

      # Each IO should have a frame written to it
      [io1, io2, io3].each do |io|
        io.rewind
        frame = Selen::Protocol::Frame.read(io)
        JSON.parse(frame)["type"].as_s.should eq("PING")
      end
    end

    it "skips a fingerprint when except_fingerprint is set" do
      room = Selen::Server::Room.new
      conn1, io1 = make_conn("FP1", "alice")
      conn2, io2 = make_conn("FP2", "bob")
      room.add_user(conn1)
      room.add_user(conn2)

      room.broadcast(%({"type":"PING"}), except_fingerprint: "FP1")

      io1.rewind
      io1.size.should eq(0)  # Nothing written to FP1

      io2.rewind
      frame = Selen::Protocol::Frame.read(io2)
      JSON.parse(frame)["type"].as_s.should eq("PING")
    end

    it "handles broken connections gracefully" do
      room = Selen::Server::Room.new
      # Create a connection with a closed IO
      bad_io = IO::Memory.new
      bad_io.close
      bad_conn = Selen::Server::Connection.new("FP_BAD", "ghost", 6, "key", bad_io)
      room.add_user(bad_conn)

      good_conn, good_io = make_conn("FP_GOOD", "alice")
      room.add_user(good_conn)

      # Should not raise even though FP_BAD has a broken socket
      room.broadcast(%({"type":"PING"}))

      good_io.rewind
      frame = Selen::Protocol::Frame.read(good_io)
      JSON.parse(frame)["type"].as_s.should eq("PING")
    end
  end

  describe "#user_entries" do
    it "returns UserEntry objects for all connected users" do
      room = Selen::Server::Room.new
      conn1, _ = make_conn("FP1", "alice", 6)
      conn2, _ = make_conn("FP2", "bob", 2)
      room.add_user(conn1)
      room.add_user(conn2)

      entries = room.user_entries
      entries.size.should eq(2)
      fps = entries.map(&.fingerprint)
      fps.should contain("FP1")
      fps.should contain("FP2")
    end
  end

  describe "concurrent access" do
    it "handles multiple fibers adding and removing users without crashing" do
      room = Selen::Server::Room.new
      done = Channel(Nil).new(40)

      # 20 fibers adding users
      20.times do |i|
        spawn do
          conn, _ = make_conn("CONCURRENT_FP#{i}", "user#{i}")
          room.add_user(conn)
          done.send(nil)
        end
      end

      # 20 fibers removing users
      20.times do |i|
        spawn do
          sleep 0.001.seconds
          room.remove_user("CONCURRENT_FP#{i}")
          done.send(nil)
        end
      end

      40.times { done.receive }

      # State should be consistent: size between 0 and 20
      room.user_count.should be >= 0
      room.user_count.should be <= 20
    end
  end
end
