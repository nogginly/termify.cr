require "./percent"

module Termify::Vision
  # :nodoc:
  # Divides a length among parts that follow one another with a gap between them: the children
  # of a `Stack`, or the columns or rows of a `Grid`. The blocks are given the index of a part,
  # and return the length it would like, or nil when it has no wish.
  struct Division
    record Slot, size : Stack::Size, min : Int32 = 0

    def initialize(@slots : Array(Slot), @gap : Int32)
    end

    # The length that each part gets of *total*.
    #
    # 1. In order, each gets its size, or its minimum if it is to fill.
    # 2. Those that fill share the rest and their minimums equally. The highest minimum goes
    #    first, so that one above the equal share is met before the others divide what is
    #    left. A cell that does not divide goes to the first.
    def lengths(total : Int32, & : Int32 -> Int32?) : Array(Int32)
      room = Math.max(total - gaps, 0)
      left = room
      fills = [] of Int32
      sizes = @slots.map_with_index do |slot, index|
        size = fixed(slot, room) { yield index }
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
      in Int32       then size
      in Percent     then size.of(room)
      in Stack::Flex then size.fit? ? yield : nil
      end
    end

    # The least length at which no part goes short, or nil if one that has no size of its own
    # has no wish either. Those that fill count as much as the largest of them, because they
    # get equal shares. A percentage has nothing to be a share of here, and counts as `:fit`.
    def total(& : Int32 -> Int32?) : Int32?
      sum = gaps
      largest = fills = 0
      @slots.each_with_index do |slot, index|
        size = slot.size
        wish = size.is_a?(Int32) ? size : yield index
        return if wish.nil? && slot.min.zero?

        wish = Math.max(wish || 0, slot.min)
        if size.is_a?(Stack::Flex) && size.fill?
          fills += 1
          largest = Math.max(largest, wish)
        else
          sum += wish
        end
      end
      sum + fills * largest
    end

    private def gaps : Int32
      @gap * Math.max(@slots.size - 1, 0)
    end
  end
end
