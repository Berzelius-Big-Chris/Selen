require "socket"
require "log"
require "./config"
require "./room"
require "./connection"
require "./history_store"
require "../version"
require "../crypto/pgp"

module Selen
  module Server
    class SelenServer
      @server : TCPServer?

      def initialize(@config : Config)
        @room = Room.new(@config.message_buffer_size)
        @running = false
        @log = Log.for("selen.server", level: log_level_for(@config.log_level))
        load_history
      end

      def run : Nil
        setup_signal_handlers
        serve
      end

      # Blocking accept loop without signal handlers — safe to call from tests.
      def serve : Nil
        Crypto::PGP.ensure_homedir

        server = TCPServer.new(@config.bind, @config.port)
        @server = server
        @running = true

        @log.info { "Selen server \"#{@config.server_name}\" listening on #{@config.bind}:#{@config.port}" }
        if @config.admin_fingerprint.empty?
          @log.warn { "No admin_fingerprint set — /clear will be unavailable" }
        else
          @log.info { "Admin: #{fmt_fp(@config.admin_fingerprint)}" }
        end

        while @running
          client = server.accept? || break
          spawn handle_client(client)
        end
      rescue ex : Socket::BindError
        STDERR.puts "Cannot bind to #{@config.bind}:#{@config.port}: #{ex.message}"
        exit 1
      end

      # Stop the server (safe to call from another fiber or thread).
      def stop : Nil
        @running = false
        @server.try(&.close) rescue nil
      end

      private def handle_client(socket : TCPSocket) : Nil
        socket.tcp_nodelay = true
        handler = ClientHandler.new(socket, @room, @config, @log)
        handler.handle
      rescue ex
        @log.error { "Unhandled connection error: #{ex.message}" }
        socket.close rescue nil
      end

      private def setup_signal_handlers : Nil
        Signal::INT.trap { shutdown }
        Signal::TERM.trap { shutdown }
      end

      private def shutdown : Nil
        return unless @running
        @running = false
        @log.info { "Shutting down..." }

        HistoryStore.save(@room.history)

        @room.broadcast(Protocol.error("Server shutting down"))
        @room.users.each { |u| u.socket.close rescue nil }

        @server.try(&.close) rescue nil
        exit 0
      end

      private def load_history : Nil
        msgs = HistoryStore.load
        msgs.each { |m| @room.store_message(m) }
        @log.info { "Loaded #{msgs.size} messages from history" } unless msgs.empty?
      end

      private def fmt_fp(fp : String) : String
        fp.upcase.gsub(/(.{4})(?=.)/, "\\1 ")
      end

      private def log_level_for(level : String) : Log::Severity
        case level.downcase
        when "debug" then Log::Severity::Debug
        when "warn"  then Log::Severity::Warn
        when "error" then Log::Severity::Error
        else              Log::Severity::Info
        end
      end
    end
  end
end
