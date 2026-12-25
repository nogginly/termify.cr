require "./view"

module Termify::Vision
  # A view that does something when it is pressed, with the mouse or the space bar.
  # `Button` and `CheckBox` are two; extend it for another, and define `#press`.
  #
  # A click counts when the mouse button is released, and only if the pointer is still
  # on the view. So a press can be abandoned by sliding off.
  abstract class Pressable < View
    # Whether the pointer is on this view, with the mouse button that was pressed here
    # still held. To draw the difference, ask this in `#draw`.
    getter? pressed = false

    # Do what pressing this view does.
    abstract def press : Nil

    # Whether *key* presses this view.
    def pressed_by?(key : Key) : Bool
      key.char?(' ')
    end

    def focusable? : Bool
      true
    end

    # Losing the focus abandons a press, since a dialog may have opened in the middle
    # of it, and the release will then never arrive.
    def focus_changed(focused : Bool) : Nil
      @pressed = false unless focused
    end

    def handle(event : Event) : Bool
      case event
      when Key
        return false unless pressed_by?(event)
        press
        true
      when Mouse
        event.button.left? && follow(event)
      else
        false
      end
    end

    private def follow(event : Mouse) : Bool
      inside = event.x >= 0 && event.y >= 0 && event.x < bounds.width && event.y < bounds.height
      case event.action
      when .press?
        @pressed = true
      when .drag?
        @pressed = inside && focused?
      when .release?
        chosen = pressed? && inside
        @pressed = false
        press if chosen
      else
        return false
      end
      true
    end
  end
end
