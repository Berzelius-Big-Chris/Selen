module Selen
  module Client
    module UI
      # Registry of available chat commands with prefix-match filtering.
      # No Crysterm dependency — safe to require from specs.
      module CommandRegistry
        record Command, name : String, description : String

        COMMANDS = [
          Command.new("/help",  "Show all commands"),
          Command.new("/quit",  "Disconnect from server"),
          Command.new("/list",  "Show connected users"),
          Command.new("/clear", "Clear history (admin only)"),
        ]

        # Return commands whose name (after the leading /) starts with +prefix+.
        # Matching is case-insensitive. Empty prefix returns all commands.
        def self.match(prefix : String) : Array(Command)
          p = prefix.downcase
          COMMANDS.select { |cmd| cmd.name[1..].starts_with?(p) }
        end
      end
    end
  end
end
