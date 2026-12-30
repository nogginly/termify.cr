module Termify::Vision
  # Draws into an area of a `Surface`. Coordinates are relative to the area's
  # top-left corner, and nothing is drawn outside it.
  #
  # An area may be partly hidden, beyond its parent or off the surface. Whatever
  # draws in it need not know: it draws all of itself, and only what falls inside
  # `clip` shows.
  #
  # It also carries a `Theme`, and as `base` the colours of what is being drawn on.
  # Anything drawn with no style is drawn in those.
  #
  # One from `#disabled` also lays the theme's section `disabled` over everything drawn.
  #
  # A painter is a value: `#within` returns a new painter for a smaller area, and
  # `#on` one for another background, so nesting needs nothing restored afterwards.
  struct Painter
    # Line styles for `#border`.
    enum Border
      Single
      Double
      Rounded
      Heavy

      # Horizontal, vertical, then the top-left, top-right, bottom-left and
      # bottom-right corners.
      def chars : {Char, Char, Char, Char, Char, Char}
        case self
        in .single?  then {'─', '│', '┌', '┐', '└', '┘'}
        in .double?  then {'═', '║', '╔', '╗', '╚', '╝'}
        in .rounded? then {'─', '│', '╭', '╮', '╰', '╯'}
        in .heavy?   then {'━', '┃', '┏', '┓', '┗', '┛'}
        end
      end
    end

    getter surface : Surface

    # The area drawn into, in surface coordinates, hidden parts included.
    getter area : Rect

    # The part of `area` that shows, in surface coordinates. Always inside the
    # surface.
    getter clip : Rect

    getter theme : Theme

    # The colours being drawn on, those of the nearest container that painted a
    # background. Has no attributes, except reverse when the colours need it.
    getter base : Style

    def initialize(@surface : Surface, @area : Rect = surface.bounds, clip : Rect = surface.bounds,
                   @theme : Theme = Theme::DEFAULT, base : Style = Style::DEFAULT, @fades : Bool = false)
      @clip = area.intersect(clip).intersect(surface.bounds)
      @base = base.copy_with(attrs: base.attrs & Style::Attr::Reverse, link: nil)
    end

    # The whole area in this painter's own coordinates, hidden parts included.
    def bounds : Rect
      Rect.new(0, 0, area.width, area.height)
    end

    # A painter for *rect*, given in this painter's coordinates. It keeps the
    # position and size of *rect*, and shows only what this painter would.
    def within(rect : Rect) : Painter
      Painter.new(surface, Rect.new(area.x + rect.x, area.y + rect.y, rect.width, rect.height), clip, theme, base, @fades)
    end

    # A painter for the same area that draws everything as disabled. A `Group` gives this to a
    # child that is not `View#enabled?`.
    def disabled : Painter
      Painter.new(surface, area, clip, theme, base, true)
    end

    # The part of the area that can be seen, in its own coordinates. A view with a great
    # many rows can draw only these. Nothing is drawn outside it in any case.
    def visible : Rect
      Rect.new(clip.x - area.x, clip.y - area.y, clip.width, clip.height)
    end

    # The style of a section of the theme, with the states whose value is true. A
    # colour that the theme does not set is that of `base`. See `Theme#style`.
    #
    # ```
    # painter.text(0, 0, label, painter.style("button", focused: focused?))
    # ```
    def style(section : String, **states) : Style
      theme.style(section, base, **states)
    end

    # Paint the whole area as the background of a section, and return a painter
    # that draws on it. A container gives that to its children:
    #
    # ```
    # def draw(painter : Painter) : Nil
    #   super(painter.on("panel"))
    # end
    # ```
    #
    # Only the section's colours are used, since attributes are not passed on.
    def on(section : String, **states) : Painter
      painter = Painter.new(surface, area, clip, theme, style(section, **states), @fades)
      painter.fill
      painter
    end

    # Draw a one-cell frame around the edge of the area, in the style and with the
    # border of a section.
    def frame(section : String, **states) : Nil
      border(style: style(section, **states), kind: theme.border(section, **states))
    end

    # Write one glyph at (x, y).
    def put(x : Int32, y : Int32, glyph : Glyph, style : Style = base) : Nil
      surface.put_glyph(area.x + x, area.y + y, glyph, shown(style), clip)
    end

    # How *style* looks here.
    private def shown(style : Style) : Style
      @fades ? theme.over("disabled", style) : style
    end

    # Write *string* on row *y* from column *x*, advancing by each glyph's width.
    # Returns the column after the last glyph, whether or not it was visible.
    def text(x : Int32, y : Int32, string : String, style : Style = base) : Int32
      column = x
      style = shown(style)
      Glyph.each(string) do |glyph|
        surface.put_glyph(area.x + column, area.y + y, glyph, style, clip)
        column += glyph.width
      end
      column
    end

    # Fill *rect* with *char* in *style*, drawing nothing outside *rect*. A wide
    # *char* fills every other column; one that would cross the right edge of
    # *rect* leaves a blank.
    def fill(rect : Rect = bounds, style : Style = base, char : Char = ' ') : Nil
      target = within(rect)
      glyph = Glyph.new(char)
      step = Math.max(glyph.width, 1)
      style = shown(style)
      visible = target.clip
      (visible.y...visible.bottom).each do |row|
        (target.area.x...visible.right).step(step) { |column| surface.put_glyph(column, row, glyph, style, visible) }
      end
    end

    # Draw a one-cell frame around the edge of *rect*.
    def border(rect : Rect = bounds, style : Style = base, kind : Border = Border::Single) : Nil
      return if rect.empty?

      horizontal, vertical, top_left, top_right, bottom_left, bottom_right = kind.chars
      last_column = rect.right - 1
      last_row = rect.bottom - 1
      (rect.x + 1...last_column).each do |column|
        put(column, rect.y, Glyph.new(horizontal), style)
        put(column, last_row, Glyph.new(horizontal), style)
      end
      (rect.y + 1...last_row).each do |row|
        put(rect.x, row, Glyph.new(vertical), style)
        put(last_column, row, Glyph.new(vertical), style)
      end
      put(rect.x, rect.y, Glyph.new(top_left), style)
      put(last_column, rect.y, Glyph.new(top_right), style)
      put(rect.x, last_row, Glyph.new(bottom_left), style)
      put(last_column, last_row, Glyph.new(bottom_right), style)
    end
  end
end
