require "./view"

module Termify::Vision
  Theme.register("disabled", Look.new(dim: true, bold: false))

  # A view that holds other views. They are drawn in the order they were added,
  # so the last is on top, and never outside the group. Tab visits them in the
  # same order.
  #
  # `Row` and `Column` place their children themselves. For anything they cannot do, extend
  # this class and override `#layout` to place the children. That is called whenever the
  # size changes, a child is added or removed, or a child would like another height. To
  # draw something of its own, override `#draw` and call `super`.
  #
  # A child that is not `View#visible?` is left out of everything but `#children`. One that is
  # not `View#enabled?` is only placed and drawn.
  #
  # A group remembers which child last had the focus. Following that from the
  # root down gives the focus chain, which ends at the one focused view.
  class Group < View
    @children = [] of View
    @current : View? = nil

    # What decides where a child is placed. The width is nil where it does not matter.
    private record Wish, view : View, width : Int32?, height : Int32?

    # What each child wanted when they were last placed.
    @placed = [] of Wish

    # The children, bottom first, also those that are hidden.
    def children : Array(View)
      @children.dup
    end

    # The children that show, bottom first.
    def visible_children : Array(View)
      @children.select(&.visible?)
    end

    # The children that can have the focus or get events, bottom first.
    private def available_children : Array(View)
      @children.select(&.available?)
    end

    # Put *view* on top of the others, at *bounds*, and return it. Raises
    # `ArgumentError` if it is already in a group.
    def add(view : View, bounds : Rect = view.bounds) : View
      raise ArgumentError.new("The view is already in a group") if view.parent

      @children.insert(slot_for(view), view)
      view.parent = self
      view.bounds = bounds
      view
    end

    # Take *view* out. If it had the focus here, the child above it gets it, or
    # the one below. Does nothing when *view* is not a child.
    def remove(view : View) : Nil
      index = @children.index(&.same?(view))
      return unless index

      @children.delete_at(index)
      view.parent = nil
      @current = @children[index]? || @children.last? if @current.try(&.same?(view))
    end

    # The child the focus chain goes through: the one that last had the focus, or
    # else the first that can have it.
    def current : View?
      last = @current
      return last if last && last.available? && !last.focusables.empty?
      next_current
    end

    # The child that has the focus when the one that last had it cannot.
    protected def next_current : View?
      available_children.find { |child| !child.focusables.empty? }
    end

    # Compares what the children want with what they wanted last time, so that no view
    # has to report a change. Widths go down the tree and heights come back up, so one
    # pass from the top is enough.
    def update_layout : Nil
      unless placed?
        layout
        @placed = visible_children.map { |child| wish(child) }
      end
      visible_children.each(&.update_layout)
    end

    private def placed? : Bool
      children = visible_children
      return false unless @placed.size == children.size
      children.each_with_index.all? { |child, index| @placed[index] == wish(child) }
    end

    private def wish(child : View) : Wish
      Wish.new(child, nil, child.height_for(child.bounds.width))
    end

    def draw(painter : Painter) : Nil
      visible_children.each do |child|
        inside = painter.within(child.bounds)
        inside = inside.disabled unless child.enabled?
        child.draw(inside) unless inside.clip.empty?
      end
    end

    # Called after a view somewhere in this group has used a key or a paste, or has moved its
    # cursor in some other way.
    def input_used : Nil
    end

    # A group can itself have the focus only when nothing in it can.
    def focusables : Array(View)
      inside = available_children.flat_map(&.focusables)
      return inside unless inside.empty?
      super
    end

    def tab_stops : Array(View)
      inside = available_children.reject(&.tab_scope?).flat_map(&.tab_stops)
      return inside unless inside.empty?
      super
    end

    # The last modal child, or a modal within it.
    def top_modal : View?
      visible_children.reverse_each do |child|
        modal = child.top_modal || (child.modal? ? child : nil)
        return modal if modal
      end
      nil
    end

    # Goes through an open modal, whichever child is current. The current child is
    # left alone, and so has the focus again once the modal is gone. The chain ends at a modal
    # that is disabled, which still keeps input from what is behind it.
    def focus_end : View
      child = top_modal || current
      return self unless child

      child.usable? ? child.focus_end : child
    end

    protected def current=(@current : View?)
    end

    # Where in `@children` to put *view* when it is added.
    protected def slot_for(view : View) : Int32
      @children.size
    end
  end
end
