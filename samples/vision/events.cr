require "../../src/termify/vision"

include Termify::Vision

# Show the latest events as they arrive, as many as fit. Type, click, drag, use the wheel,
# paste several lines, resize the window. Ctrl-Z then `fg` must return to a
# complete picture; `q` or Ctrl-C must leave a clean shell.
#
#   ops run samples/vision/events.cr
#   ops run samples/vision/events.cr -- motion   # report every mouse movement
KEPT = 200

def modified(modifiers : Modifiers, what : String) : String
  modifiers.none? ? what : "#{modifiers.to_s.gsub(" | ", "-")}-#{what}"
end

def describe(event : Event) : String
  case event
  in Key
    code = event.code
    "key     #{modified(event.modifiers, code.is_a?(Char) ? code.inspect : code.to_s)}"
  in Mouse
    "mouse   #{modified(event.modifiers, "#{event.action} #{event.button}")} at #{event.x},#{event.y}"
  in Paste
    "paste   #{event.text.lines.size} lines, #{event.text.size} characters: #{event.text.inspect}"
  in Resize
    "resize  #{event.width}x#{event.height}"
  end
end

def draw(session : Session, history : Array(String)) : Nil
  painter = Painter.new(session.surface)
  bottom = painter.bounds.height - 1
  shown = history.last({bottom - 3, 0}.max)

  painter.fill
  shown.each_with_index { |line, row| painter.text(2, row + 1, line) }
  painter.border
  painter.text(2, 0, " Events, newest last ")
  painter.text(2, bottom - 1, "CSI u: #{session.capabilities.csi_u? ? "yes" : "no"}   q quit   Ctrl-Z suspend   Ctrl-C")
  session.present
end

history = [] of String
tracking = ARGV.includes?("motion") ? MouseTracking::Motion : MouseTracking::Drag

Session.open(mouse: tracking) do |session|
  loop do
    draw(session, history)
    event = session.next_event
    next unless event
    break if event.is_a?(Key) && event.char?('q')

    history << describe(event)
    history.shift if history.size > KEPT
  end
end
puts "Session closed cleanly."
