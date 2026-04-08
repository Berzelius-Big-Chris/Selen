module Selen
  module Client
    module UI
      # Shared utilities for UI screens.
      module Helpers
        # Returns true for characters that should be accepted as typed text input.
        # Excludes control characters (ord < 32) and DEL (127).
        #
        # Used by all screens that do raw key capture to guard the character-append
        # path.  Centralised here so the check stays consistent.
        def self.printable?(char : Char) : Bool
          char.ord >= 32 && char.ord != 127
        end
      end
    end
  end
end
