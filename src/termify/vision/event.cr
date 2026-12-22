module Termify::Vision
  # Text pasted in one go, however many lines. Every line ending is `\n`.
  # Other control characters are left as they came.
  record Paste, text : String

  # The terminal changed size, in columns and rows.
  record Resize, width : Int32, height : Int32

  # Anything an application can be told about.
  alias Event = Key | Mouse | Paste | Resize
end
