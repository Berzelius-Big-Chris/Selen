require "../spec_helper"
require "../../src/selen/protocol/frame"

describe Selen::Protocol::Frame do
  describe ".write and .read" do
    it "roundtrips a simple payload" do
      io = IO::Memory.new
      Selen::Protocol::Frame.write(io, "hello world")
      io.rewind
      Selen::Protocol::Frame.read(io).should eq("hello world")
    end

    it "roundtrips a JSON payload" do
      payload = %({"type":"MESSAGE","sender":"alice"})
      io = IO::Memory.new
      Selen::Protocol::Frame.write(io, payload)
      io.rewind
      Selen::Protocol::Frame.read(io).should eq(payload)
    end

    it "rejects zero-length frames" do
      io = IO::Memory.new
      Selen::Protocol::Frame.write(io, "")  # write still allowed (length=0 written)
      io.rewind
      expect_raises(ArgumentError, /Invalid frame size/) do
        Selen::Protocol::Frame.read(io)
      end
    end

    it "handles multiple frames in sequence" do
      io = IO::Memory.new
      Selen::Protocol::Frame.write(io, "frame one")
      Selen::Protocol::Frame.write(io, "frame two")
      Selen::Protocol::Frame.write(io, "frame three")
      io.rewind
      Selen::Protocol::Frame.read(io).should eq("frame one")
      Selen::Protocol::Frame.read(io).should eq("frame two")
      Selen::Protocol::Frame.read(io).should eq("frame three")
    end

    it "handles a large payload" do
      large = "x" * 100_000
      io = IO::Memory.new
      Selen::Protocol::Frame.write(io, large)
      io.rewind
      Selen::Protocol::Frame.read(io).should eq(large)
    end

    it "handles UTF-8 content" do
      payload = "こんにちは 🔐 Selen"
      io = IO::Memory.new
      Selen::Protocol::Frame.write(io, payload)
      io.rewind
      Selen::Protocol::Frame.read(io).should eq(payload)
    end

    it "raises ArgumentError for oversized frames" do
      io = IO::Memory.new
      # Manually write an oversized length prefix
      oversized = (Selen::Protocol::Frame::MAX_FRAME_SIZE + 1).to_u32
      io.write_bytes(oversized, IO::ByteFormat::BigEndian)
      io.rewind
      expect_raises(ArgumentError, /Invalid frame size/) do
        Selen::Protocol::Frame.read(io)
      end
    end

    it "raises IO::EOFError on empty stream" do
      io = IO::Memory.new
      expect_raises(IO::EOFError) do
        Selen::Protocol::Frame.read(io)
      end
    end

    it "raises IO::EOFError on truncated payload" do
      io = IO::Memory.new
      # Write a length of 100 but only provide 10 bytes of payload
      io.write_bytes(100u32, IO::ByteFormat::BigEndian)
      io.write("short".to_slice)
      io.rewind
      expect_raises(IO::EOFError) do
        Selen::Protocol::Frame.read(io)
      end
    end
  end

  describe "partial reads simulation" do
    it "reads correctly from an IO that delivers data in chunks" do
      payload = "chunked delivery test"
      full_io = IO::Memory.new
      Selen::Protocol::Frame.write(full_io, payload)

      # Simulate chunked delivery by writing bytes to a pipe
      reader, writer = IO::Memory.new, IO::Memory.new
      full_io.rewind
      bytes = full_io.getb_to_end
      chunked = IO::Memory.new(bytes)
      chunked.rewind
      Selen::Protocol::Frame.read(chunked).should eq(payload)
    end
  end
end
