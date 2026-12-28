require "./group"

module Termify::Vision
  # A group whose windows overlap. The window in focus is always on top: giving
  # the focus to a window, or to anything in it, raises it. Views that are not
  # windows stay beneath them all, whenever they were added, and a `Dialog` stays
  # above them all.
  #
  # Windows can hang over the left, right and bottom edges, but never so far that
  # the title cannot be dragged back. An override of `#layout` must call `super`.
  class Desktop < Group
    # How many columns of a window's title row always show.
    private REACH = 4

    # Whether the click that brings a window into focus also goes to the view
    # under it. When false, that click does nothing more.
    property? click_through = true

    # Brings the next window into focus, visiting them all in turn. Nil for none.
    property next_window_key : Key? = Key.new(Key::Name::F6)

    # As `next_window_key`, in the opposite order. Nil for none.
    property previous_window_key : Key? = Key.new(Key::Name::F6, Modifiers::Shift)

    # Pressed once, lets the arrow keys move and resize the window in focus; see
    # `Window#start_arranging`. Nil for none.
    property arrange_key : Key? = Key.new(Key::Name::F5, Modifiers::Ctrl)

    # A window keeps the position it was given, and shows as near to it as this
    # size allows. So one moved by a shrinking screen returns when it grows.
    def layout : Nil
      @children.each { |child| child.settle if child.is_a?(Window) }
    end

    # The position nearest to *rect* at which the title of a window that size can
    # be reached. *rect* itself while the desktop has no size yet.
    def within_reach(rect : Rect) : Rect
      return rect if bounds.empty?

      showing = {REACH, rect.width, bounds.width}.min
      x = rect.x.clamp(showing - rect.width, bounds.width - showing)
      y = rect.y.clamp(0, bounds.height - 1)
      Rect.new(x, y, rect.width, rect.height)
    end

    # The windows, bottom first, also those that are hidden or disabled, but none that are modal.
    def windows : Array(Window)
      @children.select(Window).reject(&.modal?)
    end

    # Bounds of this size in the middle of the desktop.
    def centered(width : Int32, height : Int32) : Rect
      Rect.new((bounds.width - width) // 2, (bounds.height - height) // 2, width, height)
    end

    # Add *view*. A window opens on top, in focus.
    def add(view : View, bounds : Rect = view.bounds) : View
      super
      view.focus if view.is_a?(Window)
      view
    end

    # Bring the bottom window to the top and into focus. When no window is in
    # focus, return to the top one instead. Returns false when there are none.
    def next_window : Bool
      windows = usable_windows
      return false if windows.empty?

      (windows.last.active? ? windows.first : windows.last).focus
    end

    # Undo what `#next_window` does: put the top window beneath the others and
    # bring the one below it into focus.
    def previous_window : Bool
      top = usable_windows.last?
      return false unless top
      return top.focus unless top.active?

      @children.reject!(&.same?(top))
      @children.insert(slot_beneath_windows, top)
      usable_windows.last.focus
    end

    # Let the arrow keys arrange the top window, which comes into focus if it was
    # not. Returns false when there is none, or a dialog is open.
    def arrange_window : Bool
      window = usable_windows.last?
      return false unless window

      window.start_arranging
      window.arranging?
    end

    # The window keys. As shortcuts they work wherever the focus is, unless a
    # view on the focus chain takes the key first.
    def shortcut(key : Key) : Bool
      case key
      when next_window_key     then next_window
      when previous_window_key then previous_window
      when arrange_key         then arrange_window
      else                          false
      end
    end

    protected def current=(view : View?)
      super
      return unless view.is_a?(Window)

      @children.reject!(&.same?(view))
      @children.insert(slot_for(view), view)
    end

    protected def slot_for(view : View) : Int32
      if view.modal?
        super
      elsif view.is_a?(Window)
        @children.index(&.modal?) || @children.size
      else
        slot_beneath_windows
      end
    end

    # The top window, or a view beneath them all when none can be used.
    protected def next_current : View?
      usable_windows.last? || super
    end

    private def usable_windows : Array(Window)
      windows.select(&.available?)
    end

    private def slot_beneath_windows : Int32
      @children.index(&.is_a?(Window)) || @children.size
    end
  end
end
