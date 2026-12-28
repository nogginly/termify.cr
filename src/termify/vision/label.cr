require "./view"

module Termify::Vision
  Theme.register("label")

  # Text that is only shown. Each line has a row of its own, and what does not fit is cut
  # off. With *wrap*, a line that is too long goes on in the next row instead.
  #
  # ```
  # status = Termify::Vision::Label.new("Ready")
  # status.text = "Saved"
  # help = Termify::Vision::Label.new(long_text, wrap: true)
  # ```
  #
  # Its looks are the theme's section `label`. By default it looks like whatever it is
  # on.
  class Label < View
    property text : String

    # Whether lines that are too long go on in the next row. See `Wrap`.
    property? wrap : Bool

    @rows = Memo({String, Int32}, Array(String)).new
    @width = Memo(String, Int32).new

    def initialize(@text : String = "", *, @wrap : Bool = false)
    end

    # The columns it needs to show its longest line on one row.
    def width : Int32
      @width.get(text) { text.each_line.max_of? { |line| Glyph.width_of(line) } || 0 }
    end

    # The rows it needs to show every line, if none is wrapped.
    def height : Int32
      text.each_line.size
    end

    def height_for(width : Int32) : Int32?
      wrap? ? rows(width).size : height
    end

    def draw(painter : Painter) : Nil
      style = painter.style("label")
      visible = painter.visible
      lines = wrap? ? rows(bounds.width).each : text.each_line
      lines.skip(visible.y).first(visible.height).each_with_index(visible.y) do |line, row|
        painter.text(0, row, line, style)
      end
    end

    private def rows(width : Int32) : Array(String)
      @rows.get({text, width}) { Wrap.rows(text, width) }
    end
  end
end
