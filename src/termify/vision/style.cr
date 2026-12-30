module Termify::Vision
  # How a cell is drawn: foreground, background and attributes. The default
  # colour is a value of its own, `DEFAULT_COLOR`, meaning "leave the terminal's
  # colour alone", so partial-screen use keeps the user's background.
  struct Style
    # Text attributes, combinable as flags.
    @[Flags]
    enum Attr : UInt8
      Bold
      Dim
      Italic
      Underline
      Reverse
      Strikethrough
    end

    # The terminal's own foreground or background colour.
    DEFAULT_COLOR = Colorize::ColorANSI::Default

    getter fg : ANSI::Color
    getter bg : ANSI::Color
    getter attrs : Attr

    # What the terminal opens when the user asks it to, or nil: see `ANSI::Hyperlink`. This is
    # apart from a click, which goes to the view.
    getter link : String?

    def initialize(@fg : ANSI::Color = DEFAULT_COLOR, @bg : ANSI::Color = DEFAULT_COLOR,
                   @attrs : Attr = Attr::None, @link : String? = nil)
    end

    # Default colours, no attributes.
    DEFAULT = new

    # A copy with the given fields replaced.
    def copy_with(fg : ANSI::Color = self.fg, bg : ANSI::Color = self.bg, attrs : Attr = self.attrs,
                  link : String? = self.link) : Style
      Style.new(fg, bg, attrs, link)
    end
  end
end
