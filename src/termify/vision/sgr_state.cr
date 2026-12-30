module Termify::Vision
  # The style last sent to the terminal, and the shortest sequence from it
  # to the next one. Attributes are turned off as well as on, so nothing bleeds
  # from one span into the next.
  class SgrState
    # Bold and dim share one "off" code, so turning off either turns off both.
    private INTENSITY = {Style::Attr::Bold, Style::Attr::Dim}

    # Each attribute with its "on" and "off" codes.
    private CODES = {
      {Style::Attr::Bold, ANSI::SGR::BOLD, ANSI::SGR::NORMAL_INTENSITY},
      {Style::Attr::Dim, ANSI::SGR::DIM, ANSI::SGR::NORMAL_INTENSITY},
      {Style::Attr::Italic, ANSI::SGR::ITALIC, ANSI::SGR::NO_ITALIC},
      {Style::Attr::Underline, ANSI::SGR::UNDERLINE, ANSI::SGR::NO_UNDERLINE},
      {Style::Attr::Reverse, ANSI::SGR::REVERSE, ANSI::SGR::NO_REVERSE},
      {Style::Attr::Strikethrough, ANSI::SGR::STRIKETHROUGH, ANSI::SGR::NO_STRIKETHROUGH},
    }

    # Nil when the terminal's style is unknown.
    @current : Style? = nil

    # Send RGB colours as they are when *truecolor* is true; otherwise send the
    # nearest of the 256 palette colours.
    def initialize(@truecolor : Bool = true)
    end

    # Forget the terminal's style, so the next transition starts with a reset. Call `#finish`
    # first, since that does not end a link.
    def reset : Nil
      @current = nil
    end

    # The sequence that takes the terminal from the last style to *style*, and
    # records *style* as current. Empty when the terminal is already there.
    def transition(style : Style) : String
      from = @current
      @current = style
      return "" if from == style

      link = style.link == from.try(&.link) ? "" : link_to(style.link)
      codes = [] of String
      if from
        changed_attributes(from.attrs, style.attrs, codes)
        codes << ANSI.fg_params(palette(style.fg)) unless from.fg == style.fg
        codes << ANSI.bg_params(palette(style.bg)) unless from.bg == style.bg
      else
        codes << ANSI::SGR::RESET.to_s
        changed_attributes(Style::Attr::None, style.attrs, codes)
        codes << ANSI.fg_params(palette(style.fg)) unless style.fg == Style::DEFAULT_COLOR
        codes << ANSI.bg_params(palette(style.bg)) unless style.bg == Style::DEFAULT_COLOR
      end
      codes.empty? ? link : link + ANSI.sgr(codes.join(';'))
    end

    # Ends a link that is open, so that nothing written after the frame belongs to it.
    def finish : String
      open = @current.try(&.link)
      reset
      open ? ANSI::Hyperlink::CLOSE : ""
    end

    private def link_to(url : String?) : String
      url ? ANSI::Hyperlink.open(url) : ANSI::Hyperlink::CLOSE
    end

    # *color* as the terminal can show it.
    private def palette(color : ANSI::Color) : ANSI::Color
      return color if @truecolor
      color.is_a?(Colorize::ColorRGB) ? ANSI.nearest_256(color) : color
    end

    # Append the codes that turn attributes off or on going from *from* to
    # *to*. When bold or dim goes off, the shared code turns both off and the
    # one still wanted is turned back on.
    private def changed_attributes(from : Style::Attr, to : Style::Attr, codes : Array(String)) : Nil
      intensity_off = INTENSITY.any? { |attr| from.includes?(attr) && !to.includes?(attr) }
      codes << ANSI::SGR::NORMAL_INTENSITY.to_s if intensity_off
      CODES.each do |attr, on_code, off_code|
        was = from.includes?(attr)
        now = to.includes?(attr)
        if INTENSITY.includes?(attr)
          codes << on_code.to_s if now && (!was || intensity_off)
        elsif was != now
          codes << (now ? on_code : off_code).to_s
        end
      end
    end
  end
end
