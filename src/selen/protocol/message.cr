require "json"
require "./types"

module Selen
  module Protocol
    # Represents a user entry in USER_LIST
    struct UserEntry
      include JSON::Serializable

      property fingerprint : String
      property nickname : String
      property name_color : Int32
      property public_key : String

      def initialize(@fingerprint, @nickname, @name_color, @public_key)
      end
    end

    # Represents the encrypted payload inside a MESSAGE
    struct MessagePayload
      include JSON::Serializable

      property encrypted_body : String
      property recipient_fingerprints : Array(String)

      def initialize(@encrypted_body, @recipient_fingerprints)
      end
    end

    # A stored/transmitted chat message (the full MESSAGE envelope)
    struct ChatMessage
      include JSON::Serializable

      property type : String
      property timestamp : String
      property sender_fingerprint : String
      property sender_nick : String
      property sender_color : Int32
      property payload : MessagePayload

      def initialize(@sender_fingerprint, @sender_nick, @sender_color, @payload)
        @type = "MESSAGE"
        @timestamp = Time.utc.to_rfc3339
      end
    end

    # Base class for all wire messages
    abstract class BaseMessage
      abstract def to_json(builder : JSON::Builder) : Nil

      def to_json : String
        JSON.build { |b| to_json(b) }
      end
    end

    # Parse a raw JSON string into the appropriate message object.
    # Returns a Hash representing the parsed message, or raises on invalid JSON.
    def self.parse(json : String) : Hash(String, JSON::Any)
      Hash(String, JSON::Any).from_json(json)
    rescue e : JSON::ParseException
      raise ArgumentError.new("Invalid JSON frame: #{e.message}")
    end

    # Build a HANDSHAKE message JSON string.
    def self.handshake(nickname : String, name_color : Int32, public_key : String) : String
      JSON.build do |json|
        json.object do
          json.field "type", "HANDSHAKE"
          json.field "nickname", nickname
          json.field "name_color", name_color
          json.field "public_key", public_key
        end
      end
    end

    # Build a WELCOME message JSON string.
    def self.welcome(server_name : String, admin_fingerprint : String, motd : String = "") : String
      JSON.build do |json|
        json.object do
          json.field "type", "WELCOME"
          json.field "server_name", server_name
          json.field "admin_fingerprint", admin_fingerprint
          json.field "motd", motd
        end
      end
    end

    # Build a KEY_ANNOUNCE message JSON string.
    def self.key_announce(event : String, fingerprint : String, nickname : String,
                          name_color : Int32, public_key : String? = nil) : String
      JSON.build do |json|
        json.object do
          json.field "type", "KEY_ANNOUNCE"
          json.field "event", event
          json.field "fingerprint", fingerprint
          json.field "nickname", nickname
          json.field "name_color", name_color
          json.field "public_key", public_key if public_key
        end
      end
    end

    # Build a USER_LIST message JSON string.
    def self.user_list(users : Array(UserEntry)) : String
      JSON.build do |json|
        json.object do
          json.field "type", "USER_LIST"
          json.field "users", users
        end
      end
    end

    # Build a MESSAGE frame JSON string.
    def self.message(sender_fingerprint : String, sender_nick : String, sender_color : Int32,
                     encrypted_body : String, recipient_fingerprints : Array(String)) : String
      JSON.build do |json|
        json.object do
          json.field "type", "MESSAGE"
          json.field "timestamp", Time.utc.to_rfc3339
          json.field "sender_fingerprint", sender_fingerprint
          json.field "sender_nick", sender_nick
          json.field "sender_color", sender_color
          json.field "payload" do
            json.object do
              json.field "encrypted_body", encrypted_body
              json.field "recipient_fingerprints", recipient_fingerprints
            end
          end
        end
      end
    end

    # Build a HISTORY message JSON string from stored ChatMessage objects.
    def self.history(messages : Array(ChatMessage)) : String
      JSON.build do |json|
        json.object do
          json.field "type", "HISTORY"
          json.field "messages", messages
        end
      end
    end

    # Build a CLEAR message JSON string.
    def self.clear : String
      %({"type":"CLEAR"})
    end

    # Build a CLEAR_ACK message JSON string.
    def self.clear_ack(cleared_by : String) : String
      JSON.build do |json|
        json.object do
          json.field "type", "CLEAR_ACK"
          json.field "cleared_by", cleared_by
        end
      end
    end

    # Build an ERROR message JSON string.
    def self.error(message : String) : String
      JSON.build do |json|
        json.object do
          json.field "type", "ERROR"
          json.field "message", message
        end
      end
    end

    # Build a PING message JSON string.
    def self.ping : String
      %({"type":"PING"})
    end

    # Build a PONG message JSON string.
    def self.pong : String
      %({"type":"PONG"})
    end
  end
end
