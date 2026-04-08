module Selen
  module Protocol
    enum MessageType
      HANDSHAKE
      WELCOME
      KEY_ANNOUNCE
      USER_LIST
      MESSAGE
      HISTORY
      CLEAR
      CLEAR_ACK
      ERROR
      PING
      PONG

      def self.from_string(s : String) : MessageType?
        case s.upcase
        when "HANDSHAKE"   then HANDSHAKE
        when "WELCOME"     then WELCOME
        when "KEY_ANNOUNCE" then KEY_ANNOUNCE
        when "USER_LIST"   then USER_LIST
        when "MESSAGE"     then MESSAGE
        when "HISTORY"     then HISTORY
        when "CLEAR"       then CLEAR
        when "CLEAR_ACK"   then CLEAR_ACK
        when "ERROR"       then ERROR
        when "PING"        then PING
        when "PONG"        then PONG
        else                    nil
        end
      end

      def to_s : String
        super.upcase
      end
    end
  end
end
