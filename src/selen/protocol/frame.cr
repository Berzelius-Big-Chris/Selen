require "io"

module Selen
  module Protocol
    # Handles length-prefixed framing over a stream IO.
    # Format: [4-byte UInt32 big-endian length][JSON payload bytes]
    module Frame
      MAX_FRAME_SIZE = 1_048_576  # 1 MB — sufficient for any PGP chat message

      # Write a single frame to io.
      def self.write(io : IO, payload : String) : Nil
        bytes = payload.to_slice
        size = bytes.size.to_u32
        io.write_bytes(size, IO::ByteFormat::BigEndian)
        io.write(bytes)
        io.flush
      end

      # Read a single frame from io.
      # Returns the payload string, or raises IO::EOFError on closed connection.
      def self.read(io : IO) : String
        size = io.read_bytes(UInt32, IO::ByteFormat::BigEndian)

        if size == 0 || size > MAX_FRAME_SIZE
          raise ArgumentError.new("Invalid frame size: #{size} (max #{MAX_FRAME_SIZE})")
        end

        buf = Bytes.new(size)
        io.read_fully(buf)
        String.new(buf)
      end
    end
  end
end
