require "./pgp"

module Selen
  module Crypto
    # Maintains an in-memory mapping of fingerprint → user info and delegates
    # key import/export to PGP module.
    class Keyring
      struct KeyEntry
        property fingerprint : String
        property nickname : String
        property name_color : Int32
        property armored_public_key : String

        def initialize(@fingerprint, @nickname, @name_color, @armored_public_key)
        end
      end

      @mutex = Mutex.new
      @keys = Hash(String, KeyEntry).new

      def initialize
      end

      # Add or update a key entry. Imports into the GPG homedir.
      # Returns the fingerprint.
      def add(nickname : String, name_color : Int32, armored_public_key : String) : String
        fp = PGP.import_public_key(armored_public_key)
        @mutex.synchronize do
          @keys[fp] = KeyEntry.new(fp, nickname, name_color, armored_public_key)
        end
        fp
      end

      # Add an entry for a key that's already in the GPG homedir.
      def add_local(fingerprint : String, nickname : String, name_color : Int32,
                    armored_public_key : String) : Nil
        fp = fingerprint.upcase
        @mutex.synchronize do
          @keys[fp] = KeyEntry.new(fp, nickname, name_color, armored_public_key)
        end
      end

      # Look up an entry by fingerprint. Returns nil if not found.
      def get(fingerprint : String) : KeyEntry?
        @mutex.synchronize { @keys[fingerprint.upcase]? }
      end

      # Remove an entry by fingerprint.
      def remove(fingerprint : String) : Nil
        @mutex.synchronize { @keys.delete(fingerprint.upcase) }
      end

      # Returns all fingerprints currently in the keyring.
      def fingerprints : Array(String)
        @mutex.synchronize { @keys.keys.dup }
      end

      # Returns all entries.
      def all : Array(KeyEntry)
        @mutex.synchronize { @keys.values.dup }
      end

      # Returns true if the fingerprint is known.
      def has?(fingerprint : String) : Bool
        @mutex.synchronize { @keys.has_key?(fingerprint.upcase) }
      end

      # Number of keys in the ring.
      def size : Int32
        @mutex.synchronize { @keys.size }
      end
    end
  end
end
