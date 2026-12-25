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

    # Levels of each channel in the 6x6x6 cube of the 256-colour palette.
    private CUBE_LEVELS = {0, 95, 135, 175, 215, 255}

    # The palette entry closest to *color*: the nearest colour of the 6x6x6
    # cube (16-231) or of the grey ramp (232-255), whichever is closer.
    def self.nearest_256(color : Colorize::ColorRGB) : Colorize::Color256
      channels = {color.red, color.green, color.blue}.map(&.to_i)
      levels = channels.map { |value| (0..5).min_by { |level| (CUBE_LEVELS[level] - value).abs } }
      cube = levels.map { |level| CUBE_LEVELS[level] }
      grey_step = ((channels.sum // 3 - 8) / 10).round.to_i.clamp(0, 23)
      grey = 8 + 10 * grey_step

      if distance(channels, {grey, grey, grey}) < distance(channels, cube)
        Colorize::Color256.new((232 + grey_step).to_u8)
      else
        Colorize::Color256.new((16 + 36 * levels[0] + 6 * levels[1] + levels[2]).to_u8)
      end
    end

    private def self.distance(first : {Int32, Int32, Int32}, second : {Int32, Int32, Int32}) : Int32
      first.zip(second).sum { |(left, right)| (left - right) ** 2 }
    end

    def self.fg(color : ANSI::Color) : String
      sgr(fg_params(color))
    end

    def self.bg(color : ANSI::Color) : String
      sgr(bg_params(color))
    end

    # A colour written as `#` and six hexadecimal digits, and nothing else.
    private HEX_COLOR_RE = /\A#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})\z/

    # The colour called *name*, or nil if there is none: a name from
    # `Colorize::ColorANSI` or `Color256`, such as `light_blue` or `DeepSkyBlue1`,
    # or `#rrggbb`. A name in both means the one in `ColorANSI`, whose `default`
    # is the terminal's own colour.
    def self.color?(name : String) : Color?
      if match = HEX_COLOR_RE.match(name)
        Colorize::ColorRGB.new(match[1].to_u8(16), match[2].to_u8(16), match[3].to_u8(16))
      else
        Colorize::ColorANSI.parse?(name) || Color256.parse?(name)
      end
    end

    # The colour that *value* stands for: a colour itself, or anything `.color?` takes,
    # as a symbol or a string. Raises `ArgumentError` for a name that is no colour.
    def self.color(value : Color | Symbol | String) : Color
      return value unless value.is_a?(Symbol | String)

      color?(value.to_s) || raise ArgumentError.new("Unknown color: #{value}")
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
