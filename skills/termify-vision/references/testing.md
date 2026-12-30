# Testing views without a terminal

A view draws into a `Surface`, a grid of cells in memory, whose `to_s` is the screen as text.
An `EventRouter` sends events as a running app would. Neither needs a terminal, so this is
also how an assistant can see what its code draws.

The Crystal here, from top to bottom, is one spec that passes.

```crystal
require "spec"
require "termify/vision"

include Termify::Vision

# What *view* shows at this size, as text.
def screen(view : View, width : Int32, height : Int32, theme : Theme = Theme::DEFAULT) : Surface
  view.bounds = Rect.new(0, 0, width, height)
  view.update_layout # an app does this before each frame
  surface = Surface.new(width, height)
  painter = Painter.new(surface, theme: theme)
  view.draw(painter)
  Popup.open_in(view).try(&.draw(painter)) # an open pull-down, for example
  surface
end

def click(router : EventRouter, x : Int32, y : Int32) : Nil
  router.route(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y))
  router.route(Mouse.new(Mouse::Action::Release, Mouse::Button::Left, x, y))
end

def type(router : EventRouter, text : String) : Nil
  text.each_char { |char| router.route(Key.new(char)) }
end
```

Compare the whole text, and not a part of it, so that a stray character is noticed. Every row is
as wide as the surface, so join the rows with `\n` to keep the spaces at the end visible.

```crystal
class Sign < Group
  getter field = TextField.new
  getter button = Button.new("Clear")

  def initialize
    add(field)
    add(button)
    button.on_press { field.text = "" }
  end

  def layout : Nil
    field.bounds = Rect.new(0, 0, bounds.width, 1)
    button.bounds = Rect.new(0, 1, button.width, 1)
  end
end

describe Sign do
  it "shows what is typed" do
    sign = Sign.new
    router = EventRouter.new(sign)
    type(router, "Tea 茶")
    screen(sign, 10, 2).to_s.should eq("Tea 茶    \n[ Clear ] ")
  end

  it "clears the field with the button" do
    sign = Sign.new
    screen(sign, 10, 2) # gives it a size, which a click needs
    router = EventRouter.new(sign)
    type(router, "Tea")
    click(router, 2, 1)
    sign.field.text.should eq("")
  end

  it "moves the focus with Tab, and marks it" do
    sign = Sign.new
    router = EventRouter.new(sign)
    router.route(Key.new(Key::Name::Tab))
    sign.button.focused?.should be_true
    screen(sign, 10, 2)[0, 1].style.attrs.reverse?.should be_true
  end

  it "leaves alone the keys it has no use for" do
    EventRouter.new(Sign.new).route(Key.new(Key::Name::Escape)).should be_false
  end
end
```

- Events go to the router and not to the view, except to test `handle` by itself.
- `surface[x, y]` is a cell. Its `style` has `fg`, `bg` and `attrs`.
- `copy` and `after` need an app. Without one they do nothing. To test them, set on the view at the top
  `view.copier = ->(text : String) { copied << text; Clipboard::Route::Command }` and
  `view.timer = ->(_span : Time::Span, block : Proc(Nil)) { waiting << block; nil }`, and call the blocks yourself.
- To test a dialog, put it in a `Group` or `Desktop` with bounds, and send keys to a router for
  that.
- Drawing twice on one surface needs a clean one in between. The helper makes a new one.
