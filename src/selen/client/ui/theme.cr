require "crysterm"

module Selen
  module Client
    module UI
      module Theme
        include Crysterm

        # ── Palette ──────────────────────────────────────────────────────────
        # Use ANSI color names so Crysterm/Tput maps them correctly.
        FG_PRIMARY  = "white"
        FG_DIM      = "gray"
        FG_ACCENT   = "cyan"
        FG_SUCCESS  = "green"
        FG_ERROR    = "red"
        FG_WARN     = "yellow"
        FG_BORDER   = "gray"

        # ── Single source of truth for name colors ───────────────────────
        # Each entry pairs a human-readable name with its ANSI code.
        # Both the settings screen display label AND the swatch color must
        # derive from the same entry to stay in sync.
        NAME_COLORS = [
          {name: "red",     code: 1},
          {name: "green",   code: 2},
          {name: "yellow",  code: 3},
          {name: "blue",    code: 4},
          {name: "magenta", code: 5},
          {name: "cyan",    code: 6},
          {name: "white",   code: 7},
        ]

        # ── ANSI 256-color code → Crysterm tag name ───────────────────────
        COLOR_TAG = {
          1 => "red",
          2 => "green",
          3 => "yellow",
          4 => "blue",
          5 => "magenta",
          6 => "cyan",
          7 => "white",
        }

        def self.color_tag(code : Int32) : String
          COLOR_TAG.fetch(code, "white")
        end

        # Look up the display name for a numeric color code.
        def self.color_name(code : Int32) : String
          entry = NAME_COLORS.find { |c| c[:code] == code }
          entry ? entry[:name] : "color #{code}"
        end

        # ── Shared styles ────────────────────────────────────────────────────

        def self.panel_style : Style
          Style.new(
            fg: FG_PRIMARY,
            border: Border.new(fg: FG_BORDER)
          )
        end

        def self.header_style : Style
          Style.new(
            fg: FG_ACCENT,
            border: Border.new(fg: FG_BORDER)
          )
        end

        def self.input_style : Style
          Style.new(
            fg: FG_PRIMARY,
            border: Border.new(fg: FG_ACCENT)
          )
        end

        def self.dim_style : Style
          Style.new(fg: FG_DIM)
        end

        def self.error_overlay_style : Style
          Style.new(
            fg: FG_PRIMARY,
            border: Border.new(fg: FG_ERROR)
          )
        end
      end
    end
  end
end
