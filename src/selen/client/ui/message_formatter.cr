module Selen
  module Client
    module UI
      # Pure-function message formatting for chat display.
      # Returns Crysterm tag strings. No Crysterm dependency — safe to require from specs.
      module MessageFormatter
        COLOR_TAGS = {
          1 => "red", 2 => "green", 3 => "yellow", 4 => "blue",
          5 => "magenta", 6 => "cyan", 7 => "white", 214 => "orange",
        }

        def self.color_tag(code : Int32) : String
          COLOR_TAGS.fetch(code, "white")
        end

        # Format a user chat message: "nick HH:MM\n  body\n"
        def self.format_message(nick : String, color : Int32, time : Time, body : String) : String
          tag = color_tag(color)
          time_str = time.to_s("%H:%M")
          "{#{tag}-fg}{bold}#{nick}{/bold}{/#{tag}-fg} {gray-fg}#{time_str}{/gray-fg}\n  #{body}"
        end

        # Format a system event line (join/leave/info).
        def self.format_system_event(text : String) : String
          "{gray-fg}── #{text} ──{/gray-fg}"
        end

        # Placeholder for a message encrypted before the user joined.
        def self.format_undecryptable : String
          "{gray-fg}[encrypted — sent before you joined]{/gray-fg}"
        end

        # Format the /list output — sorted alphabetically, "(you)" marker for self.
        def self.format_user_list(users : Array(NamedTuple(nick: String, color: Int32, is_self: Bool))) : String
          header = format_system_event("Connected Users (#{users.size})")
          lines = [header]
          users.sort_by { |u| u[:nick] }.each do |u|
            tag = color_tag(u[:color])
            you = u[:is_self] ? " {gray-fg}(you){/gray-fg}" : ""
            lines << "  {#{tag}-fg}●{/#{tag}-fg} #{u[:nick]}#{you}"
          end
          lines.join("\n")
        end
      end
    end
  end
end
