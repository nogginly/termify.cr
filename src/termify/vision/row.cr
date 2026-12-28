require "./stack"

module Termify::Vision
  # Places its children side by side, each as high as the row. For their widths, see `Stack`.
  #
  # ```
  # body = Termify::Vision::Row.new(gap: 1)
  # body.add(sessions, size: 25.percent, min: 16)
  # body.add(conversation)
  # ```
  class Row < Stack
    # The columns it needs to show all of its children, or nil if one of them has no wish.
    def width : Int32?
      total(&.width)
    end

    # As high as the highest of its children, at the widths they would get.
    def height_for(width : Int32) : Int32?
      heights = placed_children.zip(lengths(width, &.width)).compact_map { |child, size| child.height_for(size) }
      heights.max?
    end

    private def length : Int32
      bounds.width
    end

    private def wanted(child : View) : Int32?
      child.width
    end

    private def place(child : View, start : Int32, size : Int32) : Nil
      child.bounds = Rect.new(start, 0, size, bounds.height)
    end

    # Measuring a width can take long, so only those that matter here are measured.
    private def wish(child : View) : Wish
      Wish.new(child, fit?(child) ? child.width : nil, child.height_for(child.bounds.width))
    end
  end
end
