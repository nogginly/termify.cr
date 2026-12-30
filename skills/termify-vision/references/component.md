# Building a component with Vision

Read `SKILL.md` first. The Crystal here, from top to bottom, is one program.

Choose what to extend:

| Extend | For |
|---|---|
| `View` | Something that draws itself |
| `Pressable` | Something to click, or press with the space bar |
| `Group` | Something made of other views |
| `Window`, `Dialog(T)` | Rarely needed. Pass them your own content instead |

## 1. Drawing

Define `draw`. Take looks from the theme, in a section that the class registers.

```crystal
require "termify/vision"

include Termify::Vision

# A horizontal bar, filled from the left.
class Gauge < View
  Theme.register("gauge", full: Look.new(bold: true))

  # From 0.0 to 1.0.
  property value = 0.0

  def draw(painter : Painter) : Nil
    filled = (bounds.width * value.clamp(0.0, 1.0)).round.to_i
    style = painter.style("gauge", full: value >= 1.0)
    painter.fill(style: style, char: '░')
    painter.fill(Rect.new(0, 0, filled, bounds.height), style, '█')
  end
end
```

The painter:

| Call | Does |
|---|---|
| `painter.text(x, y, string, style)` | Writes one line, and returns the column after it |
| `painter.fill(rect, style, char)` | Fills an area. All three can be left out |
| `painter.border(rect, style, kind)` | Draws a frame. `kind` is `Painter::Border::Single`, `Double`, `Rounded` or `Heavy` |
| `painter.style("section", state: true)` | The theme's style for a section |
| `painter.on("section")` | Paints a background, and returns a painter to draw on it with |
| `painter.within(rect)` | A painter for part of the area, with (0, 0) at its corner |

- **Everything outside the view is cut off**, so there is no need to check the edges.
- **Leave the style out for plain text.** It then has the colours of the window it is in.
  `Style::DEFAULT` would show the terminal's own background through a coloured window.
- **Measure text with `Glyph.width_of(string)`, never with `string.size`.** Chinese, Japanese
  and Korean characters and most emoji take two columns.
- **Do not draw line breaks.** `text` ignores them. Draw each line on its own row.
- **With thousands of rows, draw only those in `painter.visible`**, a `Rect`: from its `y`, for
  its `height`.
- **Change nothing in `draw`.** It runs after every event.

Section names are shared by the whole program, and registering one twice raises an error.
Start yours with the app's name if others might pick the same one. The looks given to
`register` are defaults: use attributes in them, not colours, so that they suit any theme.

A section can also name the symbols that the view draws, for a theme to replace by others of the same width:
`Theme.register("meter", symbols: {full: "#", empty: "-"})`, and then in `draw`,
`painter.theme.symbol("meter", "full")`.

## 2. Handling keys and the mouse

A view that takes keys must be `focusable?`. It then gets the focus from Tab or a click.
`handle` returns true for an event it used, and false for every other.

```crystal
# A number that the arrows and the wheel change.
class Stepper < View
  Theme.register("stepper", focused: Look.new(reverse: true))

  getter value : Int32
  @on_change : Proc(Int32, Nil)? = nil

  def initialize(@value : Int32, @range : Range(Int32, Int32))
  end

  def on_change(&block : Int32 ->) : Nil
    @on_change = block
  end

  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
    painter.text(0, 0, "< #{value} >", painter.style("stepper", focused: focused?))
  end

  def handle(event : Event) : Bool
    case event
    when Key   then key(event)
    when Mouse then mouse(event)
    else            false
    end
  end

  private def key(key : Key) : Bool
    if key.name?(:left) || key.name?(:down)
      change(-1)
    elsif key.name?(:right) || key.name?(:up)
      change(1)
    else
      false # Tab, Enter and the app's own keys must go on
    end
  end

  private def mouse(event : Mouse) : Bool
    case event.button
    when .wheel_up?   then change(1)
    when .wheel_down? then change(-1)
    else                   false
    end
  end

  private def change(step : Int32) : Bool
    before = value
    @value = (value + step).clamp(@range)
    @on_change.try(&.call(value)) if value != before
    true
  end
end
```

- Returning true for everything breaks Tab, Escape and the app's shortcuts.
- Mouse actions are `press`, `release`, `drag`, `move` and `scroll`. `event.x` and `event.y` are
  local. A view that returns true for a press also gets the drags and the release, wherever
  the pointer goes.
- `focus_changed(focused : Bool)` is called when the focus comes or goes. To *draw* the
  difference, ask `focused?` in `draw`.
- To follow the pointer, return true for `move` in `handle`, and define `pointer_left : Nil` for when it goes
  elsewhere. The app must run with `mouse: MouseTracking::Motion`.
- To change something after a time, call `after(2.seconds) { @saved = false }`. Do not `sleep`: it stops
  the app.
