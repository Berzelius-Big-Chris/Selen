require "../spec_helper"
require "../../src/selen/protocol/message"

describe Selen::Protocol do
  describe ".handshake" do
    it "produces valid JSON with correct fields" do
      json = Selen::Protocol.handshake("alice", 6, "-----BEGIN PGP PUBLIC KEY BLOCK-----")
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("HANDSHAKE")
      msg["nickname"].as_s.should eq("alice")
      msg["name_color"].as_i.should eq(6)
      msg["public_key"].as_s.should eq("-----BEGIN PGP PUBLIC KEY BLOCK-----")
    end
  end

  describe ".welcome" do
    it "produces valid JSON with server info" do
      json = Selen::Protocol.welcome("Test Server", "ABCD1234", "Welcome!")
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("WELCOME")
      msg["server_name"].as_s.should eq("Test Server")
      msg["admin_fingerprint"].as_s.should eq("ABCD1234")
      msg["motd"].as_s.should eq("Welcome!")
    end

    it "uses empty motd by default" do
      json = Selen::Protocol.welcome("Server", "FP")
      msg = JSON.parse(json)
      msg["motd"].as_s.should eq("")
    end
  end

  describe ".key_announce" do
    it "produces join event with public key" do
      json = Selen::Protocol.key_announce("join", "FP123", "bob", 2, "armor")
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("KEY_ANNOUNCE")
      msg["event"].as_s.should eq("join")
      msg["fingerprint"].as_s.should eq("FP123")
      msg["nickname"].as_s.should eq("bob")
      msg["name_color"].as_i.should eq(2)
      msg["public_key"].as_s.should eq("armor")
    end

    it "produces leave event without public key" do
      json = Selen::Protocol.key_announce("leave", "FP123", "bob", 2)
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("KEY_ANNOUNCE")
      msg["event"].as_s.should eq("leave")
      msg["public_key"]?.should be_nil
    end
  end

  describe ".user_list" do
    it "produces valid JSON with user entries" do
      users = [
        Selen::Protocol::UserEntry.new("FP1", "alice", 6, "key1"),
        Selen::Protocol::UserEntry.new("FP2", "bob", 2, "key2"),
      ]
      json = Selen::Protocol.user_list(users)
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("USER_LIST")
      arr = msg["users"].as_a
      arr.size.should eq(2)
      arr[0]["fingerprint"].as_s.should eq("FP1")
      arr[0]["nickname"].as_s.should eq("alice")
      arr[1]["name_color"].as_i.should eq(2)
    end

    it "handles empty user list" do
      json = Selen::Protocol.user_list([] of Selen::Protocol::UserEntry)
      msg = JSON.parse(json)
      msg["users"].as_a.should be_empty
    end
  end

  describe ".message" do
    it "produces valid JSON with all fields" do
      json = Selen::Protocol.message("FP1", "alice", 6, "encrypted", ["FP1", "FP2"])
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("MESSAGE")
      msg["sender_fingerprint"].as_s.should eq("FP1")
      msg["sender_nick"].as_s.should eq("alice")
      msg["sender_color"].as_i.should eq(6)
      msg["payload"]["encrypted_body"].as_s.should eq("encrypted")
      msg["payload"]["recipient_fingerprints"].as_a.map(&.as_s).should eq(["FP1", "FP2"])
    end

    it "includes an ISO 8601 timestamp" do
      json = Selen::Protocol.message("FP1", "alice", 6, "enc", ["FP1"])
      msg = JSON.parse(json)
      ts = msg["timestamp"].as_s
      ts.should match(/\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z/)
    end
  end

  describe ".history" do
    it "produces valid JSON with message array" do
      chat = Selen::Protocol::ChatMessage.new(
        "FP1", "alice", 6,
        Selen::Protocol::MessagePayload.new("enc", ["FP1"])
      )
      json = Selen::Protocol.history([chat])
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("HISTORY")
      msg["messages"].as_a.size.should eq(1)
      msg["messages"][0]["sender_nick"].as_s.should eq("alice")
    end

    it "handles empty history" do
      json = Selen::Protocol.history([] of Selen::Protocol::ChatMessage)
      msg = JSON.parse(json)
      msg["messages"].as_a.should be_empty
    end
  end

  describe ".clear" do
    it "produces valid CLEAR message" do
      json = Selen::Protocol.clear
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("CLEAR")
    end
  end

  describe ".clear_ack" do
    it "produces valid CLEAR_ACK message" do
      json = Selen::Protocol.clear_ack("FP1")
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("CLEAR_ACK")
      msg["cleared_by"].as_s.should eq("FP1")
    end
  end

  describe ".error" do
    it "produces valid ERROR message" do
      json = Selen::Protocol.error("Not authorized")
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("ERROR")
      msg["message"].as_s.should eq("Not authorized")
    end
  end

  describe ".ping and .pong" do
    it "produces valid PING message" do
      json = Selen::Protocol.ping
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("PING")
    end

    it "produces valid PONG message" do
      json = Selen::Protocol.pong
      msg = JSON.parse(json)
      msg["type"].as_s.should eq("PONG")
    end
  end

  describe ".parse" do
    it "parses valid JSON into a Hash" do
      result = Selen::Protocol.parse(%({"type":"PING"}))
      result["type"].as_s.should eq("PING")
    end

    it "raises ArgumentError on invalid JSON" do
      expect_raises(ArgumentError, /Invalid JSON/) do
        Selen::Protocol.parse("not json {{{")
      end
    end

    it "raises ArgumentError on empty string" do
      expect_raises(ArgumentError, /Invalid JSON/) do
        Selen::Protocol.parse("")
      end
    end
  end

  describe "ChatMessage serialization" do
    it "roundtrips through JSON" do
      payload = Selen::Protocol::MessagePayload.new("encrypted_body", ["FP1", "FP2"])
      msg = Selen::Protocol::ChatMessage.new("FP1", "alice", 6, payload)
      json = msg.to_json
      parsed = JSON.parse(json)
      parsed["type"].as_s.should eq("MESSAGE")
      parsed["sender_nick"].as_s.should eq("alice")
      parsed["payload"]["encrypted_body"].as_s.should eq("encrypted_body")
    end
  end
end
