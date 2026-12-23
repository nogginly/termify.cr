module Termify::Vision
  # Something done with the mouse, at column *x* and row *y* of the surface,
  # counted from 0.
  struct Mouse
    enum Action
      Press
      Release
      # Moved with `button` held down.
      Drag
      # Moved with no button held down.
      Move
      # One step of the wheel; `button` says which way.
      Scroll
    end

    enum Button
      None
      Left
      Middle
      Right
      Back
      Forward
      WheelUp
      WheelDown
      WheelLeft
      WheelRight
    end

    getter action : Action
    getter button : Button
    getter x : Int32
    getter y : Int32
    getter modifiers : Modifiers

    def initialize(@action : Action, @button : Button, @x : Int32, @y : Int32,
                   @modifiers : Modifiers = Modifiers::None)
    end

    # The same action, with its position counted from (*column*, *row*).
    def relative_to(column : Int32, row : Int32) : Mouse
      Mouse.new(action, button, x - column, y - row, modifiers)
    end
  end
end
