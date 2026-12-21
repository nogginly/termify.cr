module Termify::Vision
  # A run of adjacent changed cells on one row: columns `x...x + length` of row
  # `y`. A span never begins on a `Cell::Occupancy::Continuation`.
  record Span, x : Int32, y : Int32, length : Int32
end
