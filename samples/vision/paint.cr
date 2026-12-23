require "../../src/termify/vision"

include Termify::Vision

# Paint into a surface and print it as plain text. No terminal control is used:
# this is the grid itself, before anything is emitted.
#
#   ops run samples/vision/paint.cr
surface = Surface.new(34, 11)
screen = Painter.new(surface)

screen.border(kind: Painter::Border::Rounded)
screen.text(2, 0, " Vision M2 ")

# Two overlapping boxes; the second is drawn over the first. Text goes into a
# painter for each box's inside, so it is clipped there and never hits a border.
left = screen.within(Rect.new(2, 1, 16, 5))
left.border
inside = left.within(Rect.new(1, 1, 14, 3))
inside.text(0, 0, "漢字 window")
inside.text(0, 1, "clipped: 漢字漢字漢字")

right = screen.within(Rect.new(13, 4, 19, 5))
right.fill
right.border(kind: Painter::Border::Double)
inside = right.within(Rect.new(1, 1, 17, 3))
inside.text(0, 0, "on top of left")
inside.text(0, 1, "half: 漢字")

# Overwrite the right half of a wide glyph: its left half is blanked.
inside.text(9, 1, "x")

screen.text(2, 9, "Every line is 34 columns wide.")

puts surface

# The same box partly off each side. It is cut off, border and all, and never
# slides or shrinks to fit.
[-2, 8].each do |x|
  narrow = Surface.new(12, 3)
  box = Painter.new(narrow).within(Rect.new(x, 0, 10, 3))
  box.border
  box.within(Rect.new(1, 1, 8, 1)).text(0, 0, "漢字 ab")
  puts "", "x = #{x}", narrow
end
