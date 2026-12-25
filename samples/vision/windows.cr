require "../../src/termify/vision"

include Termify::Vision

# Overlapping windows on a desktop, above a status bar. The double frame marks the
# window in focus, and in the plain theme reversed text the view in focus.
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
#   t                switch the theme: plain, then turbo in colour, then mono, which
#                    uses only reverse and bold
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
# Given a theme file, it starts with that one, and `t` comes back to it. Mistakes in
# the file are listed before the screen opens, so they can be read after quitting,
# and a colour that cannot be read shows as white on magenta.
#
#   ops run samples/vision/windows.cr
#   crystal run samples/vision/windows.cr -- samples/vision/night.json
class Backdrop < View
  Theme.register("backdrop")

  def draw(painter : Painter) : Nil
    painter.fill(style: painter.style("backdrop"), char: '·')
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
  Theme.register("check-box", focused: Look.new(reverse: true))

  def initialize(@label : String)
    @ticked = false
  end

  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
    painter.text(0, 0, "[#{@ticked ? 'x' : ' '}] #{@label}", painter.style("check-box", focused: focused?))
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
  Theme.register("progress-bar")

  @percent = 0

  def advance : Nil
    @percent = (@percent + 1) % 101
  end

  def draw(painter : Painter) : Nil
    width = painter.bounds.width - 5
    painter.fill(Rect.new(0, 0, width * @percent // 100, 1), painter.style("progress-bar"), '█')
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
  Theme.register("button", focused: Look.new(reverse: true))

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
    painter.text(0, 0, "[ #{@label} ]", painter.style("button", focused: focused?))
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

class StatusBar < Group
  Theme.register("status-bar")

  getter button = Button.new("about")
  property text = ""

  def initialize
    add(button)
  end

  def layout : Nil
    button.bounds = Rect.new(1, 0, 9, 1)
  end

  def draw(painter : Painter) : Nil
    painter = painter.on("status-bar")
    painter.text(13, 0, text)
    super(painter)
  end
end

class Screen < Group
  getter desktop = Desktop.new
  getter status = StatusBar.new

  def initialize
    @backdrop = Backdrop.new
    add(desktop)
    add(status)
    desktop.add(@backdrop)
  end

  def layout : Nil
    desktop.bounds = Rect.new(0, 0, bounds.width, bounds.height - 1)
    @backdrop.bounds = desktop.bounds
    status.bounds = Rect.new(0, bounds.height - 1, bounds.width, 1)
  end
end

# In the spirit of Turbo Vision. A focused button turns off the reverse it has by
# default, and changes the colour of its text instead.
def turbo : Theme
  frame = Look.new(fg: Colorize::ColorANSI::White)
  theme = Theme.new
  theme.set("backdrop", Look.new(fg: Colorize::ColorANSI::LightGray, bg: Colorize::ColorANSI::Blue))
  theme.set("window", Look.new(fg: Colorize::ColorANSI::Black, bg: Colorize::ColorANSI::Cyan))
  theme.set("window-frame", active: frame)
  theme.set("window-title", active: Look.new(fg: Colorize::ColorANSI::White, bold: true))
  theme.set("dialog", Look.new(fg: Colorize::ColorANSI::Black, bg: Colorize::ColorANSI::LightGray))
  theme.set("dialog-frame", frame)
  theme.set("button", Look.new(fg: Colorize::ColorANSI::Black, bg: Colorize::ColorANSI::Green),
    focused: Look.new(reverse: false, fg: Colorize::ColorANSI::White, bold: true))
  theme.set("progress-bar", Look.new(fg: Colorize::ColorANSI::Blue))
  theme.set("status-bar", Look.new(fg: Colorize::ColorANSI::Black, bg: Colorize::ColorANSI::LightGray))
  theme
end

# No colours at all: a reversed dialog, in which a focused button shows as normal.
def mono : Theme
  theme = Theme.new
  theme.set("window-title", active: Look.new(bold: true))
  theme.set("window-frame", active: Look.new(bold: true))
  theme.set("dialog", Look.new(reverse: true))
  theme.set("status-bar", Look.new(reverse: true))
  theme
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
screen.status.button.on_press { about(screen.desktop) }
progress = ProgressBar.new
text = Text.new(["漢字 and plain text.", "Nothing here takes the", "focus, so the window does."])
screen.desktop.add(Window.new("Download 受信中", Rect.new(30, 10, 38, 3), progress))
screen.desktop.add(Window.new("Fruit 果物", Rect.new(3, 2, 26, 6), boxes("apple りんご", "pear 梨", "plum")))
screen.desktop.add(Window.new("Tea お茶", Rect.new(18, 5, 26, 6), boxes("green 緑茶", "black 紅茶")))
screen.desktop.add(Window.new("Notes", Rect.new(34, 3, 32, 6), text))

themes = [{"plain", Theme::DEFAULT}, {"turbo", turbo}, {"mono", mono}]
if path = ARGV.first?
  theme = Theme.new
  File.open(path) { |file| theme.load(file) }.each { |problem| STDERR.puts "#{path}, #{problem}" }
  themes.unshift({"file", theme})
end

App.run(screen, theme: themes[0][1]) do |app|
  describe = -> do
    through = screen.desktop.click_through? ? "on" : "off"
    screen.status.text = "F6 window  Tab view  m move  c through: #{through}  t theme: #{themes[0][0]}  q quit"
  end
  describe.call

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
    app.theme = themes.rotate!.first[1] if event.char?('t')
    describe.call
  end
end
puts "Session closed cleanly."
