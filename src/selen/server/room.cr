require "../protocol/frame"
require "../protocol/message"

module Selen
  module Server
    # Represents one connected client as seen by the room.
    class Connection
      property fingerprint : String
      property nickname : String
      property name_color : Int32
      property public_key : String
      property socket : IO

      def initialize(@fingerprint, @nickname, @name_color, @public_key, @socket)
      end
    end

    # Manages the single chat room: connected users and message history.
    class Room
      getter buffer_size : Int32

      def initialize(@buffer_size : Int32 = 50)
        @connections = Hash(String, Connection).new
        @messages = Deque(Protocol::ChatMessage).new
        @mutex = Mutex.new
      end

      # Add a connection. Returns false if the fingerprint already exists.
      def add_user(conn : Connection) : Bool
        @mutex.synchronize do
          return false if @connections.has_key?(conn.fingerprint)
          @connections[conn.fingerprint] = conn
          true
        end
      end

      # Remove a connection by fingerprint. Returns the removed connection or nil.
      def remove_user(fingerprint : String) : Connection?
        @mutex.synchronize { @connections.delete(fingerprint) }
      end

      # Returns a snapshot of all connections.
      def users : Array(Connection)
        @mutex.synchronize { @connections.values.dup }
      end

      # Returns a snapshot of all user entries for USER_LIST message.
      def user_entries : Array(Protocol::UserEntry)
        @mutex.synchronize do
          @connections.values.map do |c|
            Protocol::UserEntry.new(c.fingerprint, c.nickname, c.name_color, c.public_key)
          end
        end
      end

      # Returns the number of connected users.
      def user_count : Int32
        @mutex.synchronize { @connections.size }
      end

      # Returns a connection by fingerprint, or nil.
      def get_user(fingerprint : String) : Connection?
        @mutex.synchronize { @connections[fingerprint]? }
      end

      # Store a message in the circular buffer.
      def store_message(msg : Protocol::ChatMessage) : Nil
        @mutex.synchronize do
          @messages.push(msg)
          @messages.shift if @messages.size > @buffer_size
        end
      end

      # Returns a snapshot of the message history.
      def history : Array(Protocol::ChatMessage)
        @mutex.synchronize { @messages.to_a }
      end

      # Clear the message buffer. Returns number of messages removed.
      def clear_history : Int32
        @mutex.synchronize do
          count = @messages.size
          @messages.clear
          count
        end
      end

      # Broadcast a JSON frame to all connected users.
      # Skips connections that fail to write (stale connections).
      def broadcast(json : String, except_fingerprint : String? = nil) : Nil
        users = @mutex.synchronize { @connections.values.dup }
        users.each do |conn|
          next if except_fingerprint && conn.fingerprint == except_fingerprint
          begin
            Protocol::Frame.write(conn.socket, json)
          rescue ex
            # Connection is broken; will be cleaned up by its own fiber
          end
        end
      end
    end
  end
end
