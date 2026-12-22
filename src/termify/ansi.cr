require "colorize"

require "./ansi/*"

module Termify
  # Single source of truth for all ANSI escape sequences.
  # The renderer and stylesheet never hardcode sequences -- they reference this module.
  #
  # Colors are expressed as ANSI::Color values (ColorANSI, Color256, ColorRGB).
  # Use ANSI.fg / ANSI.bg to convert them to escape sequences.
  module ANSI
    alias Color = Colorize::Color | Color256

    # -------------------------------------------------------------------------
    # SGR attributes
    # -------------------------------------------------------------------------

    RESET         = "\e[0m"
    ERASE_LINE    = "\e[K"
    BOLD          = "\e[1m"
    DIM           = "\e[2m"
    ITALIC        = "\e[3m"
    UNDERLINE     = "\e[4m"
    STRIKETHROUGH = "\e[9m"
    REVERSE       = "\e[7m"

    # Primary Device Attributes request (DA1). Every terminal answers it, with a
    # reply ending in `c`, so it marks the end of the replies to anything sent
    # before it.
    DEVICE_ATTRIBUTES_REQUEST = "\e[c"

    # SGR parameter codes, for building one combined sequence with `.sgr`.
    module SGR
      RESET            =  0
      BOLD             =  1
      DIM              =  2
      ITALIC           =  3
      UNDERLINE        =  4
      REVERSE          =  7
      STRIKETHROUGH    =  9
      NORMAL_INTENSITY = 22 # turns off both bold and dim
      NO_ITALIC        = 23
      NO_UNDERLINE     = 24
      NO_REVERSE       = 27
      NO_STRIKETHROUGH = 29
    end

    # One SGR sequence from *params*, already joined with `;`: `sgr("1;31")`
    # is `"\e[1;31m"`. Empty *params* give an empty string, not a reset.
    def self.sgr(params : String) : String
      params.empty? ? "" : "\e[#{params}m"
    end

    # -------------------------------------------------------------------------
    # Color helpers -- convert ANSI::Color to SGR parameters or sequences.
    # ColorANSI values are the fg codes directly; bg = fg + 10.
    # Color256 and ColorRGB use the extended-color format.
    # -------------------------------------------------------------------------

    # SGR parameters selecting *color* as the foreground: `"31"`, `"38;5;196"`.
    def self.fg_params(color : ANSI::Color) : String
      case color
      when Colorize::ColorANSI          then color.value.to_s
      when Colorize::Color256, Color256 then "38;5;#{color.value}"
      when Colorize::ColorRGB           then "38;2;#{color.red};#{color.green};#{color.blue}"
      else
        ""
      end
    end

    # SGR parameters selecting *color* as the background: `"41"`, `"48;5;21"`.
    def self.bg_params(color : ANSI::Color) : String
      case color
      when Colorize::ColorANSI          then (color.value + 10).to_s
      when Colorize::Color256, Color256 then "48;5;#{color.value}"
      when Colorize::ColorRGB           then "48;2;#{color.red};#{color.green};#{color.blue}"
      else
        ""
      end
    end

    def self.fg(color : ANSI::Color) : String
      sgr(fg_params(color))
    end

    def self.bg(color : ANSI::Color) : String
      sgr(bg_params(color))
    end

    # -------------------------------------------------------------------------
    # Writing
    # -------------------------------------------------------------------------

    # Repeat a character using ANSI 'n' repetitions
    def self.repeat(char : String, times : Int32) : String
      return "" if times <= 0
      return char if times == 1
      "#{char}\e[#{times - 1}b"
    end
  end
end
