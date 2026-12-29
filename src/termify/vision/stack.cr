require "./division"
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

    # Free cells between one child and the next.
    getter gap : Int32

    @slots = {} of View => Division::Slot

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
      @slots[view] = Division::Slot.new(size, min)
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
    protected def lengths(total : Int32, & : View -> Int32?) : Array(Int32)
      children = placed_children
      division(children).lengths(total) { |index| yield children[index] }
    end

    # The least length at which no child goes short, or nil if that cannot be known.
    protected def total(& : View -> Int32?) : Int32?
      children = placed_children
      division(children).total { |index| yield children[index] }
    end

    private def division(children : Array(View)) : Division
      Division.new(children.map { |child| slot(child) }, gap)
    end

    # All but those that are hidden and an open dialog, which is on top of the others.
    protected def placed_children : Array(View)
      visible_children.reject(&.modal?)
    end

    protected def fit?(child : View) : Bool
      slot(child).size == Flex::Fit
    end

    private def slot(child : View) : Division::Slot
      @slots[child]? || Division::Slot.new(Flex::Fill, 0)
    end
  end
end
