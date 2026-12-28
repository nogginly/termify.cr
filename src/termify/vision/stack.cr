require "./group"
require "./percent"

module Termify::Vision
  # What `Row` and `Column` share: they place their children one after another, in the order
  # they were added.
  #
  # Each child has a size, which is its width in a row and its height in a column:
  #
  # - a number of cells, such as `3`
  # - `25.percent`, of the room there is once the gaps are taken off
  # - `:fit`, what the child would like. One with no wish, such as a `List`, gets `:fill`
  # - `:fill`, an equal share of what the others leave. This is the default
  #
  # With *min*, a child gets at least that much. When there is not room for all, the children
  # are served in order, and the last go short.
  #
  # A dialog can be added too. It keeps its own bounds and takes no room from the others.
  abstract class Stack < Group
    # The sizes that depend on something else.
    enum Flex
      Fit
      Fill
    end

    alias Size = Int32 | Percent | Flex

    private record Slot, size : Size, min : Int32

    # Free cells between one child and the next.
    getter gap : Int32

    @slots = {} of View => Slot

    def initialize(*, @gap : Int32 = 0)
      @slots.compare_by_identity
    end

    def gap=(@gap : Int32) : Int32
      layout
      gap
    end

    # Put *view* after the others and return it. Raises `ArgumentError` if it is already in a
    # group.
    def add(view : View, *, size : Size = Flex::Fill, min : Int32 = 0) : View
      add(view, view.bounds)
      @slots[view] = Slot.new(size, min)
      view
    end

    def remove(view : View) : Nil
      super
      @slots.delete(view) unless view.parent
    end

    # The room there is, in the direction the children follow each other.
    private abstract def length : Int32

    # What *child* would like, in that direction.
    private abstract def wanted(child : View) : Int32?

    private abstract def place(child : View, start : Int32, size : Int32) : Nil

    def layout : Nil
      start = 0
      placed_children.zip(lengths(length) { |child| wanted(child) }) do |child, size|
        place(child, start, size)
        start += size + gap
      end
    end

    # Divides *total* among the children. The block says what one of them would like.
    #
    # 1. In order, each gets its size, or its minimum if it is to fill.
    # 2. Those that fill share the rest and their minimums equally. The highest minimum goes
    #    first, so that one above the equal share is met before the others divide what is
    #    left. A cell that does not divide goes to the first.
    protected def lengths(total : Int32, & : View -> Int32?) : Array(Int32)
      room = Math.max(total - gaps, 0)
      left = room
      fills = [] of Int32
      sizes = placed_children.map_with_index do |child, index|
        slot = slot(child)
        size = fixed(slot, room) { yield child }
        fills << index unless size
        got = Math.max(size || 0, slot.min).clamp(0, left)
        left -= got
        got
      end
      share(sizes, fills, left)
      sizes
    end

    private def share(sizes : Array(Int32), fills : Array(Int32), left : Int32) : Nil
      left += fills.sum { |index| sizes[index] }
      waiting = fills.size
      fills.sort_by { |index| -sizes[index] }.each do |index|
        sizes[index] = Math.max(sizes[index], (left + waiting - 1) // waiting)
        left -= sizes[index]
        waiting -= 1
      end
    end

    # The size that *slot* asks for, or nil if it is to fill.
    private def fixed(slot : Slot, room : Int32, & : -> Int32?) : Int32?
      case size = slot.size
      in Int32   then size
      in Percent then size.of(room)
      in Flex    then size.fit? ? yield : nil
      end
    end

    # The least length at which no child goes short, or nil if one that has no size of its own
    # has no wish either. Those that fill count as much as the largest of them, because they
    # get equal shares. A percentage has nothing to be a share of here, and counts as `:fit`.
    protected def total(& : View -> Int32?) : Int32?
      sum = gaps
      largest = fills = 0
      placed_children.each do |child|
        slot = slot(child)
        size = slot.size
        wish = size.is_a?(Int32) ? size : yield child
        return if wish.nil? && slot.min.zero?

        wish = Math.max(wish || 0, slot.min)
        if size.is_a?(Flex) && size.fill?
          fills += 1
          largest = Math.max(largest, wish)
        else
          sum += wish
        end
      end
      sum + fills * largest
    end

    # All but those that are hidden and an open dialog, which is on top of the others.
    protected def placed_children : Array(View)
      visible_children.reject(&.modal?)
    end

    protected def fit?(child : View) : Bool
      slot(child).size == Flex::Fit
    end

    private def slot(child : View) : Slot
      @slots[child]? || Slot.new(Flex::Fill, 0)
    end

    private def gaps : Int32
      gap * Math.max(placed_children.size - 1, 0)
    end
  end
end
