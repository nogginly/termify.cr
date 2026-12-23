require "../../src/termify/vision"

include Termify::Vision

# Bounce a box around the alternate screen at about 30 frames a second, with
# the last frame's size in bytes at the top. Every way out must leave a clean
# shell, echoing normally, with no `reset`:
#
#   q        quit
#   x        raise an exception (its backtrace prints on the normal screen)
#   Ctrl-C   interrupt
#   Ctrl-Z   suspend; `fg` carries on where it left off
#
#   ops run samples/vision/bounce.cr
BOX_WIDTH  = 14
BOX_HEIGHT =  3
FRAME      = 33.milliseconds

# Take events until the next frame is due. Returns true when asked to quit.
def quit?(session : Session) : Bool
  due = Time.instant + FRAME
  while event = session.next_event({due - Time.instant, Time::Span.zero}.max)
    next unless event.is_a?(Key)
    return true if event.char?('q')
    raise "x pressed: the session gives the screen back before this is shown" if event.char?('x')
  end
  false
end

Session.open do |session|
  x, y, step_x, step_y = 1, 2, 1, 1

  until quit?(session)
    # Read afresh for every frame: the window may have been resized.
    bounds = session.surface.bounds
    right = {bounds.width - BOX_WIDTH - 1, 1}.max
    bottom = {bounds.height - BOX_HEIGHT - 1, 2}.max
    x = x.clamp(1, right)
    y = y.clamp(2, bottom)

    painter = Painter.new(session.surface)
    painter.fill
    painter.text(1, 0, "#{session.last_frame_size} bytes   q quit   x raise   Ctrl-C   Ctrl-Z")
    painter.border(Rect.new(x, y, BOX_WIDTH, BOX_HEIGHT), kind: Painter::Border::Rounded)
    painter.within(Rect.new(x + 1, y + 1, BOX_WIDTH - 2, 1)).text(0, 0, " bounce 漢字")
    session.present

    step_x = -step_x unless (1..right).includes?(x + step_x)
    step_y = -step_y unless (2..bottom).includes?(y + step_y)
    x += step_x
    y += step_y
  end
end
puts "Session closed cleanly."
