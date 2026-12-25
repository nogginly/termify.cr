module Termify::Vision
  # A partial style: what a theme says about one section, or about one state of
  # it. Each property has a value or is not set. An attribute can be set to off,
  # so that a state can turn off what its section turns on.
  #
  # ```
  # Termify::Vision::Look.new(fg: Colorize::ColorANSI::White, bold: true)
  # Termify::Vision::Look.new(bold: false)
  # ```
  #
  # `fg` and `bg` are the colours to be seen. `reverse` exchanges the colours that
  # were there before this look, never the ones it sets itself. So with
  # `reverse: true, bg: yellow` on white text over green, the text is green and
  # what it is on is yellow.
  struct Look
    getter fg : ANSI::Color?
    getter bg : ANSI::Color?
    getter bold : Bool?
    getter dim : Bool?
    getter italic : Bool?
    getter underline : Bool?
    getter reverse : Bool?
    getter strikethrough : Bool?

    # The line style of a frame. Only `Painter#frame` uses it.
    getter border : Painter::Border?

    def initialize(*, @fg : ANSI::Color? = nil, @bg : ANSI::Color? = nil,
                   @bold : Bool? = nil, @dim : Bool? = nil, @italic : Bool? = nil,
                   @underline : Bool? = nil, @reverse : Bool? = nil, @strikethrough : Bool? = nil,
                   @border : Painter::Border? = nil)
    end

    # This look with *other* laid over it: each property is that of *other* where it
    # is set there.
    def merge(other : Look) : Look
      Look.new(fg: pick(fg, other.fg), bg: pick(bg, other.bg),
        bold: pick(bold, other.bold), dim: pick(dim, other.dim), italic: pick(italic, other.italic),
        underline: pick(underline, other.underline), reverse: pick(reverse, other.reverse),
        strikethrough: pick(strikethrough, other.strikethrough), border: pick(border, other.border))
    end

    private def pick(mine, theirs)
      theirs.nil? ? mine : theirs
    end

    # *attrs* with those set here turned on or off. Leaves reverse alone, since
    # that is a matter of colours.
    def apply(attrs : Style::Attr) : Style::Attr
      {
        {Style::Attr::Bold, bold}, {Style::Attr::Dim, dim}, {Style::Attr::Italic, italic},
        {Style::Attr::Underline, underline}, {Style::Attr::Strikethrough, strikethrough},
      }.each do |attr, value|
        next if value.nil?
        attrs = value ? attrs | attr : attrs & ~attr
      end
      attrs
    end
  end
end
