require "crysterm"
require "../../config"
require "../../../crypto/pgp"
require "../theme"
require "../helpers"

module Selen
  module Client
    module UI
      module Screens
        # Settings screen: profile, identity, data sections.
        # Uses raw key capture throughout — no TextBox widgets to avoid OverflowError.
        class Settings
          include Crysterm

          @on_back : Proc(Nil)?

          # Raw-input state
          @editing_name   = false
          @edit_buffer    = ""
          @confirm_mode   : Symbol? = nil   # :regenerate | :delete
          @confirm_buffer = ""

          @settings_box : Widget::Box?
          @confirm_box  : Widget::Box?
          @confirm_text : Widget::Box?

          def initialize(@screen : Screen, @config : Config)
            @widgets = [] of Widget
            build_ui
          end

          # ── Callbacks ──────────────────────────────────────────────────────

          def on_back(&block : -> Nil) : Nil
            @on_back = block
          end

          # ── Visibility ────────────────────────────────────────────────────

          def show_all : Nil
            rebuild_content
            @widgets.each(&.show)
            @screen.render
          end

          def hide_all : Nil
            @widgets.each(&.hide)
            # Confirm overlay is not in @widgets; hide it explicitly so it
            # doesn't linger when switching away from settings.
            @confirm_box.try(&.hide)
            @confirm_mode   = nil
            @confirm_buffer = ""
          end

          def focus : Nil
            @settings_box.try(&.focus)
          end

          # ── Build ─────────────────────────────────────────────────────────

          private def build_ui : Nil
            box = Widget::Box.new(
              top: 0, left: 0,
              width: "100%", height: "100%",
              label: " Settings ",
              style: Theme.panel_style,
              scrollable: true,
              keys: true
            )
            @screen.append box
            @settings_box = box
            @widgets << box

            # Confirm overlay (Box only — no TextBox inside)
            confirm_box = Widget::Box.new(
              top: "center", left: "center",
              width: 54, height: 9,
              label: " Confirm ",
              style: Style.new(fg: "white", border: Border.new(fg: "yellow")),
              visible: false
            )
            @screen.append confirm_box
            @confirm_box = confirm_box
            # NOT added to @widgets — confirm overlay is managed separately so
            # show_all / hide_all don't make it visible unexpectedly.

            confirm_text = Widget::Box.new(
              parent: confirm_box,
              top: 1, left: 2, width: "100%-4", height: 6,
              content: "",
              parse_tags: true,
              style: Style.new(fg: "white")
            )
            @confirm_text = confirm_text
            # NOT added to @widgets either (child of confirm_box)

            rebuild_content
            setup_keys
          end

          private def rebuild_content : Nil
            box = @settings_box || return
            fp = @config.pgp_fingerprint
            # Format full fingerprint in groups of 4 for readability and copyability.
            fp_display = fp.gsub(/(.{4})/, "\\1 ").strip

            # Both label and swatch must use the same code lookup so they match.
            color_tag  = Theme.color_tag(@config.name_color)
            color_name = Theme.color_name(@config.name_color)

            name_line = if @editing_name
              "  {bold}[1]{/bold}  Display Name     {cyan-fg}#{@edit_buffer}█{/cyan-fg}  {gray-fg}(Enter=save  Esc=cancel){/gray-fg}"
            else
              "  {bold}[1]{/bold}  Display Name     {bold}#{@config.nickname}{/bold}"
            end

            content = <<-CONTENT
\n  {bold}Profile{/bold}
  ─────────────────────────────────────────────
