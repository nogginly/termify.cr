module Termify::Vision
  # A rectangle of cells. `right` and `bottom` are exclusive, so a rectangle
  # covers columns `x...right` and rows `y...bottom`. A negative width or height
  # is stored as zero, which makes every empty rectangle have zero area.
  struct Rect
    getter x : Int32
    getter y : Int32
    getter width : Int32
    getter height : Int32

    def initialize(@x : Int32, @y : Int32, width : Int32, height : Int32)
      @width = Math.max(width, 0)
      @height = Math.max(height, 0)
    end

    # The first column to the right of the rectangle.
    def right : Int32
      x + width
    end

    # The first row below the rectangle.
    def bottom : Int32
      y + height
    end

    def empty? : Bool
      width.zero? || height.zero?
    end

    def contains?(column : Int32, row : Int32) : Bool
      column >= x && column < right && row >= y && row < bottom
    end

    # The cells covered by both rectangles. Empty when they do not overlap.
    def intersect(other : Rect) : Rect
      left = Math.max(x, other.x)
      top = Math.max(y, other.y)
      Rect.new(left, top, Math.min(right, other.right) - left, Math.min(bottom, other.bottom) - top)
    end
  end
end
