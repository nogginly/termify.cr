require "../../src/termify/vision"

include Termify::Vision

# Copying to the clipboard of whoever is looking, wherever the program runs.
#
#   Enter           on a button, copy that text. The line below says how it was sent
#   Tab             go to the next button, and to the field
#   paste           into the field, as you always do in your terminal: Cmd-V or
#                   Ctrl-Shift-V. It must be what was copied
#   Escape          quit. What was copied must still be there to paste
#
# Try it here, over SSH, and in tmux or GNU Screen. Where only the terminal was asked,
# nothing says whether it did it, so the field is the only test.
#
#   ops run samples/vision/clipboard.cr

TEXTS = {
  "Short" => "Hello from Vision",
  "Wide"  => "漢字 👨‍👩‍👧 é",
  "Long"  => (1..60).join(' ') { |number| "word#{number}" },
}

def describe(route : Clipboard::Route) : String
  return "Not copied" if route.none?
  ways = [] of String
  ways << "a command" if route.command?
  ways << "tmux" if route.tmux?
  ways << "the terminal, if it allows it" if route.terminal?
  "Sent by #{ways.join(", and ")}"
end

class Panel < Group
  getter buttons = {} of String => Button
  getter status = Label.new("Nothing copied yet")

  @field = TextField.new

  def initialize
    TEXTS.each_key { |name| buttons[name] = Button.new(name) }
    buttons.each_value { |button| add(button) }
    add(status)
    add(@field)
  end

  def layout : Nil
    left = 1
    buttons.each_value do |button|
      button.bounds = Rect.new(left, 0, button.width, 1)
      left += button.width + 1
    end
    status.bounds = Rect.new(1, 2, bounds.width - 2, 1)
    @field.bounds = Rect.new(1, 4, bounds.width - 2, 1)
  end
end

panel = Panel.new
desktop = Desktop.new
desktop.add(Window.new("Clipboard", Rect.new(4, 2, 60, 7), panel))

App.run(desktop) do |app|
  panel.buttons.each do |name, button|
    button.on_press { panel.status.text = describe(app.copy(TEXTS[name])) }
  end
  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
puts "Session closed cleanly."
