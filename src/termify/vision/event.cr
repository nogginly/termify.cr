module Termify::Vision
  # Text pasted in one go, however many lines. Every line ending is `\n`.
  # Other control characters are left as they came.
  record Paste, text : String

  # The screen must be drawn again, at this many columns and rows. Sent when the
  # terminal changes size, and also when it lost what it showed: after Ctrl-Z
  # and `fg`, the size is usually what it was.
  record Resize, width : Int32, height : Int32

  # Anything an application can be told about.
  alias Event = Key | Mouse | Paste | Resize
end
