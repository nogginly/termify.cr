require "../../src/termify/vision"

include Termify::Vision

# A full-screen application made of views, with no windows. Three counters share
# the width; the double border marks the focused one.
#
#   Tab, Shift-Tab   move the focus
#   click            focus a counter, through the label over the middle one too
#   up, down         change the focused counter
#   wheel            change the counter under the pointer, focus unmoved
#   q                quit; any other key reaches the application, shown below
#
#   ops run samples/vision/views.cr
class Counter < View
  def initialize(@name : String)
    @value = 0
  end

  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
    painter.border(kind: focused? ? Painter::Border::Double : Painter::Border::Single)
    painter.text(2, 0, " #{@name} ")
    painter.text(2, painter.bounds.height // 2, "漢字 #{@value}")
  end

  def handle(event : Event) : Bool
    step = step_for(event)
    @value += step
    !step.zero?
  end

  private def step_for(event : Event) : Int32
    case event
    when Key
      return 1 if event.name?(:up)
      return -1 if event.name?(:down)
    when Mouse
      return 1 if event.button.wheel_up?
      return -1 if event.button.wheel_down?
    end
    0
  end
end

# Handles nothing and cannot have the focus, so clicks go through it.
class Label < View
  def initialize(@text : String)
  end

  def draw(painter : Painter) : Nil
    painter.text(0, 0, @text, Style.new(attrs: Style::Attr::Reverse))
  end
end

class Screen < Group
  property last = "none yet"

  @counters : Array(Counter)

  def initialize
    @counters = %w[One Two Three].map { |name| Counter.new(name) }
    @label = Label.new(" click through me ")
    @counters.each { |counter| add(counter) }
    add(@label)
  end

  def layout : Nil
    width = bounds.width // @counters.size
    @counters.each_with_index { |counter, index| counter.bounds = Rect.new(index * width, 0, width, bounds.height - 1) }
    @label.bounds = Rect.new(width + 2, 2, 18, 1)
  end

  def draw(painter : Painter) : Nil
    super
    painter.text(1, bounds.height - 1, "Tab, click, arrows, wheel, q quits.   Unhandled: #{last}")
  end
end

screen = Screen.new
App.run(screen) do |app|
  app.on_event do |event|
    next unless event.is_a?(Key)
    app.quit if event.char?('q')
    screen.last = event.code.to_s
  end
end
puts "Session closed cleanly."
