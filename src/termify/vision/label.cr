require "./view"

module Termify::Vision
  Theme.register("label")

  # Text that is only shown, on as many rows as it has lines. Lines are not wrapped:
  # what does not fit is cut off.
  #
  # ```
  # status = Termify::Vision::Label.new("Ready")
  # status.text = "Saved"
  # ```
  #
  # Its looks are the theme's section `label`. By default it looks like whatever it is
  # on.
  class Label < View
    property text : String

    def initialize(@text : String = "")
    end

    # The columns it needs to show its longest line.
    def width : Int32
      text.each_line.max_of? { |line| Glyph.width_of(line) } || 0
    end

    # The rows it needs to show every line.
    def height : Int32
      text.each_line.size
    end

    def draw(painter : Painter) : Nil
      style = painter.style("label")
      text.each_line.with_index { |line, row| painter.text(0, row, line, style) }
    end
  end
end
