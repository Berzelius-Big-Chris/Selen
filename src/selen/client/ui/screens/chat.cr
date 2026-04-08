require "crysterm"
require "../../config"
require "../../connection"
require "../../../crypto/pgp"
require "../../../crypto/keyring"
require "../../../crypto/session_key"
require "../theme"
require "../command_registry"
require "../message_formatter"
require "../helpers"

module Selen
  module Client
    module UI
      module Screens
        # Chat screen: message area, input bar, command preview overlay.
        # Input is managed manually (no TextBox) to avoid OverflowError and for
        # full control needed by the command preview feature.
        class Chat
          include Crysterm

          @on_disconnect : Proc(Nil)?
          @on_whitelist_rejected : Proc(ServerEntry, Nil)?
          @on_connected : Proc(Nil)?
          @conn : ServerConnection?
          @keyring  = Crypto::Keyring.new
          @session  : Crypto::SessionKey?
          @connected = false
          @handshaking : Bool = false
          @current_server : ServerEntry? = nil
          @whitelist_rejected : Bool = false

          # Manual input state
          @input_buffer = ""

          @header_box    : Widget::Box?
          @messages_log  : Widget::Log?
          @input_area    : Widget::Box?
          @input_display : Widget::Box?
          @cmd_preview   : Widget::Box?

          def initialize(@screen : Screen, @config : Config)
            @widgets = [] of Widget
            build_ui
            setup_keys
          end

          # ── Callbacks ──────────────────────────────────────────────────────

          def on_disconnect(&block : -> Nil) : Nil
            @on_disconnect = block
          end

          def on_whitelist_rejected(&block : ServerEntry -> Nil) : Nil
            @on_whitelist_rejected = block
          end

          def on_connected(&block : -> Nil) : Nil
            @on_connected = block
          end

          # ── Visibility ────────────────────────────────────────────────────

          def show_all : Nil
            @widgets.each(&.show)
            @screen.render
          end

          def hide_all : Nil
            @widgets.each(&.hide)
            @cmd_preview.try(&.hide)
            disconnect
          end

          def visible? : Bool
            @widgets.first?.try(&.visible?) || false
          end

          # ── Connection ────────────────────────────────────────────────────

          def connect(server : ServerEntry) : Nil
            disconnect

            @current_server = server
            @whitelist_rejected = false
            @handshaking = true

            # Clear any keypress that leaked from server list
            @input_buffer = ""
            update_input_display
            hide_command_preview

            # Clear messages from any previous session and reset scroll
            if log = @messages_log
              log.set_content("", false)
              log.scroll_percentage = 0
            end

            @keyring = Crypto::Keyring.new
            @session = Crypto::SessionKey.new(@config.pgp_fingerprint)

            own_key = Crypto::PGP.export_public_key(@config.pgp_fingerprint)
            @keyring.add_local(@config.pgp_fingerprint, @config.nickname, @config.name_color, own_key)

            conn = ServerConnection.new(@config, @keyring, @session.not_nil!)
            @conn = conn

            update_header("Connecting…", 0)

            conn.on_message { |msg| handle_server_message(msg) }
            conn.on_disconnect { handle_disconnection }

            conn.connect(server.host, server.port)
            @connected = true
            update_header(server.name, 0)
            add_system_event("Connected to #{server.name}")

            @screen.render
          end

          def disconnect : Nil
            @conn.try(&.disconnect)
            @conn = nil
            @connected = false
          end

          # ── Build ─────────────────────────────────────────────────────────

          private def build_ui : Nil
            # Header bar
            header = Widget::Box.new(
              top: 0, left: 0,
              width: "100%", height: 3,
              content: "{center}{bold}{cyan-fg}Selen{/cyan-fg}{/bold}{/center}",
              parse_tags: true,
              style: Theme.header_style
            )
            @screen.append header
            @header_box = header
            @widgets << header

            # Messages area (scrollable log)
            messages = Widget::Log.new(
              top: 3, left: 0,
              width: "100%", bottom: 3,
              parse_tags: true,
              style: Theme.panel_style,
              scrollable: true,
              keys: true,
              scroll_on_input: false
            )
            @screen.append messages
            @messages_log = messages
            @widgets << messages

            # Command preview overlay (above input bar, hidden by default)
            cmd_preview = Widget::Box.new(
              bottom: 3, left: 0,
              width: "100%", height: 3,
              parse_tags: true,
              style: Style.new(
                fg: "white",
                border: Border.new(fg: "gray")
              ),
              visible: false
            )
            @screen.append cmd_preview
            @cmd_preview = cmd_preview
            # NOT added to @widgets — show_all must never reveal the preview;
            # it is managed exclusively by update_command_preview / hide_command_preview.

            # Input area
            input_area = Widget::Box.new(
              bottom: 0, left: 0,
              width: "100%", height: 3,
              style: Theme.panel_style
            )
            @screen.append input_area
            @input_area = input_area
            @widgets << input_area

            # Input display (shows "nick > buffer█")
            input_display = Widget::Box.new(
              parent: input_area,
              top: 0, left: 1,
              width: "100%-3", height: 1,
              content: "",
              parse_tags: true,
              style: Style.new(fg: "white")
            )
            @input_display = input_display
            @widgets << input_display

            update_input_display
          end

          private def update_header(server_name : String, user_count : Int32) : Nil
            box = @header_box || return
            online_str = user_count > 0 ? " · {green-fg}#{user_count} online{/green-fg}" : ""
            box.set_content "{center}{bold}{cyan-fg}Selen{/cyan-fg}{/bold} · {white-fg}#{server_name}{/white-fg}#{online_str}{/center}", true
            @screen.render
          end

          private def update_input_display : Nil
            color_tag = Theme.color_tag(@config.name_color)
            @input_display.try do |box|
              box.set_content \
                "{#{color_tag}-fg}{bold}#{@config.nickname}{/bold}{/#{color_tag}-fg} > #{@input_buffer}█",
                true
            end
          end

          # ── Key handling ──────────────────────────────────────────────────

          private def setup_keys : Nil
            @screen.on(Event::KeyPress) do |e|
              next unless visible?

              case e.key
              when Tput::Key::Enter
                send_input
                next

              when Tput::Key::Tab
                handle_tab_complete
                next

              when Tput::Key::Escape
                @input_buffer = ""
                update_input_display
                hide_command_preview
                @screen.render
                next

              when Tput::Key::Backspace, Tput::Key::CtrlH
                @input_buffer = @input_buffer[0..-2] unless @input_buffer.empty?
                update_input_display
                update_command_preview
                @screen.render
                next
              end

              # Printable characters
              if c = e.char
                next if e.key  # already handled as special key above
                if UI::Helpers.printable?(c)
                  @input_buffer += c.to_s
                  update_input_display
                  update_command_preview
                  @screen.render
                end
              end
            end
          end

          private def send_input : Nil
            text = @input_buffer.strip
            @input_buffer = ""
            update_input_display
            hide_command_preview
            @screen.render

            return if text.empty?

            if text.starts_with?("/")
              handle_command(text)
            else
              send_message(text)
            end
          end

          private def send_message(text : String) : Nil
            conn = @conn
            unless conn && @connected
              add_system_event("{red-fg}Not connected.{/red-fg}")
              return
            end

            begin
              conn.send_message(text)
            rescue ex
              add_system_event("{red-fg}Send failed: #{ex.message}{/red-fg}")
            end
          end

          private def handle_command(line : String) : Nil
            cmd = line.split(" ").first.downcase
            case cmd
            when "/quit", "/q"
              disconnect
              @on_disconnect.try(&.call)

            when "/list"
              show_user_list

            when "/users"  # alias kept for compatibility
              show_user_list

            when "/clear"
              conn = @conn
              if conn && @connected
                conn.send_raw(Selen::Protocol.clear)
              else
                add_system_event("{red-fg}Not connected.{/red-fg}")
              end

            when "/help"
              lines = CommandRegistry::COMMANDS.map do |c|
                "  {cyan-fg}#{c.name}{/cyan-fg}  {gray-fg}— #{c.description}{/gray-fg}"
              end
              add_system_event("Commands:\n" + lines.join("\n"))

            else
              add_system_event("{red-fg}Unknown command: #{cmd}{/red-fg}")
            end
          end

          private def show_user_list : Nil
            fp_self = @config.pgp_fingerprint
            users = @keyring.all.map do |entry|
              {nick: entry.nickname, color: entry.name_color,
               is_self: entry.fingerprint == fp_self}
            end
            formatted = MessageFormatter.format_user_list(users)
            append_message(formatted)
          end

          # ── Command preview ────────────────────────────────────────────────

          private def update_command_preview : Nil
            unless @input_buffer.starts_with?("/")
              hide_command_preview
              return
            end
            partial = @input_buffer[1..].split(" ").first? || ""
            matches = CommandRegistry.match(partial)

            if matches.empty?
              hide_command_preview
              return
            end

            preview = @cmd_preview || return
            lines = matches.map do |cmd|
              "  {cyan-fg}#{cmd.name}{/cyan-fg}  {gray-fg}— #{cmd.description}{/gray-fg}"
            end
            preview.set_content lines.join("\n"), true
            preview.height = matches.size + 2  # border top + border bottom
            preview.show
            @screen.render
          end

          private def hide_command_preview : Nil
            @cmd_preview.try(&.hide)
          end

          private def handle_tab_complete : Nil
            return unless @input_buffer.starts_with?("/")
            partial = @input_buffer[1..].split(" ").first? || ""
            matches = CommandRegistry.match(partial)

            if matches.size == 1
              @input_buffer = matches[0].name + " "
              update_input_display
              hide_command_preview
              @screen.render
            end
          end

          # ── Incoming message handling ──────────────────────────────────────

          private def handle_server_message(msg : Hash(String, JSON::Any)) : Nil
            type = msg["type"]?.try(&.as_s) || ""

            case type
            when "WELCOME"
              @handshaking = false
              name = msg["server_name"]?.try(&.as_s) || "Server"
              update_header(name, 0)
              @on_connected.try(&.call)

            when "USER_LIST"
              users = msg["users"]?.try(&.as_a) || [] of JSON::Any
              users.each do |u|
                fp   = u["fingerprint"]?.try(&.as_s) || ""
                nick = u["nickname"]?.try(&.as_s) || "unknown"
                color = u["name_color"]?.try(&.as_i) || 6
                pub  = u["public_key"]?.try(&.as_s) || ""
                next if fp.empty? || pub.empty?
                @keyring.add_local(fp, nick, color, pub)
                Crypto::PGP.import_public_key(pub) rescue nil
                @session.try(&.add(fp))
              end
              update_header_user_count

            when "KEY_ANNOUNCE"
              event = msg["event"]?.try(&.as_s) || ""
              fp    = msg["fingerprint"]?.try(&.as_s) || ""
              nick  = msg["nickname"]?.try(&.as_s) || "unknown"
              color = msg["name_color"]?.try(&.as_i) || 6
              pub   = msg["public_key"]?.try(&.as_s) || ""

              if event == "join"
                unless fp.empty? || pub.empty?
                  @keyring.add_local(fp, nick, color, pub)
                  Crypto::PGP.import_public_key(pub) rescue nil
                  @session.try(&.add(fp))
                end
                color_tag = Theme.color_tag(color)
                add_system_event("{#{color_tag}-fg}#{nick}{/#{color_tag}-fg} joined")
              elsif event == "leave"
                @keyring.remove(fp)
                @session.try(&.remove(fp))
                add_system_event("#{nick} left")
              end
              update_header_user_count

            when "MESSAGE"
              render_incoming_message(msg)

            when "HISTORY"
              messages_arr = msg["messages"]?.try(&.as_a) || [] of JSON::Any
              add_system_event("── History (#{messages_arr.size} messages) ──")
              messages_arr.each { |m| render_incoming_message(m.as_h) }

            when "CLEAR_ACK"
              cleared_by = msg["cleared_by"]?.try(&.as_s) || "admin"
              nick = @keyring.get(cleared_by).try(&.nickname) || cleared_by[0..7]
              if log = @messages_log
                log.set_content("", false)
                log.scroll_percentage = 0
              end
              add_system_event("── Chat history cleared by #{nick} ──")

            when "ERROR"
              err = msg["message"]?.try(&.as_s) || "Unknown error"
              if err.includes?("not on this server's whitelist")
                @whitelist_rejected = true
                # handle_disconnection will navigate back and show the overlay
              else
                add_system_event("{red-fg}Server: #{err}{/red-fg}")
              end

            when "PING"
              @conn.try(&.send_raw(Selen::Protocol.pong))
            end
          end

          private def render_incoming_message(msg : Hash(String, JSON::Any)) : Nil
            nick       = msg["sender_nick"]?.try(&.as_s) || "unknown"
            color_code = msg["sender_color"]?.try(&.as_i) || 6
            ts         = msg["timestamp"]?.try(&.as_s) || ""
            payload    = msg["payload"]?

            encrypted_body = payload.try { |p| p["encrypted_body"]?.try(&.as_s) } || ""

            time = ts.empty? ? Time.utc : (Time.parse_iso8601(ts) rescue Time.utc)

            begin
              plaintext, _signer = Crypto::PGP.decrypt_and_verify(encrypted_body)
              append_message(MessageFormatter.format_message(nick, color_code, time, plaintext.strip))
            rescue
              append_message(MessageFormatter.format_undecryptable)
            end
          end

          private def update_header_user_count : Nil
            count = @keyring.size
            box   = @header_box || return
            existing = box.content
            if m = existing.match(/Selen\{[^}]+\}\{[^}]+\} · \{[^}]+\}([^{]+)\{/)
              server_name = m[1].strip
            else
              server_name = "Server"
            end
            update_header(server_name, count)
          end

          private def handle_disconnection : Nil
            @connected = false
            if @whitelist_rejected
              @whitelist_rejected = false
              @handshaking = false
              server = @current_server
              if server && (cb = @on_whitelist_rejected)
                cb.call(server)
              else
                @on_disconnect.try(&.call)
              end
            elsif @handshaking
              # Socket closed before WELCOME — treat like a connection failure.
              # Stay on (or return to) server list; don't show chat.
              @handshaking = false
              @on_disconnect.try(&.call)
            else
              add_system_event("{red-fg}── Disconnected ──{/red-fg}")
              @screen.render
            end
          end

          private def add_system_event(text : String) : Nil
            @messages_log.try do |log|
              log.push_line(MessageFormatter.format_system_event(text))
              @screen.render
            end
          end

          private def append_message(text : String) : Nil
            @messages_log.try do |log|
              log.push_line(text)
              @screen.render
            end
          end
        end
      end
    end
  end
end
