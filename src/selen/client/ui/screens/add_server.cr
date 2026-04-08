require "crysterm"
require "../../config"
require "../theme"
require "../server_form_validator"
require "../helpers"

module Selen
  module Client
    module UI
      module Screens
        # Add-server form screen.
        # Uses raw key capture throughout — no TextBox widgets to avoid OverflowError.
        class AddServer
          include Crysterm

          @on_save   : Proc(ServerEntry, Nil)?
          @on_cancel : Proc(Nil)?

          # Field buffers
          @name_buf = ""
          @host_buf = ""
          @port_buf = "4433"

          # Which field is currently active (:name | :host | :port)
          @active_field : Symbol = :name
          # Prevents the navigation key that triggered the transition from leaking
          # into the form input.
          @skip_next_keypress : Bool = false

          # Display widgets
          @name_display : Widget::Box?
          @host_display : Widget::Box?
          @port_display : Widget::Box?
          @error_box    : Widget::Box?

          def initialize(@screen : Screen, @config : Config)
            @widgets = [] of Widget
            build_ui
          end

          # ── Callbacks ──────────────────────────────────────────────────────

          def on_save(&block : ServerEntry -> Nil) : Nil
            @on_save = block
          end

          def on_cancel(&block : -> Nil) : Nil
            @on_cancel = block
          end

          # ── Visibility ────────────────────────────────────────────────────

          def show_all : Nil
            reset_form
            @widgets.each(&.show)
            refresh_displays
            @skip_next_keypress = true
            @screen.render
          end

          def hide_all : Nil
            @widgets.each(&.hide)
          end

          def focus : Nil
            # No TextBox to focus — active field is tracked by @active_field
          end

          # ── Build ─────────────────────────────────────────────────────────

          private def build_ui : Nil
            form_box = Widget::Box.new(
              top: "center", left: "center",
              width: 52, height: 14,
              label: " Add New Server ",
              style: Theme.panel_style
            )
            @screen.append form_box
            @widgets << form_box

            # Name field
            Widget::Box.new(
              parent: form_box,
              top: 1, left: 2, width: 8, height: 1,
              content: "Name:",
              style: Style.new(fg: "white")
            ).tap { |w| @widgets << w }

            name_display = Widget::Box.new(
              parent: form_box,
              top: 1, left: 10, width: "100%-13", height: 1,
              content: "",
              parse_tags: true,
              style: Style.new(fg: "white")
            )
            @name_display = name_display
            @widgets << name_display

            # Host field
            Widget::Box.new(
              parent: form_box,
              top: 3, left: 2, width: 8, height: 1,
              content: "Host:",
              style: Style.new(fg: "white")
            ).tap { |w| @widgets << w }

            host_display = Widget::Box.new(
              parent: form_box,
              top: 3, left: 10, width: "100%-13", height: 1,
              content: "",
              parse_tags: true,
              style: Style.new(fg: "white")
            )
            @host_display = host_display
            @widgets << host_display

            # Port field
            Widget::Box.new(
              parent: form_box,
              top: 5, left: 2, width: 8, height: 1,
              content: "Port:",
              style: Style.new(fg: "white")
            ).tap { |w| @widgets << w }

            port_display = Widget::Box.new(
              parent: form_box,
              top: 5, left: 10, width: 12, height: 1,
              content: "",
              parse_tags: true,
              style: Style.new(fg: "white")
            )
            @port_display = port_display
            @widgets << port_display

            # Hint line
            Widget::Box.new(
              parent: form_box,
              top: 7, left: 2, width: "100%-4", height: 1,
              content: "{gray-fg}Tab: next field   Enter: save   Esc: cancel{/gray-fg}",
              parse_tags: true,
              style: Theme.dim_style
            ).tap { |w| @widgets << w }

            # Error line
            error_box = Widget::Box.new(
              parent: form_box,
              top: 9, left: 2, width: "100%-4", height: 1,
              content: "",
              parse_tags: true,
              style: Style.new(fg: "red")
            )
            @error_box = error_box
            @widgets << error_box

            setup_keys
          end

          private def setup_keys : Nil
            @screen.on(Event::KeyPress) do |e|
              next unless visible?

              # Drop the keypress that triggered the transition to this screen.
              if @skip_next_keypress
                @skip_next_keypress = false
                next
              end

              case e.key
              when Tput::Key::Tab
                advance_field(1)
                next
              when Tput::Key::ShiftTab
                advance_field(-1)
                next
              when Tput::Key::Escape
                clear_and_cancel
                next
              when Tput::Key::Enter
                attempt_save
                next
              when Tput::Key::Backspace, Tput::Key::CtrlH
                delete_char
                next
              end

              if c = e.char
                next if e.key
                if UI::Helpers.printable?(c)
                  append_char(c.to_s)
                end
              end
            end
          end

          # ── Field navigation ───────────────────────────────────────────────

          private def advance_field(delta : Int32) : Nil
            order = [:name, :host, :port]
            idx = order.index(@active_field) || 0
            @active_field = order[(idx + delta + order.size) % order.size]
            refresh_displays
            @screen.render
          end

          private def active_buf : String
            case @active_field
            when :name then @name_buf
            when :host then @host_buf
            else            @port_buf
            end
          end

          private def append_char(ch : String) : Nil
            case @active_field
            when :name then @name_buf += ch
            when :host then @host_buf += ch
            else            @port_buf += ch
            end
            refresh_displays
            @screen.render
          end

          private def delete_char : Nil
            case @active_field
            when :name then @name_buf = @name_buf[0..-2] unless @name_buf.empty?
            when :host then @host_buf = @host_buf[0..-2] unless @host_buf.empty?
            else            @port_buf = @port_buf[0..-2] unless @port_buf.empty?
            end
            refresh_displays
            @screen.render
          end

          # ── Display ────────────────────────────────────────────────────────

          private def refresh_displays : Nil
            set_field_display(@name_display, @name_buf, @active_field == :name)
            set_field_display(@host_display, @host_buf, @active_field == :host)
            set_field_display(@port_display, @port_buf, @active_field == :port)
          end

          private def set_field_display(box : Widget::Box?, value : String, active : Bool) : Nil
            box.try do |b|
              if active
                b.set_content("{cyan-fg}#{value}█{/cyan-fg}", true)
              else
                b.set_content("{white-fg}#{value}{/white-fg}", true)
              end
            end
          end

          # ── Save / validate ────────────────────────────────────────────────

          private def attempt_save : Nil
            result = ServerFormValidator.validate(@name_buf, @host_buf, @port_buf)
            unless result.valid?
              @error_box.try { |b| b.set_content("{red-fg}#{result.error}{/red-fg}", true) }
              @screen.render
              return
            end

            entry = ServerEntry.new(result.name, result.host, result.port)
            reset_form
            @on_save.try(&.call(entry))
          end

          private def clear_and_cancel : Nil
            reset_form
            @on_cancel.try(&.call)
          end

          private def reset_form : Nil
            @name_buf     = ""
            @host_buf     = ""
            @port_buf     = "4433"
            @active_field = :name
            @error_box.try { |b| b.set_content("", true) }
          end

          private def visible? : Bool
            @widgets.first?.try(&.visible?) || false
          end
        end
      end
    end
  end
end
