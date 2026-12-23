module Termify::Vision
  # Decides which view of a tree gets each event. Knows nothing of terminals.
  #
  # - Keys and pastes go to the focused view, then to each parent in turn until
  #   one handles it. A Tab nobody handles moves the focus, and any other key is
  #   then offered to the rest of the tree as a shortcut.
  # - Mouse actions go to what is under the pointer, in reverse drawing order,
  #   until one handles it. Whoever takes a press also gets every drag, and the
  #   release, wherever the pointer goes.
  # - A press on a window that is not in focus brings it into focus first.
  # - A resize sets the root's size.
  class EventRouter
    getter root : View

    # The view that took a press not yet released, and the button pressed.
    @holder : View? = nil
    @held = Mouse::Button::None

    # The view last told that it has the focus.
    @focused : View? = nil

    def initialize(@root : View)
    end

    # Send *event* where it belongs, and tell views whose focus changed because of
    # it or since the last one. Returns false when no view wanted it.
    def route(event : Event) : Bool
      report_focus
      handled = dispatch(event)
      report_focus
      handled
    end

    private def dispatch(event : Event) : Bool
      case event
      in Key    then along_focus_chain(event) || tab(event) || shortcut(root, event)
      in Paste  then along_focus_chain(event)
      in Mouse  then mouse(event)
      in Resize then resize(event)
      end
    end

    private def resize(event : Resize) : Bool
      root.bounds = Rect.new(0, 0, event.width, event.height)
      true
    end

    private def along_focus_chain(event : Event) : Bool
      view = root.focus_end
      loop do
        return true if view.handle(event)
        parent = view.parent
        return false unless parent
        view = parent
      end
    end

    # Move the focus on Tab, or back on Shift-Tab, going round at the ends.
    private def tab(key : Key) : Bool
      if key.name?(:tab)
        move_focus(1)
      elsif key.name?(:tab, :shift)
        move_focus(-1)
      else
        false
      end
    end

    private def move_focus(step : Int32) : Bool
      views = tab_scope.tab_stops
      return false if views.empty?

      index = views.index(&.focused?) || 0
      views[(index + step) % views.size].focus
    end

    # The innermost view around the focused one that Tab stays within.
    private def tab_scope : View
      view = root.focus_end
      until view.tab_scope?
        parent = view.parent
        return view unless parent
        view = parent
      end
      view
    end

    # Offer *key* to *view* and everything in it, topmost first.
    private def shortcut(view : View, key : Key) : Bool
      return false if view.tab_scope? && !view.active?
      return true if view.shortcut(key)
      view.is_a?(Group) && view.children.reverse.any? { |child| shortcut(child, key) }
    end

    private def mouse(event : Mouse) : Bool
      case event.action
      in .press?           then press(event)
      in .drag?, .release? then follow(event)
      in .move?, .scroll?  then !offer(root, event).nil?
      end
    end

    # A second button goes to whoever holds the first. A second press of the
    # same button means its release never arrived, so it starts afresh.
    private def press(event : Mouse) : Bool
      return follow(event) if @holder && event.button != @held

      @holder = offer(root, event)
      @held = event.button
      !@holder.nil?
    end

    # Send a drag or release to the view that took the press. One that has since
    # left the tree gets nothing, and neither does anything else.
    private def follow(event : Mouse) : Bool
      holder = @holder
      return false unless holder

      @holder = nil if event.action.release? && event.button == @held
      holder.handle(event.relative_to(*holder.origin)) if holder.root.same?(root)
      true
    end

    # Offer *event*, in the coordinates of *view*'s parent, to what is under the
    # pointer: children first, topmost before the rest, then *view* itself.
    # Returns the view that took it.
    private def offer(view : View, event : Mouse) : View?
      return unless view.bounds.contains?(event.x, event.y)

      local = event.relative_to(view.bounds.x, view.bounds.y)
      return view if stopped_by_window?(view, local)

      if view.is_a?(Group)
        view.children.reverse_each do |child|
          taker = offer(child, local)
          return taker if taker
        end
      end
      view if taken?(view, local)
    end

    # Bring *view* into focus if it is a window that a press found out of focus.
    # Returns true when the press should do nothing more.
    private def stopped_by_window?(view : View, event : Mouse) : Bool
      return false unless event.action.press? && view.is_a?(Window)
      return false if view.active?

      view.focus
      !view.passes_click?(event.x, event.y)
    end

    private def taken?(view : View, event : Mouse) : Bool
      pressed = event.action.press? && view.focusable?
      view.focus if pressed
      view.handle(event) || pressed
    end

    # Comparing around every event catches a focus that moved because a view was
    # removed, or because `View#focus` was called, as well as by Tab or a press.
    private def report_focus : Nil
      last = @focused
      view = root.focus_end
      now = view.focusable? ? view : nil
      return if now.same?(last)

      @focused = now
      last.try(&.focus_changed(false))
      now.try(&.focus_changed(true))
    end
  end
end
