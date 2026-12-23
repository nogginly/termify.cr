require "../../src/termify/vision"

include Termify::Vision

# Overlapping windows on a desktop, above a status bar. The double frame marks the
# window in focus, and reversed text the view in focus.
#
#   click            raise a window and focus it; also tick a box, see `c`
#   drag a title     move a window, also partly off the left, right or bottom
#   drag its corner  resize it, by the bottom right
#   m, or Ctrl-F5    press once, then: arrows move, Shift-arrows resize, Enter
#                    accepts, Escape puts the window back
#   Tab, Shift-Tab   move within the window
#   F6, Shift-F6     move between windows
#   space            tick the focused box
#   c                switch click-through: whether the click that raises a window
#                    also ticks the box under it
#   q                ask whether to quit, in a dialog; Escape cancels
#
# A dialog takes all input: windows behind it ignore clicks and keys. Its "about"
# button opens a second one on top, which Escape does not close. The button on the
# status bar opens that one too, and has the focus again afterwards. No window is
# then in focus, and F6 returns to the last one that was.
#
# The bar in the Download window is moved by another fiber, and must keep moving
# behind a dialog, and while a window is dragged or arranged.
#
# Make the terminal small and large again: windows move to stay within reach, then
# return.
#
#   ops run samples/vision/windows.cr
def highlight(view : View) : Style
  view.focused? ? Style.new(attrs: Style::Attr::Reverse) : Style::DEFAULT
end

class Backdrop < View
  def draw(painter : Painter) : Nil
    painter.fill(char: '·')
  end
end

class Text < View
  def initialize(@lines : Array(String))
  end

  def draw(painter : Painter) : Nil
    @lines.each_with_index { |line, row| painter.text(1, row, line) }
  end
end

class CheckBox < View
  def initialize(@label : String)
    @ticked = false
  end

  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
    painter.text(0, 0, "[#{@ticked ? 'x' : ' '}] #{@label}", highlight(self))
  end

  def handle(event : Event) : Bool
    chosen = case event
             when Key   then event.char?(' ')
             when Mouse then event.action.press?
             else            false
             end
    @ticked = !@ticked if chosen
    chosen
  end
end

# Fills up, then starts again.
class ProgressBar < View
  @percent = 0

  def advance : Nil
    @percent = (@percent + 1) % 101
  end

  def draw(painter : Painter) : Nil
    width = painter.bounds.width - 5
    painter.fill(Rect.new(0, 0, width * @percent // 100, 1), char: '█')
    painter.text(width + 1, 0, "#{@percent}%")
  end
end

# One view on each row.
class Rows < Group
  def initialize(views : Array(View))
    views.each { |view| add(view) }
  end

  def layout : Nil
    children.each_with_index { |child, row| child.bounds = Rect.new(1, row, bounds.width - 2, 1) }
  end
end

# Runs a block when clicked, or on Enter or space.
class Button < View
  @on_press : Proc(Nil)? = nil

  def initialize(@label : String)
  end

  def on_press(&block : ->) : Nil
    @on_press = block
  end

  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
    painter.text(0, 0, "[ #{@label} ]", highlight(self))
  end

  def handle(event : Event) : Bool
    chosen = case event
             when Key   then event.name?(:enter) || event.char?(' ')
             when Mouse then event.action.press?
             else            false
             end
    @on_press.try(&.call) if chosen
    chosen
  end
end

class Screen < Group
  getter desktop = Desktop.new
  getter button = Button.new("about")

  def initialize
    @backdrop = Backdrop.new
    add(desktop)
    add(button)
    desktop.add(@backdrop)
  end

  def layout : Nil
    desktop.bounds = Rect.new(0, 0, bounds.width, bounds.height - 1)
    @backdrop.bounds = desktop.bounds
    button.bounds = Rect.new(1, bounds.height - 1, 9, 1)
  end

  def draw(painter : Painter) : Nil
    super
    through = desktop.click_through? ? "on" : "off"
    painter.text(13, bounds.height - 1, "F6 window   Tab view   m arrange   c click-through: #{through}   q quit")
  end
end

def boxes(*labels : String) : Rows
  Rows.new(labels.map { |label| CheckBox.new(label).as(View) }.to_a)
end

def add_button(rows : Rows, label : String, &block : ->) : Nil
  button = Button.new(label)
  button.on_press(&block)
  rows.add(button)
end

def about(desktop : Desktop) : Nil
  rows = Rows.new([Text.new(["Escape does nothing here."])] of View)
  dialog = Dialog(Bool).new("About", desktop.centered(32, 5), rows) { }
  dialog.escape_cancels = false
  add_button(rows, "OK") { dialog.close(true) }
  rows.layout
  desktop.add(dialog)
end

def confirm(desktop : Desktop, question : String, &answered : Bool? ->) : Nil
  rows = Rows.new([Text.new([question])] of View)
  dialog = Dialog(Bool).new("Confirm", desktop.centered(28, 6), rows, &answered)
  add_button(rows, "Yes") { dialog.close(true) }
  add_button(rows, "No") { dialog.close(false) }
  add_button(rows, "about") { about(desktop) }
  rows.layout
  desktop.add(dialog)
end

screen = Screen.new
screen.button.on_press { about(screen.desktop) }
progress = ProgressBar.new
text = Text.new(["漢字 and plain text.", "Nothing here takes the", "focus, so the window does."])
screen.desktop.add(Window.new("Download 受信中", Rect.new(30, 10, 38, 3), progress))
screen.desktop.add(Window.new("Fruit 果物", Rect.new(3, 2, 26, 6), boxes("apple りんご", "pear 梨", "plum")))
screen.desktop.add(Window.new("Tea お茶", Rect.new(18, 5, 26, 6), boxes("green 緑茶", "black 紅茶")))
screen.desktop.add(Window.new("Notes", Rect.new(34, 3, 32, 6), text))

App.run(screen) do |app|
  spawn do
    loop do
      sleep 100.milliseconds
      app.post { progress.advance }
    end
  end

  app.on_event do |event|
    next unless event.is_a?(Key)
    confirm(screen.desktop, "Quit? 終了しますか") { |answer| app.quit if answer } if event.char?('q')
    screen.desktop.arrange_window if event.char?('m')
    screen.desktop.click_through = !screen.desktop.click_through? if event.char?('c')
  end
end
puts "Session closed cleanly."
