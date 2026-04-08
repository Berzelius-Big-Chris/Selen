require "crysterm"
require "../../config"
require "../theme"

module Selen
  module Client
    module UI
      module Screens
        # Server selection / main menu screen.
        class ServerList
          include Crysterm

          @on_connect  : Proc(ServerEntry, Nil)?
          @on_add_server : Proc(Nil)?
          @on_settings   : Proc(Nil)?
          @on_quit       : Proc(Nil)?

          @main_box      : Widget::Box?
          @error_overlay : Widget::Box?
          @server_status = {} of Int32 => Bool
          @status_line : String = ""

          def initialize(@screen : Screen, @config : Config)
            @widgets = [] of Widget

            build_ui
            setup_keys
          end

          # ── Callbacks ──────────────────────────────────────────────────────

          def on_connect(&block : ServerEntry -> Nil) : Nil
            @on_connect = block
          end

          def on_add_server(&block : -> Nil) : Nil
            @on_add_server = block
          end

          def on_settings(&block : -> Nil) : Nil
            @on_settings = block
          end

          def on_quit(&block : -> Nil) : Nil
            @on_quit = block
          end

          # ── Visibility ────────────────────────────────────────────────────

          def show_all : Nil
            @widgets.each(&.show)
            refresh
          end

          def hide_all : Nil
            @widgets.each(&.hide)
            @error_overlay.try(&.hide)
          end

          # Show an error overlay when a connection attempt fails.
          def show_connect_error(server : ServerEntry, message : String) : Nil
            overlay = @error_overlay || return

            # Strip the verbose socket error prefix, e.g.
            # "Error connecting to '0.0.0.0:4433': Connection refused" → "Connection refused"
            reason = message.split(": ").last? || message

            overlay.set_content(
              "\n  Could not connect to {bold}#{server.name}{/bold}\n" \
              "  {gray-fg}(#{server.host}:#{server.port}){/gray-fg}\n\n" \
              "  {red-fg}#{reason}{/red-fg}\n\n" \
              "  {gray-fg}Press any key to dismiss{/gray-fg}",
              true
            )

            overlay.show
            @screen.render
          end

          # Show a whitelist rejection overlay with the user's own fingerprint
          # so they can easily share it with the server admin.
          def show_whitelist_error(server : ServerEntry, own_fingerprint : String) : Nil
            overlay = @error_overlay || return
            # Format fingerprint in groups of 4 for readability
            fp_display = own_fingerprint.chars.each_slice(4).map(&.join).join(" ")

            overlay.set_content(
              "\n  {yellow-fg}Connection rejected by server.{/yellow-fg}\n" \
              "  {gray-fg}(#{server.host}:#{server.port}){/gray-fg}\n\n" \
              "  Your fingerprint is not on the\n" \
              "  server's whitelist.\n\n" \
              "  Share with the server admin:\n" \
              "  {bold}#{fp_display}{/bold}\n\n" \
              "  {gray-fg}Press any key to dismiss{/gray-fg}",
              true
            )

            overlay.show
            @screen.render
          end

          def visible? : Bool
            @widgets.first?.try(&.visible?) || false
          end

          def focus : Nil
            @main_box.try(&.focus)
          end

          # Re-render the server list (call after config changes).
          def refresh : Nil
            render_list
            @screen.render
          end

          def set_status(msg : String) : Nil
            @status_line = msg
            render_list
            @screen.render
          end

          def clear_status : Nil
            @status_line = ""
            render_list
            @screen.render
          end

          # ── Build ─────────────────────────────────────────────────────────

          private def build_ui : Nil
            # Header box
            header = Widget::Box.new(
              top: 0, left: 0,
              width: "100%", height: 5,
              content: "{center}{bold}{cyan-fg}✦  S E L E N  ✦{/cyan-fg}{/bold}\n{gray-fg}Encrypted Chat Client{/gray-fg}{/center}",
              parse_tags: true,
              style: Theme.header_style
            )
            @screen.append header
            @widgets << header

            # Identity line — show full fingerprint in groups of 4 so it's copyable
            fp_full = @config.pgp_fingerprint.gsub(/(.{4})/, "\\1 ").strip
            ident = Widget::Box.new(
              top: 5, left: 2,
              width: "100%-4", height: 1,
              content: "{gray-fg}Your identity: {/gray-fg}{bold}#{@config.nickname}{/bold} {gray-fg}(#{fp_full}){/gray-fg}",
              parse_tags: true,
              style: Theme.dim_style
            )
            @screen.append ident
            @widgets << ident

            # Main panel
            main_box = Widget::Box.new(
              top: 7, left: 0,
              width: "100%", bottom: 0,
              label: " Saved Servers ",
              style: Theme.panel_style,
              scrollable: true,
              keys: true
            )
            @screen.append main_box
            @main_box = main_box
            @widgets << main_box

            render_list

            # Error overlay — single box, no inner child (avoids double borders).
            # Not in @widgets so show_all never reveals it.
            # Height 13 is enough for both connect errors and whitelist rejection
            # (which needs a few extra lines to display the user's fingerprint).
            error_overlay = Widget::Box.new(
              top: "center", left: "center",
              width: 58, height: 13,
              label: " {red-fg}Connection Failed{/red-fg} ",
              parse_tags: true,
              visible: false,
              style: Theme.error_overlay_style
            )
            @screen.append error_overlay
            @error_overlay = error_overlay
          end

          private def render_list : Nil
            box = @main_box || return

            lines = [] of String

            if @config.servers.empty?
              lines << ""
              lines << "  {gray-fg}No servers saved yet.{/gray-fg}"
              lines << "  Press {bold}a{/bold} to add one."
            else
              @config.servers.each_with_index do |server, i|
                num = i + 1
                dot = "{gray-fg}○{/gray-fg}"  # gray = checking; will update async
                lines << ""
                lines << "  {bold}[#{num}]{/bold}  #{dot} {bold}#{server.name}{/bold}"
                lines << "       {gray-fg}#{server.host}:#{server.port}{/gray-fg}"
              end
            end

            lines << ""
            unless @status_line.empty?
              lines << "  {yellow-fg}#{@status_line}{/yellow-fg}"
              lines << ""
            end
            lines << "  ─────────────────────────────────────────"
            lines << "  {bold}[a]{/bold}  {cyan-fg}Add new server{/cyan-fg}"
            lines << "  {bold}[s]{/bold}  {cyan-fg}Settings{/cyan-fg}"
            lines << "  {bold}[q]{/bold}  {gray-fg}Quit{/gray-fg}"
            lines << ""

            box.set_content lines.join("\n"), true
            probe_servers_async
          end

          # Probe each server in a background fiber and update the dot.
          private def probe_servers_async : Nil
            return if @config.servers.empty?
            box = @main_box || return

            @config.servers.each_with_index do |server, i|
              spawn(name: "probe-#{server.host}") do
                online = tcp_reachable?(server.host, server.port)
                # Rebuild content with updated dot for this server
                lines = box.content.split("\n")
                # The server entry starts at line: 1 + i*3 (blank + entry + host)
                # We stored "○" (gray) in render_list; update it
                dot_color = online ? "green" : "red"
                dot_char  = online ? "●" : "○"
                # Re-render entirely for simplicity
                render_list_with_status(@config.servers.each_with_index.map do |s, j|
                  j == i ? {s, online} : {s, nil}
                end.to_a)
                @screen.render
              end
            end
          end

          private def render_list_with_status(statuses : Array(Tuple(ServerEntry, Bool?))) : Nil
            box = @main_box || return
            lines = [] of String

            statuses.each_with_index do |(server, online), i|
              num = i + 1
              dot = case online
                    when true  then "{green-fg}●{/green-fg}"
                    when false then "{red-fg}○{/red-fg}"
                    else            "{gray-fg}○{/gray-fg}"
                    end
              lines << ""
              lines << "  {bold}[#{num}]{/bold}  #{dot} {bold}#{server.name}{/bold}"
              lines << "       {gray-fg}#{server.host}:#{server.port}{/gray-fg}"
            end

            lines << ""
            lines << "  ─────────────────────────────────────────"
            lines << "  {bold}[a]{/bold}  {cyan-fg}Add new server{/cyan-fg}"
            lines << "  {bold}[s]{/bold}  {cyan-fg}Settings{/cyan-fg}"
            lines << "  {bold}[q]{/bold}  {gray-fg}Quit{/gray-fg}"
            lines << ""

            box.set_content lines.join("\n"), true
          end

          private def tcp_reachable?(host : String, port : Int32) : Bool
            sock = TCPSocket.new(host, port, connect_timeout: 1.second)
            sock.close
            true
          rescue
            false
          end

          # ── Key handling ──────────────────────────────────────────────────

          private def setup_keys : Nil
            @screen.on(Event::KeyPress) do |e|
              next unless visible?

              # Dismiss error overlay on any keypress
              if @error_overlay.try(&.visible?)
                @error_overlay.not_nil!.hide
                @screen.render
                next
              end

              case e.char
              when 'a'
                @on_add_server.try(&.call)
              when 's'
                @on_settings.try(&.call)
              when 'q'
                @on_quit.try(&.call)
              else
                # Number keys 1-9 select a server
                if e.char && e.char.not_nil!.ascii_number?
                  idx = e.char.not_nil!.to_i - 1
                  if (0...@config.servers.size).includes?(idx)
                    @on_connect.try(&.call(@config.servers[idx]))
                  end
                end
              end
            end
          end
        end
      end
    end
  end
end
