module Selen
  module Client
    module UI
      # Holds the mutable per-connection state for the chat screen.
      # Extracted so it can be unit-tested without instantiating Crysterm widgets.
      class ChatState
        getter input_buffer : String = ""
        getter scroll_position : Int32 = 0
        getter messages : Array(String) = [] of String

        def initialize
        end

        # Call when connecting to a new server.  Clears all per-session state.
        def reset : Nil
          @input_buffer    = ""
          @scroll_position = 0
          @messages        = [] of String
        end

        def append_message(text : String) : Nil
          @messages << text
        end

        def set_input(text : String) : Nil
          @input_buffer = text
        end

        def set_scroll(pos : Int32) : Nil
          @scroll_position = pos
        end

        # Called when a CLEAR_ACK is received from the server.
        def handle_clear_ack : Nil
          @messages        = [] of String
          @scroll_position = 0
        end
      end
    end
  end
end
