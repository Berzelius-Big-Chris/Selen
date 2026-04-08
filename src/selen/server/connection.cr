require "socket"
require "../protocol/frame"
require "../protocol/message"
require "../crypto/pgp"
require "./room"
require "./history_store"

module Selen
  module Server
    # Handles a single client connection lifecycle.
    class ClientHandler
      PING_INTERVAL    = 30.seconds
      PONG_TIMEOUT     = 10.seconds

      MAX_NICK_LENGTH     =  32      # bytes
      MAX_PAYLOAD_SIZE    = 500_000  # 500 KB for encrypted body
      MAX_FINGERPRINT_LEN =  64      # bytes
      MAX_PUBLIC_KEY_LEN  = 32_768   # 32 KB for armored PGP key

      @conn : Connection?
      @message_timestamps = Deque(Time).new

      def initialize(@socket : TCPSocket, @room : Room, @config : Config, @log : Log)
        @running = true
        @awaiting_pong = false
        @last_pong = Time.utc
        @conn = nil
      end

      # Start handling the connection. Blocks until the client disconnects.
      def handle : Nil
        handshake_or_close || return
        run_loop
      ensure
        cleanup
      end

      private def handshake_or_close : Bool
        # Apply a read timeout so idle clients can't hold connections forever.
        if @config.handshake_timeout > 0
          @socket.read_timeout = @config.handshake_timeout.seconds
        end

        raw = Protocol::Frame.read(@socket)
        msg = Protocol.parse(raw)

        # Remove the handshake timeout; ping/pong handles keep-alive from here.
        @socket.read_timeout = nil

        unless msg["type"]?.try(&.as_s) == "HANDSHAKE"
          send_frame Protocol.error("First message must be HANDSHAKE")
          return false
        end

        fingerprint = msg["sender_fingerprint"]?.try(&.as_s) || ""
        # Some clients may include fingerprint in handshake directly
        # but typically it's derived from the public key import
        nickname = msg["nickname"]?.try(&.as_s) || "unknown"
        name_color = msg["name_color"]?.try(&.as_i) || 6
        public_key = msg["public_key"]?.try(&.as_s) || ""

        if nickname.empty? || public_key.empty?
          send_frame Protocol.error("HANDSHAKE requires nickname and public_key")
          return false
        end

        if nickname.bytesize > MAX_NICK_LENGTH
          send_frame Protocol.error("Nickname too long (max #{MAX_NICK_LENGTH} bytes)")
          return false
        end

        if public_key.bytesize > MAX_PUBLIC_KEY_LEN
          send_frame Protocol.error("Public key too large")
          return false
        end

        # Import the public key to get the canonical fingerprint
        begin
          Crypto::PGP.ensure_homedir
          fingerprint = Crypto::PGP.import_public_key(public_key)
        rescue ex
          # If crypto fails, use provided fingerprint or reject
          if fingerprint.empty?
            send_frame Protocol.error("Could not process public key: #{ex.message}")
            return false
          end
        end

        unless @config.whitelisted?(fingerprint)
          send_frame Protocol.error("Your fingerprint is not on this server's whitelist")
          @log.info { "Rejected connection from #{nickname} (#{fmt_fp(fingerprint)}) — not on whitelist" }
          return false
        end

        if @room.user_count >= @config.max_connections
          send_frame Protocol.error("Server full (max #{@config.max_connections} connections)")
          return false
        end

        @conn = Connection.new(fingerprint, nickname, name_color, public_key, @socket)

        # Register the user
        unless @room.add_user(@conn.not_nil!)
          send_frame Protocol.error("Fingerprint already connected")
          return false
        end

        @log.info { "User joined: #{nickname} (#{fmt_fp(fingerprint)})" }

        # Send WELCOME
        send_frame Protocol.welcome(@config.server_name, @config.admin_fingerprint)

        # Send USER_LIST (before broadcasting KEY_ANNOUNCE so they have keys)
        send_frame Protocol.user_list(@room.user_entries.reject { |u| u.fingerprint == fingerprint })

        # Send HISTORY
        history = @room.history
        unless history.empty?
          send_frame Protocol.history(history)
        end

        # Broadcast KEY_ANNOUNCE to all other users
        @room.broadcast(
          Protocol.key_announce("join", fingerprint, nickname, name_color, public_key),
          except_fingerprint: fingerprint
        )

        true
      rescue IO::TimeoutError
        @log.info { "Client timed out during handshake" }
        false
      rescue IO::EOFError | IO::Error
        false
      rescue ex
        @log.info { "Client rejected during handshake: #{ex.message}" }
        false
      end

      private def run_loop : Nil
        spawn { ping_loop }

        while @running
          raw = Protocol::Frame.read(@socket)
          msg = Protocol.parse(raw)
          handle_message(msg)
        end
      rescue IO::EOFError
        @log.info { "Client disconnected: #{@conn.try(&.nickname) || "unknown"}" }
      rescue ex : IO::Error
        @log.debug { "Connection IO error: #{ex.message}" }
      rescue ex
        @log.error { "Connection error: #{ex.message}" }
      end

      private def handle_message(msg : Hash(String, JSON::Any)) : Nil
        type = msg["type"]?.try(&.as_s) || ""
        conn = @conn

        case type
        when "MESSAGE"
          if rate_limited?
            send_frame Protocol.error("Rate limit exceeded")
            @log.warn { "Rate limit exceeded for #{conn.try(&.nickname) || "unknown"}" }
            @running = false
            return
          end
          handle_chat_message(msg, conn)
        when "PONG"
          @awaiting_pong = false
          @last_pong = Time.utc
        when "CLEAR"
          handle_clear(conn)
        when "PING"
          send_frame Protocol.pong
        else
          @log.warn { "Unknown message type from #{conn.try(&.nickname) || "unknown"}: #{type.inspect}" }
          send_frame Protocol.error("Unknown message type")
          @running = false
        end
      end

      # Returns true if the client has exceeded the per-second message limit.
      # Also records the current message timestamp when not limited.
      private def rate_limited? : Bool
        limit = @config.max_messages_per_second
        return false if limit <= 0

        now = Time.utc
        while !@message_timestamps.empty? && (now - @message_timestamps.first) > 1.second
          @message_timestamps.shift
        end
        return true if @message_timestamps.size >= limit
        @message_timestamps.push(now)
        false
      end

      private def handle_chat_message(msg : Hash(String, JSON::Any), conn : Connection?) : Nil
        return unless conn
        return unless payload = msg["payload"]?

        encrypted_body = payload["encrypted_body"]?.try(&.as_s) || ""
        return if encrypted_body.empty?

        if encrypted_body.bytesize > MAX_PAYLOAD_SIZE
          send_frame Protocol.error("Message payload too large (max #{MAX_PAYLOAD_SIZE} bytes)")
          @log.warn { "Oversized payload from #{conn.nickname} (#{encrypted_body.bytesize} bytes)" }
          @running = false
          return
        end

        recipient_fps = payload["recipient_fingerprints"]?.try(&.as_a.map(&.as_s)) || [] of String

        chat_msg = Protocol::ChatMessage.new(
          conn.fingerprint,
          conn.nickname,
          conn.name_color,
          Protocol::MessagePayload.new(encrypted_body, recipient_fps)
        )

        @room.store_message(chat_msg)
        @room.broadcast(chat_msg.to_json)
        HistoryStore.save(@room.history)
      end

      private def handle_clear(conn : Connection?) : Nil
        return unless conn

        if conn.fingerprint.upcase == @config.admin_fingerprint.upcase && !@config.admin_fingerprint.empty?
          count = @room.clear_history
          HistoryStore.delete
          @log.info { "History cleared by #{conn.nickname} (#{count} messages removed)" }
          @room.broadcast(Protocol.clear_ack(conn.fingerprint))
        else
          send_frame Protocol.error("Not authorized: admin only")
        end
      end

      private def ping_loop : Nil
        while @running
          sleep PING_INTERVAL

          if @awaiting_pong && Time.utc - @last_pong > PONG_TIMEOUT
            @log.info { "Ping timeout for #{@conn.try(&.nickname) || "unknown"}" }
            @running = false
            @socket.close rescue nil
            return
          end

          @awaiting_pong = true
          send_frame Protocol.ping
        end
      end

      private def cleanup : Nil
        @running = false

        # Authenticated users need room cleanup and leave broadcast.
        if conn = @conn
          @room.remove_user(conn.fingerprint)
          @log.info { "User left: #{conn.nickname} (#{fmt_fp(conn.fingerprint)})" }
          @room.broadcast(
            Protocol.key_announce("leave", conn.fingerprint, conn.nickname, conn.name_color)
          )
        end

        # Always close the socket — even when the handshake never completed.
        @socket.close rescue nil
      end

      private def send_frame(json : String) : Nil
        Protocol::Frame.write(@socket, json)
      rescue ex
        @log.debug { "Failed to send frame: #{ex.message}" }
      end

      # Format a fingerprint in groups of 4 characters for log readability.
      private def fmt_fp(fp : String) : String
        fp.upcase.gsub(/(.{4})(?=.)/, "\\1 ")
      end
    end
  end
end
