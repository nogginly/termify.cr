require "./stack"

module Termify::Vision
  # Places its children one beneath another, each as wide as the column. For their heights,
  # see `Stack`.
  #
  # ```
  # screen = Termify::Vision::Column.new
  # screen.add(title, size: 1)
  # screen.add(conversation)
  # screen.add(prompt, size: :fit)
  # ```
  #
  # In a `ScrollView`, give the children `:fit`. With `:fill` they are all as high as the
  # highest of them.
  class Column < Stack
    # As wide as the widest of its children. Nil if none of them has a wish.
    def width : Int32?
      placed_children.compact_map(&.width).max?
    end

    # The rows it needs to show all of its children, or nil if one of them has no wish.
    def height_for(width : Int32) : Int32?
      total(&.height_for(width))
    end

    private def length : Int32
      bounds.height
    end

    private def wanted(child : View) : Int32?
      child.height_for(bounds.width)
    end

    private def place(child : View, start : Int32, size : Int32) : Nil
      child.bounds = Rect.new(0, start, bounds.width, size)
    end
  end
end