- For a key that should work wherever the focus is, define `shortcut(key : Key) : Bool`.
- For text that the terminal opens as a link, draw it in `style.copy_with(link: "https://...")`.
- To put text on the user's clipboard, call `copy(text)`. In an app itself, use `app.copy`.
- To show the terminal's cursor, define `cursor : {Int32, Int32}?`, in local coordinates.

## 3. Something to press

`Pressable` deals with clicks, sliding off, the space bar and the focus. Define `press` and
`draw`.

```crystal
# Shows its choices one after another.
class Cycle < Pressable
  Theme.register("cycle", focused: Look.new(reverse: true), pressed: Look.new(reverse: false))

  @index = 0

  def initialize(@choices : Array(String))
  end

  def choice : String
    @choices[@index]
  end

  def press : Nil
    @index = (@index + 1) % @choices.size
  end

  def draw(painter : Painter) : Nil
    painter.text(0, 0, "(#{choice})", painter.style("cycle", focused: focused?, pressed: pressed?))
  end
end
```

## 4. Something made of other views

`Row` and `Column` place their children for you: see `SKILL.md`. For what they cannot do, extend
`Group`, `add` the children in `initialize` in the order Tab should visit them, and place
them in `layout`. Children are drawn in the same order, so the last is on top.

```crystal
# A gauge with a stepper beneath that sets it, on a background of its own.
class VolumePanel < Group
  Theme.register("volume-panel")

  getter stepper = Stepper.new(5, 0..10)

  def initialize
    @gauge = Gauge.new
    @unit = Cycle.new(["dB", "%"])
    add(@gauge)
    add(stepper)
    add(@unit)
    @gauge.value = 0.5
    stepper.on_change { |value| @gauge.value = value / 10 }
  end

  def layout : Nil
    @gauge.bounds = Rect.new(1, 1, bounds.width - 2, 1)
    stepper.bounds = Rect.new(1, 3, 8, 1)
    @unit.bounds = Rect.new(10, 3, 6, 1)
  end

  # Only needed to draw something behind the children. Without `super` they do not show.
  def draw(painter : Painter) : Nil
    super(painter.on("volume-panel"))
  end
end
```

A part that should look like the component it is, until a theme sets it apart, has a section that
starts from the other: `Theme.register("volume-panel-field", like: "text-field")`. Then
`field.section = "volume-panel-field"`. A `TextField` and a `List` have `section`, and a `Popup`
takes it as an argument.

- A view can be in one group at a time. `remove(view)` takes it out.
- `layout` is called again by itself when a child is added or removed, or wants another height.
- Divide space by arithmetic on `bounds.width` and `bounds.height`. A negative size becomes
  zero, so a small terminal does no harm.

### Children that decide their own height

Text that wraps is higher when it is narrower. In `layout`, ask a child with `height_for(width)`,
which is nil when it has no wish. In a `Row` or `Column`, `size: :fit` does that.

A view of your own that wraps text defines `height_for`. It is asked before every frame, so
remember the answer in a `Memo`, whose key is everything the answer depends on:

```crystal
class Note < View
  property text : String
  @rows = Memo({String, Int32}, Array(String)).new

  def initialize(@text : String)
  end

  def height_for(width : Int32) : Int32?
    rows(width).size
  end

  def draw(painter : Painter) : Nil
    rows(bounds.width).each_with_index { |row, index| painter.text(0, index, row) }
  end

  private def rows(width : Int32) : Array(String)
    @rows.get({text, width}) { Wrap.rows(text, width) }
  end
end
```

There is nothing to call when `text` changes. The app compares heights before each frame.

For `:fit` in a `Row`, define `width : Int32?` too, the columns the view needs to show everything on
as few rows as it can.

### Something shown over the rest

Return a `Popup` from `popup` to show a view over everything else, for as long as your view has
the focus. It opens beneath a cell of your view, or above where there is more room.

```crystal
# A field that offers names, after Tab.
class NameField < Group
  getter field = TextField.new

  def initialize(names : Array(String))
    @names = List(String).new(names)
    @names.click_chooses = true
    @names.on_choose do |name|
      field.text = name
      @open = false
    end
    @open = false
    add(field)
  end

  def layout : Nil
    field.bounds = Rect.new(0, 0, bounds.width, 1)
  end

  # Nil means closed. The block runs when the user closes it, or the focus leaves.
  def popup : Popup?
    Popup.new(@names, width: 20, height: 5) { @open = false } if @open
  end

  def handle(event : Event) : Bool
    return false unless event.is_a?(Key) && event.name?(:tab) && !@open
    @open = true
  end
end
```

The popup gets keys first, so the list takes the arrows and Enter, and letters go on to the
field. The field keeps the focus throughout.

## 5. Generic components

A component that holds the app's own objects can be generic, as `List(T)` is. Keep the objects,
and take a block that says what to show for each.

Crystal then rejects `view.same?(other)` where `other` may be nil. Write
`other.try(&.same?(view))`.

## 6. Trying it

Write a spec, which needs no terminal: see `testing.md`. For the user to try it by hand, a few
lines are enough:

```crystal
App.run(VolumePanel.new) do |app|
  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
```