\n#{name_line}
  {bold}[2]{/bold}  Name Color       {#{color_tag}-fg}██{/#{color_tag}-fg} #{color_name}
\n
  {bold}Identity{/bold}
  ─────────────────────────────────────────────
\n  Fingerprint:  {gray-fg}#{fp_display}{/gray-fg}
  {bold}[r]{/bold}  Regenerate keypair
\n
  {bold}Data{/bold}
  ─────────────────────────────────────────────
\n  Config dir: {gray-fg}~/.config/selen/{/gray-fg}
  {bold}[d]{/bold}  {red-fg}Delete all data{/red-fg}
\n
  {gray-fg}[Esc]  Back{/gray-fg}
CONTENT

            box.set_content content, true
          end

          private def setup_keys : Nil
            @screen.on(Event::KeyPress) do |e|
              next unless visible?

              # ── Confirm overlay active ─────────────────────────────────────
              if @confirm_mode
                handle_confirm_key(e)
                next
              end

              # ── Name editing mode ──────────────────────────────────────────
              if @editing_name
                handle_name_edit_key(e)
                next
              end

              # ── Normal mode ────────────────────────────────────────────────
              case e.char
              when '1'
                start_name_edit
              when '2'
                cycle_color
              when 'r'
                start_confirm(:regenerate,
                  "{yellow-fg}Regenerate keypair?{/yellow-fg}\n\n" \
                  "This changes your identity. Servers and users\n" \
                  "will see you as a new person.\n\n" \
                  "{gray-fg}[y] Yes   [n] No   [Esc] Cancel{/gray-fg}")
              when 'd'
                start_confirm(:delete,
                  "{red-fg}Delete ALL Selen data?{/red-fg}\n\n" \
                  "Removes keys, config, and server list.\n\n" \
                  "Type {bold}DELETE{/bold} then Enter to confirm:\n" \
                  "{cyan-fg}#{@confirm_buffer}{/cyan-fg}█")
              end

              case e.key
              when Tput::Key::Escape
                @on_back.try(&.call)
              end
            end
          end

          # ── Name edit key handler ─────────────────────────────────────────

          private def handle_name_edit_key(e : Event::KeyPress) : Nil
            case e.key
            when Tput::Key::Enter
              finish_name_edit
            when Tput::Key::Escape
              @editing_name = false
              @edit_buffer  = ""
              rebuild_content
              @screen.render
            when Tput::Key::Backspace, Tput::Key::CtrlH
              @edit_buffer = @edit_buffer[0..-2] unless @edit_buffer.empty?
              rebuild_content
              @screen.render
            else
              if c = e.char
                next_c = c.to_s
                # Accept printable ASCII + unicode letters
                if UI::Helpers.printable?(c) && @edit_buffer.size < 20
                  @edit_buffer += next_c
                  rebuild_content
                  @screen.render
                end
              end
            end
          end

          # ── Confirm key handler ────────────────────────────────────────────

          private def handle_confirm_key(e : Event::KeyPress) : Nil
            mode = @confirm_mode || return

            if mode == :regenerate
              case e.char
              when 'y', 'Y'
                close_confirm
                regenerate_key
              when 'n', 'N'
                close_confirm
              end
              case e.key
              when Tput::Key::Escape
                close_confirm
              end

            elsif mode == :delete
              case e.key
              when Tput::Key::Enter
                if @confirm_buffer == "DELETE"
                  close_confirm
                  delete_all_data
                else
                  @confirm_buffer = ""
                  refresh_confirm_text
                end
              when Tput::Key::Escape
                close_confirm
              when Tput::Key::Backspace, Tput::Key::CtrlH
                @confirm_buffer = @confirm_buffer[0..-2] unless @confirm_buffer.empty?
                refresh_confirm_text
              else
                if c = e.char
                  if UI::Helpers.printable?(c)
                    @confirm_buffer += c.to_s
                    refresh_confirm_text
                  end
                end
              end
            end
          end

          # ── Helpers ───────────────────────────────────────────────────────

          private def start_name_edit : Nil
            @edit_buffer  = @config.nickname
            @editing_name = true
            rebuild_content
            @screen.render
          end

          private def finish_name_edit : Nil
            val = @edit_buffer.strip
            unless val.empty? || val.size > 20
              @config.nickname = val
              save_config
            end
            @editing_name = false
            @edit_buffer  = ""
            rebuild_content
            @screen.render
          end

          private def cycle_color : Nil
            palette = Theme::NAME_COLORS
            idx = palette.index { |c| c[:code] == @config.name_color } || 0
            @config.name_color = palette[(idx + 1) % palette.size][:code]
            save_config
            rebuild_content
            @screen.render
          end

          private def start_confirm(mode : Symbol, message : String) : Nil
            @confirm_mode   = mode
            @confirm_buffer = ""
            box = @confirm_box   || return
            text = @confirm_text || return
            text.set_content message, true
            box.show
            @screen.render
          end

          private def close_confirm : Nil
            @confirm_mode   = nil
            @confirm_buffer = ""
            @confirm_box.try(&.hide)
            rebuild_content
            @screen.render
          end

          private def refresh_confirm_text : Nil
            text = @confirm_text || return
            existing = text.content
            # Update just the buffer line (last line of delete confirm message)
            updated = existing.gsub(
              /\{cyan-fg\}[^{]*\{\/cyan-fg\}█/,
              "{cyan-fg}#{@confirm_buffer}{/cyan-fg}█"
            )
            text.set_content updated, true
            @screen.render
          end

          private def regenerate_key : Nil
            old_fp = @config.pgp_fingerprint
            begin
              new_fp = Crypto::PGP.generate_keypair(@config.nickname, "#{@config.nickname}@selen")
              if old_fp != new_fp && !old_fp.empty?
                Process.run("gpg",
                  ["--homedir", Crypto::PGP.homedir, "--batch", "--yes",
                   "--delete-secret-and-public-key", old_fp],
                  output: Process::Redirect::Close, error: Process::Redirect::Close
                ) rescue nil
              end
              @config.pgp_fingerprint = new_fp
              save_config
              rebuild_content
              @screen.render
            rescue ex
              @settings_box.try do |b|
                b.set_content b.content + "\n{red-fg}Error: #{ex.message}{/red-fg}", true
              end
              @screen.render
            end
          end

          private def delete_all_data : Nil
            data_dir = Selen.selen_dir.to_s
            FileUtils.rm_rf(data_dir) rescue nil
            @screen.destroy
            puts "\nAll Selen data deleted. Goodbye."
            exit 0
          end

          private def visible? : Bool
            @widgets.first?.try(&.visible?) || false
          end

          private def save_config : Nil
            path = Selen.client_config_path.to_s
            File.open(path, "w") { |f| @config.to_yaml(f) }
          rescue
          end
        end
      end
    end
  end
end
