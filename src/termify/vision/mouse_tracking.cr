module Termify::Vision
  # What the mouse reports to a session. Any level but `None` takes over the
  # terminal's own text selection, which then usually needs Shift.
  enum MouseTracking
    None
    # Presses, releases and the wheel.
    Click
    # As `Click`, and movement while a button is held.
    Drag
    # As `Drag`, and all other movement: an event for every cell crossed.
    Motion

    # The sequence that starts it; empty for `None`.
    def sequence : String
      case self
      in .none?   then ""
      in .click?  then ANSI::Mouse.track_clicks
      in .drag?   then ANSI::Mouse.track_drags
      in .motion? then ANSI::Mouse.track_motion
      end
    end
  end
end
