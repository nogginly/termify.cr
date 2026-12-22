module Termify::Vision
  # Keys held down during a key press or a mouse action, combinable as flags.
  # The values are the bits terminals use to report them.
  @[Flags]
  enum Modifiers
    Shift
    Alt
    Ctrl
    Super
  end
end
