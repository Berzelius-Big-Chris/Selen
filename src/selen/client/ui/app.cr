require "crysterm"
require "../config"
require "../connection"
require "../../crypto/pgp"
require "../../crypto/keyring"
require "../../crypto/session_key"
require "./theme"
require "./screens/server_list"
require "./screens/add_server"
require "./screens/settings"
require "./screens/chat"

module Selen
  module Client
    module UI
      # Top-level Crysterm application. Creates the Screen, wires up screens,
      # handles the event loop, and ensures the terminal is always restored.
      class App
        include Crysterm

        getter screen : Screen

        # Resize state — managed by the polling fiber (see initialize)
        @resize_needed : Bool = false
        @last_size : Tuple(Int32, Int32) = {0, 0}

        # Active "page" enum
        enum Page
          ServerList
          AddServer
          Settings
          Chat
        end

        def initialize(@config : Config)
          @screen = Screen.new(
            title:    "Selen",
            show_fps: nil,
            dock_borders: true
          )

          # STDOUT.dup (Crysterm's default output) has sync=false, so writes are
          # buffered. Without this, renders triggered from background fibers
          # (recv_loop) stay in the IO buffer until the next keypress pushes
          # enough bytes to trigger an auto-flush — the overlay would appear one
          # keypress late. sync=true ensures every render is flushed immediately.
          if output = @screen.output.as?(IO::FileDescriptor)
            output.sync = true
          end

          @server_list = Screens::ServerList.new(@screen, @config)
          @add_server  = Screens::AddServer.new(@screen, @config)
          @settings    = Screens::Settings.new(@screen, @config)
          @chat        = Screens::Chat.new(@screen, @config)

          # Start on the server list page
          show_server_list

          # Ctrl+C: context-aware — quit from server list, return to server list from chat
          @screen.on(Event::KeyPress) do |e|
            if e.key == Tput::Key::CtrlC
              handle_ctrl_c
            end
          end

          # Safe resize handling.
          #
          # Problem: Crysterm's built-in SIGWINCH trap calls GlobalEvents.emit →
          # schedule_resize → Fiber#timeout, which modifies the scheduler's Pairing
          # Heap.  Rapid resize events (window drag) cause the same fiber node to be
          # inserted twice → "already in Pairing Heap tree" ArgumentError crash.
          #
          # Fix: replace Crysterm's trap with a simple flag write (safe in signal
          # context), then handle the actual resize in a cooperative polling fiber.
          # The 200 ms poll also covers i3 tiling ↔ floating toggles, which change
          # the terminal size without always sending SIGWINCH.
          @resize_needed = false
          @last_size = {Term::Screen.cols, Term::Screen.rows}

          Signal::WINCH.trap { @resize_needed = true }

          spawn(name: "resize-poll") do
            loop do
              sleep 200.milliseconds
              cols = Term::Screen.cols
              rows = Term::Screen.rows
              if @resize_needed || cols != @last_size[0] || rows != @last_size[1]
                @resize_needed = false
                @last_size = {cols, rows}
                @screen.resize   # resets tput dims, emits Event::Resize → re-renders
              end
            end
          end

          # Safety net: always restore terminal even if something crashes
          at_exit { @screen.destroy }
        end

        # Start the event loop. Blocks until exit.
        def run : Nil
          setup_navigation
          @screen.render
          @screen.exec
        end

        private def setup_navigation : Nil
          @server_list.on_connect do |server|
            connect_to_server(server)
          end

          @server_list.on_add_server do
            show_add_server
          end

          @server_list.on_settings do
            show_settings
          end

          @server_list.on_quit do
            clean_exit
          end

          @add_server.on_save do |server|
            @config.add_server(server.name, server.host, server.port)
            save_config
            @server_list.refresh
            show_server_list
          end

          @add_server.on_cancel do
            show_server_list
          end

          @settings.on_back do
            @server_list.refresh
            show_server_list
          end

          # All three callbacks fire from the recv_loop fiber (background socket
          # reader). With sync=true set on the screen output (see initialize),
          # renders flush to the terminal immediately from any fiber, so direct
          # calls here are sufficient — no deferred execution needed.
          @chat.on_connected do
            @server_list.clear_status
            show_chat
          end

          @chat.on_disconnect do
            @server_list.clear_status
            show_server_list
          end

          @chat.on_whitelist_rejected do |server|
            @server_list.clear_status
            show_server_list
            @server_list.show_whitelist_error(server, @config.pgp_fingerprint)
          end
        end

        private def show_server_list : Nil
          @chat.hide_all
          @settings.hide_all
          @add_server.hide_all
          @server_list.show_all
          @server_list.focus
          @screen.render
        end

        private def show_add_server : Nil
          @server_list.hide_all
          @settings.hide_all
          @chat.hide_all
          @add_server.show_all
          @add_server.focus
          @screen.render
        end

        private def show_settings : Nil
          @server_list.hide_all
          @chat.hide_all
          @add_server.hide_all
          @settings.show_all
          @settings.focus
          @screen.render
        end

        private def connect_to_server(server : ServerEntry) : Nil
          @server_list.set_status("Connecting to #{server.name}…")
          @chat.connect(server)
        rescue ex : Socket::ConnectError | IO::TimeoutError | Socket::Error
          @server_list.clear_status
          @server_list.show_connect_error(server, ex.message || "Unknown error")
        end

        # Called by @chat.on_connected — server list is still visible at this point.
        private def show_chat : Nil
          @server_list.hide_all
          @settings.hide_all
          @add_server.hide_all
          @chat.show_all
          @screen.render
        end

        private def handle_ctrl_c : Nil
          if @chat.visible?
            @chat.disconnect
            show_server_list
          else
            clean_exit
          end
        end

        private def clean_exit : Nil
          @screen.destroy
          exit 0
        end

        private def save_config : Nil
          path = Selen.client_config_path.to_s
          File.open(path, "w") { |f| @config.to_yaml(f) }
        rescue
          # Non-fatal
        end
      end
    end
  end
end
