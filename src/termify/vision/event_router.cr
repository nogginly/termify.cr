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
  # - A move of the pointer goes to what is under it. The view that took the last one is told
  #   when another does, or none.
  # - While a modal view is open, keys and mouse actions stay within it. Those it
  #   leaves alone go no further, except Ctrl-C and Ctrl-Z: whether those end or suspend
  #   the program is for the application to say, whatever is open.
  # - An open `Popup` is offered keys and mouse actions before all of these. Escape, or a
  #   press elsewhere, closes it, and so does the focus leaving the view it hangs from.
  # - A resize sets the root's size.
  class EventRouter
    getter root : View

    # The view that took a press not yet released, and the button pressed.
    @holder : View? = nil
    @held = Mouse::Button::None

    # The view that took the last move of the pointer.
    @pointed : View? = nil

    # The popup open when last asked.
    @popup : Popup? = nil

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
      in Key    then popup_key(event) || within_modal(event) { |scope| key(event, scope) }
      in Paste  then within_modal(event) { |scope| along_focus_chain(event, scope) }
      in Mouse  then popup_mouse(event) || within_modal(event) { |scope| mouse(event, scope) }
      in Resize then resize(event)
      end
    end

    # Yield the view that input is limited to: the topmost modal, or the root.
    # With a modal open *event* counts as handled, whatever became of it, unless it is
    # one for the application.
    private def within_modal(event : Event, & : View -> Bool) : Bool
      modal = root.top_modal
      handled = yield(modal || root)
      handled || !(modal.nil? || control_key?(event))
    end

    # These only arrive when `Session` was told not to deal with them itself.
    private def control_key?(event : Event) : Bool
      event.is_a?(Key) && (event.char?('c', :ctrl) || event.char?('z', :ctrl))
    end

    # Offer *event* to an open popup. Escape closes one that has no use for it.
    private def popup_key(event : Key) : Bool
      popup = Popup.open_in(root)
      return false unless popup
      return true if popup.content.handle(event)
      return false unless event.name?(:escape)

      popup.dismiss
      true
    end

    # Give an open popup what happens over it. A press elsewhere closes it, and then does what
    # it would have done, unless `Desktop#click_through` is off. A press on the view it hangs
    # from is for that to deal with.
    private def popup_mouse(event : Mouse) : Bool
      popup = Popup.open_in(root)
      return false unless popup
      return within_popup(popup, event) if popup.bounds.contains?(event.x, event.y) || held_in?(popup)
      return false if !event.action.press? || over_owner?(popup, event)

      popup.dismiss
      !click_through?(popup)
    end

    private def within_popup(popup : Popup, event : Mouse) : Bool
      return follow(event, popup.content) if @holder && !event.action.press?

      taker = offer(popup.content, event)
      point(taker) if event.action.move?
      if event.action.press?
        @holder = taker
        @held = event.button
      end
      true
    end

    private def held_in?(popup : Popup) : Bool
      @holder.try(&.inside?(popup.content)) || false
    end

    private def over_owner?(popup : Popup, event : Mouse) : Bool
      owner = popup.owner
      return false unless owner

      x, y = owner.origin
      Rect.new(x, y, owner.bounds.width, owner.bounds.height).contains?(event.x, event.y)
    end

    private def click_through?(popup : Popup) : Bool
      view = popup.owner
      while view
        return view.click_through? if view.is_a?(Desktop)
        view = view.parent
      end
      true
    end

    private def key(event : Key, scope : View) : Bool
      along_focus_chain(event, scope) || tab(event) || shortcut(scope, event)
    end

    private def resize(event : Resize) : Bool
      root.bounds = Rect.new(0, 0, event.width, event.height)
      true
    end

    private def along_focus_chain(event : Event, scope : View) : Bool
      view = root.focus_end
      loop do
        return used_by(view) if view.usable? && view.handle(event)
        parent = view.parent
        return false if parent.nil? || view.same?(scope)
        view = parent
      end
    end

    # Tell every group around *view* that it used a key or a paste.
    private def used_by(view : View) : Bool
      group = view.parent
      while group
        group.input_used
        group = group.parent
      end
      true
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
      view.is_a?(Group) && view.visible_children.reverse.any? { |child| child.enabled? && shortcut(child, key) }
    end

    private def mouse(event : Mouse, scope : View) : Bool
      case event.action
      in .press?           then press(event, scope)
      in .drag?, .release? then follow(event, scope)
      in .move?            then point(offer_within(scope, event))
      in .scroll?          then !offer_within(scope, event).nil?
      end
    end

    # Remember that *view* took a move, and tell the one that took the last that it is over.
    private def point(view : View?) : Bool
      last = @pointed
      @pointed = view
      last.try(&.pointer_left) unless last.try(&.object_id) == view.try(&.object_id)
      !view.nil?
    end

    private def offer_within(scope : View, event : Mouse) : View?
      parent = scope.parent
      offer(scope, parent ? event.relative_to(*parent.origin) : event)
    end

    # A second button goes to whoever holds the first. A second press of the
    # same button means its release never arrived, so it starts afresh.
    private def press(event : Mouse, scope : View) : Bool
      return follow(event, scope) if @holder && event.button != @held

      @holder = offer_within(scope, event)
      @held = event.button
      !@holder.nil?
    end

    # Send a drag or release to the view that took the press. One that has since
    # left the tree, is hidden or disabled, or is now behind a modal view, gets nothing, and neither does
    # anything else.
    private def follow(event : Mouse, scope : View) : Bool
      holder = @holder
      return false unless holder

      @holder = nil if event.action.release? && event.button == @held
      holder.handle(event.relative_to(*holder.origin)) if holder.inside?(scope) && holder.usable?
      true
    end

    # Offer *event*, in the coordinates of *view*'s parent, to what is under the
    # pointer: children first, topmost before the rest, then *view* itself.
    # Returns the view that took it.
    #
    # A disabled child takes nothing, but what is beneath it does not get the event either. It
    # goes on to *view*, so that the wheel scrolls whatever the child is in.
    private def offer(view : View, event : Mouse) : View?
      return unless view.bounds.contains?(event.x, event.y)

      local = event.relative_to(view.bounds.x, view.bounds.y)
      return view if stopped_by_window?(view, local)

      if view.is_a?(Group)
        view.visible_children.reverse_each do |child|
          break if !child.enabled? && child.bounds.contains?(local.x, local.y)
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

    # Dismiss the last popup if the focus is no longer in the view it hangs from. It is not
    # showing then, but would be back with the focus.
    private def close_popup_left_behind : Nil
      last = @popup
      @popup = Popup.open_in(root)
      return unless last && (owner = last.owner)

      last.dismiss unless root.focus_end.inside?(owner)
    end

    # Tell views whose focus changed since last asked. `#route` does this itself;
    # call it after changing views in any other way.
    #
    # Comparing catches a focus that moved because a view was removed, or because
    # `View#focus` was called, as well as by Tab or a press.
    def report_focus : Nil
      close_popup_left_behind
      last = @focused
      view = root.focus_end
      now = view.focusable? ? view : nil
      return if now.try(&.object_id) == last.try(&.object_id)

      @focused = now
      last.try(&.focus_changed(false))
      now.try(&.focus_changed(true))
    end
  end
end
