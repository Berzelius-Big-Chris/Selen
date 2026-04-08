require "socket"
require "../protocol/frame"
require "../protocol/message"
require "../crypto/pgp"
require "../crypto/keyring"
require "../crypto/session_key"
require "./config"

module Selen
  module Client
    # Manages the network connection to a Selen server.
    # Runs two fibers: one for reading (recv_loop), one called from the UI for writing.
    class ServerConnection
      getter server_name : String = "Unknown"
      getter admin_fingerprint : String = ""
      getter connected : Bool = false

      @socket : TCPSocket? = nil
      @on_message : Proc(Hash(String, JSON::Any), Nil)?
      @on_disconnect : Proc(Nil)?

      def initialize(@config : Config, @keyring : Crypto::Keyring,
                     @session : Crypto::SessionKey)
      end

      def on_message(&block : Hash(String, JSON::Any) -> Nil) : Nil
        @on_message = block
      end

      def on_disconnect(&block : -> Nil) : Nil
        @on_disconnect = block
      end

      def connect(host : String, port : Int32) : Nil
        # 3-second timeout so the UI doesn't freeze on unreachable hosts.
        @socket = TCPSocket.new(host, port, connect_timeout: 3.seconds)
        @socket.not_nil!.tcp_nodelay = true
        @connected = true
        send_handshake
        spawn recv_loop
      end

      def disconnect : Nil
        @connected = false
        @socket.try(&.close) rescue nil
      end

      def send_message(plaintext : String) : Nil
        return unless @connected
        socket = @socket || return

        fps = @session.recipient_fingerprints
        if fps.empty?
          raise "No recipients available"
        end

        encrypted = Crypto::PGP.encrypt_and_sign(
          plaintext,
          fps,
          @config.pgp_fingerprint
        )

        json = Protocol.message(
          @config.pgp_fingerprint,
          @config.nickname,
          @config.name_color,
          encrypted,
          fps
        )

        Protocol::Frame.write(socket, json)
      end

      def send_raw(json : String) : Nil
        return unless @connected
        socket = @socket || return
        Protocol::Frame.write(socket, json)
      end

      private def send_handshake : Nil
        socket = @socket || return

        public_key = Crypto::PGP.export_public_key(@config.pgp_fingerprint)
        json = Protocol.handshake(@config.nickname, @config.name_color, public_key)
        Protocol::Frame.write(socket, json)
      end

      private def recv_loop : Nil
        socket = @socket || return

        while @connected
          raw = Protocol::Frame.read(socket)
          msg = Protocol.parse(raw)
          process_server_message(msg)
        end
      rescue IO::EOFError
        @connected = false
        @on_disconnect.try(&.call)
      rescue IO::Error
        @connected = false
        @on_disconnect.try(&.call)
      rescue ex
        @connected = false
        @on_disconnect.try(&.call)
      end

      private def process_server_message(msg : Hash(String, JSON::Any)) : Nil
        type = msg["type"]?.try(&.as_s) || ""

        case type
        when "WELCOME"
          @server_name = msg["server_name"]?.try(&.as_s) || "Unknown"
          @admin_fingerprint = msg["admin_fingerprint"]?.try(&.as_s) || ""

        when "USER_LIST"
          users = msg["users"]?.try(&.as_a) || [] of JSON::Any
          fps = [] of String
          users.each do |u|
            fp = u["fingerprint"]?.try(&.as_s) || ""
            nick = u["nickname"]?.try(&.as_s) || "unknown"
            color = u["name_color"]?.try(&.as_i) || 6
            pk = u["public_key"]?.try(&.as_s) || ""
            next if fp.empty? || pk.empty?
            begin
              @keyring.add(nick, color, pk)
              fps << fp
            rescue ex
              # Skip keys that fail to import
            end
          end
          @session.replace(fps)

        when "KEY_ANNOUNCE"
          event = msg["event"]?.try(&.as_s) || ""
          fp = msg["fingerprint"]?.try(&.as_s) || ""
          nick = msg["nickname"]?.try(&.as_s) || "unknown"
          color = msg["name_color"]?.try(&.as_i) || 6
          pk = msg["public_key"]?.try(&.as_s)

          if event == "join" && pk
            begin
              @keyring.add(nick, color, pk)
              @session.add(fp)
            rescue ex
              # Skip
            end
          elsif event == "leave"
            @keyring.remove(fp)
            @session.remove(fp)
          end

        when "PING"
          send_raw(Protocol.pong)

        end

        # Dispatch to UI handler for display
        @on_message.try(&.call(msg))
      end
    end
  end
end
