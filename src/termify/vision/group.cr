require "./view"

module Termify::Vision
  # A view that holds other views. They are drawn in the order they were added,
  # so the last is on top, and never outside the group. Tab visits them in the
  # same order.
  #
  # Extend it and override `#layout` to place the children whenever the size
  # changes. To draw something of its own, override `#draw` and call `super`.
  #
  # A group remembers which child last had the focus. Following that from the
  # root down gives the focus chain, which ends at the one focused view.
  class Group < View
    @children = [] of View
    @current : View? = nil

    # The children, bottom first.
    def children : Array(View)
      @children.dup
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
      return last if last && !last.focusables.empty?
      @children.find { |child| !child.focusables.empty? }
    end

    def draw(painter : Painter) : Nil
      @children.each { |child| child.draw(painter.within(child.bounds)) }
    end

    # A group can itself have the focus only when nothing in it can.
    def focusables : Array(View)
      inside = @children.flat_map(&.focusables)
      return inside unless inside.empty?
      super
    end

    def tab_stops : Array(View)
      inside = @children.reject(&.tab_scope?).flat_map(&.tab_stops)
      return inside unless inside.empty?
      super
    end

    # The last modal child, or a modal within it.
    def top_modal : View?
      @children.reverse_each do |child|
        modal = child.top_modal || (child.modal? ? child : nil)
        return modal if modal
      end
      nil
    end

    # Goes through an open modal, whichever child is current. The current child is
    # left alone, and so has the focus again once the modal is gone.
    def focus_end : View
      child = top_modal || current
      child ? child.focus_end : self
    end

    protected def current=(@current : View?)
    end

    # Where in `@children` to put *view* when it is added.
    protected def slot_for(view : View) : Int32
      @children.size
    end
  end
end
