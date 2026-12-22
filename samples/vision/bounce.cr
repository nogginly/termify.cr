require "../../src/termify/vision"

include Termify::Vision

# Bounce a box around the alternate screen at about 30 frames a second, with
# the last frame's size in bytes at the top. Every way out must leave a clean
# shell, echoing normally, with no `reset`:
#
#   q        quit
#   x        raise an exception (its backtrace prints on the normal screen)
#   Ctrl-C   SIGINT
#
# Ctrl-Z is not handled yet and leaves the alternate screen showing until `fg`.
#
#   ops run samples/vision/bounce.cr
BOX_WIDTH  = 14
BOX_HEIGHT =  3

Session.open do |session|
  keys = Channel(Char).new
  spawn do
    while key = session.terminal.input.read_char
      keys.send(key)
    end
  end

  bounds = session.surface.bounds
  painter = Painter.new(session.surface)
  x, y, step_x, step_y = 1, 2, 1, 1

  loop do
    select
    when key = keys.receive
      break if key == 'q'
      raise "x pressed: the session gives the screen back before this is shown" if key == 'x'
    when timeout(33.milliseconds)
    end

    painter.fill
    painter.text(1, 0, "#{session.last_frame_size} bytes   q quit   x raise   Ctrl-C")
    box = Rect.new(x, y, BOX_WIDTH, BOX_HEIGHT)
    painter.border(box, kind: Painter::Border::Rounded)
    painter.within(Rect.new(x + 1, y + 1, BOX_WIDTH - 2, 1)).text(0, 0, " bounce 漢字")
    session.present

    step_x = -step_x unless (1..bounds.width - BOX_WIDTH - 1).includes?(x + step_x)
    step_y = -step_y unless (2..bounds.height - BOX_HEIGHT - 1).includes?(y + step_y)
    x += step_x
    y += step_y
  end
end
puts "Session closed cleanly."
