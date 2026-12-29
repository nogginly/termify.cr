module Termify::Vision
  # Something on the screen: it draws itself and may handle events. Applications
  # extend this class for what they show, and `Group` for what holds other views.
  #
  # A view works in its own coordinates, for drawing and for the mouse: (0, 0) is
  # its top-left cell wherever it sits. It never touches the terminal. It changes
  # its own state, and `App` draws every view again after each batch of events.
  abstract class View
    # The group this view is in, or nil for a root or a view not in use.
    getter parent : Group? = nil

    # Position and size, in the parent's coordinates.
    getter bounds : Rect = Rect.new(0, 0, 0, 0)

    # Whether this view shows. A hidden one keeps its state and its place among the others, but
    # is not drawn, gets no events, and a `Row` or `Column` gives it no room. The same goes for
    # everything in it. The one at the root always shows.
    #
    # When the view that has the focus is hidden, another gets it. It returns when the view
    # shows again, unless the focus has been moved since.
    property? visible = true

    # Whether this view can be used. A disabled one is drawn in the theme's section `disabled`,
    # and gets no events. The same goes for everything in it, whose own `enabled?` stays as it
    # is, and counts again once this view is enabled. The one at the root is always enabled.
    #
    # The focus goes elsewhere and returns as for `visible?`.
    property? enabled = true

    # Draw everything this view shows. The painter's area is the view's bounds.
    abstract def draw(painter : Painter) : Nil

    # Act on *event* and return true, or return false to let it go on: a key to
    # the parent, a mouse action to whatever is beneath, then to the parent.
    def handle(event : Event) : Bool
      false
    end

    # Act on *key* and return true. Offered to views wherever the focus is, once
    # the focused view, its parents and Tab have all left the key alone. Views in
    # a window that is not in focus are left out.
    def shortcut(key : Key) : Bool
      false
    end

    # True for a view that can have the keyboard focus. A press on it focuses it
    # and goes no further, whatever `#handle` returns.
    def focusable? : Bool
      false
    end

    # Where the text cursor goes in this view, or nil for none. Only the focused
    # view is asked, after each time everything is drawn.
    def cursor : {Int32, Int32}?
      nil
    end

    # What to show over everything else while this view, or one in it, has the focus. Nil for
    # nothing, which is also what closes it. See `Popup`.
    def popup : Popup?
      nil
    end

    # The row the user is working in while this view has the focus, or nil for all of
    # them. A `ScrollView` around it keeps that in sight.
    def focus_row : Int32?
      cursor.try(&.last)
    end

    # Called after the size changes. A group places its children here, and is also
    # called when one of them would like another height.
    def layout : Nil
    end

    # The columns this view would like, to show all it has without wrapping, or nil when it has
    # no wish. A `Row` asks for it when the view's size is `:fit`. How wide the view is now is
    # in `#bounds`.
    #
    # This too can be asked before every frame.
    def width : Int32?
      nil
    end

    # The rows this view would like when it is *width* columns wide, or nil when it has no
    # wish and takes what it is given. The group around it decides.
    #
    # It is asked before every frame, so remember an answer that is slow to work out: see
    # `Memo`. A view whose content decides its height, such as text that wraps, should
    # define this. So should a group, from the heights of its children.
    def height_for(width : Int32) : Int32?
      nil
    end

    # Lay out every group in which something would like another height than before. `App`
    # calls this before each frame. Call it yourself to draw views without an `App`.
    def update_layout : Nil
    end

    # Called after this view gains or loses the focus. To draw the difference,
    # ask `#focused?` in `#draw`.
    def focus_changed(focused : Bool) : Nil
    end

    # Called when the pointer goes elsewhere, if this view took the last `Mouse::Action::Move`.
    # To follow the pointer, return true for those in `#handle`. The terminal only reports them
    # when `App.run` is given `mouse: Termify::Vision::MouseTracking::Motion`.
    def pointer_left : Nil
    end

    # Run the block once when *span* has passed, as `App#after` does. The view at the root
    # passes it to the `App` that shows it, so without one it never runs.
    def after(span : Time::Span, &block : ->) : Nil
      root.timer.try(&.call(span, block))
    end

    # What `#after` calls, on the view at the root. `App` sets it. A spec can set it to run the
    # blocks when it likes.
    property timer : Proc(Time::Span, Proc(Nil), Nil)? = nil

    # Put *text* on the user's clipboard, and return how it was sent. The view at the
    # root passes it to the `App` that shows it, so without one nothing happens.
    # See `App#copy`.
    def copy(text : String) : Clipboard::Route
      copier = root.copier
      copier ? copier.call(text) : Clipboard::Route::None
    end

    # What `#copy` calls, on the view at the root. `App` sets it. A spec can set it to
    # see what a view copies.
    property copier : Proc(String, Clipboard::Route)? = nil

    # Move or resize.
    def bounds=(bounds : Rect) : Rect
      occupy(bounds)
      bounds
    end

    # Give this view the focus, or for a group, the view in it that last had it.
    # Returns false, having done nothing, when neither can have it, or it is hidden or
    # disabled. For a view behind a modal one, this takes effect when that closes, and for one
    # in a group that is hidden or disabled, when that has the focus again.
    def focus : Bool
      return false if focusables.empty? || !available?

      view : View = self
      until view.modal?
        group = view.parent
        break unless group
        group.current = view
        break unless group.available?
        view = group
      end
      true
    end

    # True for the one view that keys go to first.
    def focused? : Bool
      focusable? && root.focus_end.same?(self)
    end

    # True for the focused view and every view that contains it. A root is always
    # active.
    def active? : Bool
      root.focus_end.inside?(self)
    end

    # True when this view is *other*, or somewhere within it.
    def inside?(other : View) : Bool
      view : View? = self
      while view
        return true if view.same?(other)
        view = view.parent
      end
      false
    end

    # True when neither this view nor any group around it is hidden.
    def shown? : Bool
      group = parent
      group.nil? || (visible? && group.shown?)
    end

    # True when this view can get events: neither it nor any group around it is hidden or
    # disabled.
    def usable? : Bool
      group = parent
      group.nil? || (available? && group.usable?)
    end

    # `usable?`, whatever is around it.
    protected def available? : Bool
      parent.nil? || (visible? && enabled?)
    end

    # True for a view that gets all input for as long as it is in the tree.
    def modal? : Bool
      false
    end

    # The modal view within this one that is getting all input, if any.
    def top_modal : View?
      nil
    end

    # The view at the top of the tree this one is in.
    def root : View
      view : View = self
      while group = view.parent
        view = group
      end
      view
    end

    # Where this view's (0, 0) is, counted from outside the root.
    def origin : {Int32, Int32}
      x = bounds.x
      y = bounds.y
      group = parent
      while group
        x += group.bounds.x
        y += group.bounds.y
        group = group.parent
      end
      {x, y}
    end

    # The cursor of the focused view, counted from outside this one. Nil when it has
    # none, or when that is beyond the edge of a view that contains it.
    def focused_cursor : {Int32, Int32}?
      view = focus_end
      view.cursor.try { |x, y| view.seen_from_outside(self, x, y) }
    end

    # Where (x, y) in this view is, counted from outside *container*. Nil when it is beyond
    # the edge of this view or of one around it, up to *container*.
    protected def seen_from_outside(container : View, x : Int32, y : Int32) : {Int32, Int32}?
      view = self
      loop do
        return if x < 0 || y < 0 || x >= view.bounds.width || y >= view.bounds.height

        x += view.bounds.x
        y += view.bounds.y
        parent = view.parent
        return {x, y} if parent.nil? || view.same?(container)
        view = parent
      end
    end

    # Every view here that can have the focus.
    def focusables : Array(View)
      focusable? ? [self] of View : [] of View
    end

    # True for a view that Tab neither leaves nor enters, such as a window.
    def tab_scope? : Bool
      false
    end

    # The views here that Tab visits, in order: those that can have the focus,
    # except inside another `#tab_scope?`.
    def tab_stops : Array(View)
      focusable? ? [self] of View : [] of View
    end

    # The end of the focus chain that starts at this view.
    def focus_end : View
      self
    end

    # Take up *bounds*, and lay out if the size changed.
    protected def occupy(bounds : Rect) : Nil
      resized = bounds.width != @bounds.width || bounds.height != @bounds.height
      @bounds = bounds
      layout if resized
    end

    protected def parent=(@parent : Group?)
    end
  end
end
