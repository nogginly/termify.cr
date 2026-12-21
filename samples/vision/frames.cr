require "../../src/termify/vision"

include Termify::Vision

# Present three frames, first into memory with their bytes shown, then on the
# terminal one second apart:
#
#   1. everything, because the terminal's content is unknown;
#   2. one changed cell, which costs one cursor move, a reset and one glyph;
#   3. no change at all, which must cost nothing.
#
#   ops run samples/vision/frames.cr
STEPS = [
  ->(painter : Painter) do
    painter.border(kind: Painter::Border::Rounded)
    painter.text(2, 1, "frame 1: 漢字")
    nil
  end,
  ->(painter : Painter) { painter.text(8, 1, "2"); nil },
  ->(_painter : Painter) { nil },
]

# Play the steps into *backend*, pausing between frames. Returns the bytes each
# frame wrote.
def play(backend : Backend, pause : Time::Span = Time::Span.zero) : Array(Int32)
  surface = Surface.new(24, 3)
  painter = Painter.new(surface)
  STEPS.map do |step|
    step.call(painter)
    sent = surface.present(backend) ? backend.last_frame_size : 0
    sleep pause
    sent
  end
end

memory = IO::Memory.new
backend = Backend.new(memory)
start = 0
play(backend).each_with_index(1) do |size, number|
  bytes = memory.to_s.byte_slice(start, size)
  start += size
  puts "Frame #{number}: #{size} bytes"
  puts "  #{bytes.inspect}" unless size.zero?
end

puts
puts "Now on the terminal..."
sleep 2.seconds
print Termify::ANSI::Clear.screen
sizes = play(Backend.new(STDOUT), 1.second)
print Termify::ANSI::Cursor.to(1, 5)
puts "Frames wrote #{sizes.join(", ")} bytes."
