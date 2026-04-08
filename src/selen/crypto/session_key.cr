module Selen
  module Crypto
    # SessionKey tracks the current set of connected peers' fingerprints for
    # determining recipients when encrypting outgoing messages.
    class SessionKey
      @mutex = Mutex.new
      @recipients = Set(String).new

      def initialize(own_fingerprint : String)
        @own_fingerprint = own_fingerprint
        @recipients.add(own_fingerprint.upcase)
      end

      # Add a recipient fingerprint (called when a user joins).
      def add(fingerprint : String) : Nil
        @mutex.synchronize { @recipients.add(fingerprint.upcase) }
      end

      # Remove a recipient fingerprint (called when a user leaves).
      def remove(fingerprint : String) : Nil
        fp = fingerprint.upcase
        @mutex.synchronize { @recipients.delete(fp) unless fp == @own_fingerprint.upcase }
      end

      # Returns the current list of recipient fingerprints (always includes own key).
      def recipient_fingerprints : Array(String)
        @mutex.synchronize { @recipients.to_a }
      end

      # Replaces the entire recipient set (used when USER_LIST is received).
      def replace(fingerprints : Array(String)) : Nil
        @mutex.synchronize do
          @recipients.clear
          @recipients.add(@own_fingerprint.upcase)
          fingerprints.each { |fp| @recipients.add(fp.upcase) }
        end
      end

      def size : Int32
        @mutex.synchronize { @recipients.size }
      end
    end
  end
end
