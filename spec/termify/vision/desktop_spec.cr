require "../../spec_helper"
require "../../../src/termify/vision"

private alias Desktop = Termify::Vision::Desktop
private alias Color = Colorize::ColorANSI
private alias Event = Termify::Vision::Event
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Look = Termify::Vision::Look
private alias Modifiers = Termify::Vision::Modifiers
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Style = Termify::Vision::Style
private alias Surface = Termify::Vision::Surface
private alias Theme = Termify::Vision::Theme
private alias View = Termify::Vision::View
private alias Window = Termify::Vision::Window

# Fills itself with one character and records the events it is offered.
private class Tile < View
  getter seen = [] of Event
  getter shortcuts = [] of Key
  getter? focusable : Bool

  def initialize(@char : Char, @focusable = false)
  end

  def draw(painter : Painter) : Nil
    painter.fill(char: @char)
  end

  def handle(event : Event) : Bool
    @seen << event
    false
  end

  def shortcut(key : Key) : Bool
    @shortcuts << key
    false
  end
end

private F6       = Key.new(Key::Name::F6)
private SHIFT_F6 = Key.new(Key::Name::F6, Modifiers::Shift)
private TAB      = Key.new(Key::Name::Tab)

private ARRANGE     = Key.new(Key::Name::F5, Modifiers::Ctrl)
private LEFT        = Key.new(Key::Name::Left)
private UP          = Key.new(Key::Name::Up)
private SHIFT_RIGHT = Key.new(Key::Name::Right, Modifiers::Shift)
private SHIFT_DOWN  = Key.new(Key::Name::Down, Modifiers::Shift)
private ENTER       = Key.new(Key::Name::Enter)
private ESCAPE      = Key.new(Key::Name::Escape)

private def press(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y)
end

private def drag(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Drag, Mouse::Button::Left, x, y)
end

private def release(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Release, Mouse::Button::Left, x, y)
end

private def dump(view : View, width : Int32, height : Int32) : String
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface).within(view.bounds))
  surface.to_s
end

Spectator.describe Termify::Vision::Desktop do
  let(desktop) { Desktop.new.tap(&.bounds=(Rect.new(0, 0, 12, 4))) }
  let(router) { EventRouter.new(desktop) }
  let(first_content) { Tile.new('a', focusable: true) }
  let(second_content) { Tile.new('b', focusable: true) }
  let(first) { Window.new("A", Rect.new(0, 0, 8, 3), first_content) }
  let(second) { Window.new("B", Rect.new(4, 1, 8, 3), second_content) }

  before_each do
    desktop.add(first)
    desktop.add(second)
  end

  it "opens each window on top, in focus" do
    expect(dump(desktop, 12, 4)).to eq([
      "┌─ A ──┐    ",
      "│aaa╔═ B ══╗",
      "└───║bbbbbb║",
      "    ╚══════╝",
    ].join('\n'))
  end

  it "raises and focuses a window that is clicked" do
    router.route(press(1, 1))
    expect(dump(desktop, 12, 4)).to eq([
      "╔═ A ══╗    ",
      "║aaaaaa║ ──┐",
      "╚══════╝bbb│",
      "    └──────┘",
    ].join('\n'))
  end

  it "raises the window of a view that is given the focus" do
    first_content.focus
    expect({desktop.windows.last.title, first_content.focused?}).to eq({"A", true})
  end

  it "focuses the window beneath when the one in focus is removed" do
    desktop.remove(second)
    expect({first.active?, first_content.focused?}).to eq({true, true})
  end

  describe "a click on a window out of focus" do
    it "also goes to the view under it" do
      router.route(press(1, 1))
      expect(first_content.seen).to eq([press(0, 0)])
    end

    it "does not, when click-through is off, though the next one does" do
      desktop.click_through = false
      handled = router.route(press(1, 1))
      stopped = first_content.seen.empty?
      router.route(press(2, 1))
      expect({handled, stopped, first.active?, first_content.seen}).to eq({true, true, true, [press(1, 0)]})
    end
  end

  it "never lets a click through a window to one behind" do
    second.content.bounds = Rect.new(0, 0, 0, 0)
    expect({router.route(press(5, 2)), first_content.seen.empty?, first.active?}).to eq({true, true, false})
  end

  describe "dragging a title" do
    it "moves the window, from behind and with click-through off" do
      desktop.click_through = false
      router.route(press(2, 0))
      router.route(drag(3, 1))
      router.route(drag(4, 1))
      expect({first.active?, first.bounds}).to eq({true, Rect.new(2, 1, 8, 3)})
    end

    it "cuts the window off at the desktop's edge" do
      router.route(press(6, 0))
      router.route(drag(3, 1))
      expect(dump(desktop, 12, 4)).to eq([
        "            ",
        "A ══╗─ B ──┐",
        "aaaa║bbbbbb│",
        "════╝──────┘",
      ].join('\n'))
    end

    it "keeps four columns of the title showing, and follows the pointer back" do
      router.route(press(2, 0))
      positions = [drag(-50, -50), drag(50, 50), drag(3, 1)].map do |event|
        router.route(event)
        {first.bounds.x, first.bounds.y}
      end
      expect(positions).to eq([{-4, 0}, {8, 3}, {1, 1}])
    end

    it "does not start anywhere else on the frame" do
      router.route(press(5, 3))
      router.route(drag(0, 0))
      expect(second.bounds).to eq(Rect.new(4, 1, 8, 3))
    end
  end

  describe "dragging the bottom right corner" do
    it "resizes the window, down to its minimum" do
      second.minimum_width = 5
      router.route(press(11, 3))
      sizes = [drag(9, 3), drag(13, 5), drag(0, 0)].map do |event|
        router.route(event)
        {second.bounds.width, second.bounds.height}
      end
      expect({sizes, second.content.bounds}).to eq({[{6, 3}, {10, 5}, {5, 3}], Rect.new(1, 1, 3, 1)})
    end
  end

  describe "arranging by keyboard" do
    it "marks the window with a heavy frame" do
      router.route(ARRANGE)
      expect(dump(desktop, 12, 4)).to eq([
        "┌─ A ──┐    ",
        "│aaa┏━ B ━━┓",
        "└───┃bbbbbb┃",
        "    ┗━━━━━━┛",
      ].join('\n'))
    end

    it "moves with arrows and resizes with Shift, until Enter" do
      {ARRANGE, LEFT, UP, SHIFT_RIGHT, SHIFT_DOWN, ENTER}.each { |key| router.route(key) }
      router.route(LEFT)
      expect({second.bounds, second_content.seen}).to eq({Rect.new(3, 0, 9, 4), [ARRANGE, LEFT]})
    end

    it "puts the window back on Escape" do
      {ARRANGE, LEFT, SHIFT_DOWN, ESCAPE}.each { |key| router.route(key) }
      expect({second.bounds, second.arranging?}).to eq({Rect.new(4, 1, 8, 3), false})
    end

    it "keeps every other key from what the window holds, and from Tab" do
      router.route(ARRANGE)
      handled = {router.route(Key.new('x')), router.route(TAB), router.route(F6)}
      expect({handled, second_content.seen, second_content.focused?, second.arranging?})
        .to eq({ {true, true, true}, [ARRANGE], false, true })
    end

    it "ends, keeping the new position, when another window is clicked" do
      second.start_arranging
      router.route(LEFT)
      router.route(press(1, 1))
      expect({second.arranging?, second.bounds, first.active?}).to eq({false, Rect.new(3, 1, 8, 3), true})
    end

    it "ends even when it was started since the last event" do
      second.start_arranging
      router.route(press(1, 1))
      expect(second.arranging?).to be_false
    end

    it "has a key that can be turned off" do
      desktop.arrange_key = nil
      expect({router.route(ARRANGE), second.arranging?}).to eq({false, false})
    end
  end

  describe "a change of size" do
    it "brings windows within reach, and lets them return" do
      desktop.bounds = Rect.new(0, 0, 6, 1)
      small = second.bounds
      desktop.bounds = Rect.new(0, 0, 12, 4)
      expect({small, second.bounds}).to eq({Rect.new(2, 0, 8, 3), Rect.new(4, 1, 8, 3)})
    end

    it "is not undone for a window dragged in the meantime" do
      desktop.bounds = Rect.new(0, 0, 6, 1)
      router.route(press(3, 0))
      router.route(drag(2, 0))
      desktop.bounds = Rect.new(0, 0, 12, 4)
      expect(second.bounds).to eq(Rect.new(1, 0, 8, 3))
    end

    it "is still undone for a window whose title was only clicked" do
      desktop.bounds = Rect.new(0, 0, 6, 1)
      router.route(press(3, 0))
      router.route(release(3, 0))
      desktop.bounds = Rect.new(0, 0, 12, 4)
      expect(second.bounds).to eq(Rect.new(4, 1, 8, 3))
    end
  end

  describe "window keys" do
    let(third) { Window.new("C", Rect.new(0, 0, 4, 3), Tile.new('c')) }

    it "visit every window in turn, and back" do
      desktop.add(third)
      titles = [F6, F6, F6, SHIFT_F6, SHIFT_F6].map do |key|
        router.route(key)
        desktop.windows.last.title
      end
      expect(titles).to eq(["A", "B", "C", "B", "A"])
    end

    it "can be changed, or turned off" do
      desktop.next_window_key = Key.new('n', Modifiers::Alt)
      desktop.previous_window_key = nil
      ignored = {router.route(F6), router.route(SHIFT_F6), desktop.windows.last.title}
      router.route(Key.new('n', Modifiers::Alt))
      expect({ignored, desktop.windows.last.title}).to eq({ {false, false, "B"}, "A" })
    end

    it "return to the last window in focus from outside the desktop" do
      root = Group.new
      button = Tile.new('x', focusable: true)
      root.add(desktop)
      root.add(button)
      button.focus
      outside = second.active?
      EventRouter.new(root).route(F6)
      expect({outside, second_content.focused?, desktop.windows.last.title}).to eq({false, true, "B"})
    end
  end

  describe "views that are not windows" do
    it "stay beneath the windows, and can have the focus" do
      icon = Tile.new('.', focusable: true)
      desktop.add(icon, Rect.new(0, 0, 12, 4))
      router.route(press(0, 3))
      expect({icon.focused?, second.active?}).to eq({true, false})
      expect(dump(desktop, 12, 4)).to eq([
        "┌─ A ──┐....",
        "│aaa┌─ B ──┐",
        "└───│bbbbbb│",
        "....└──────┘",
      ].join('\n'))
    end
  end

  describe "Tab" do
    it "stays within the window in focus" do
      left, right = Tile.new('l', focusable: true), Tile.new('r', focusable: true)
      form = Group.new
      form.add(left)
      form.add(right)
      desktop.add(Window.new("Form", Rect.new(0, 0, 8, 3), form))
      visited = Array.new(3) do
        router.route(TAB)
        {left.focused?, right.focused?}
      end
      expect(visited).to eq([{false, true}, {true, false}, {false, true}])
    end

    it "does not enter windows from outside them" do
      icon = Tile.new('.', focusable: true)
      other = Tile.new(',', focusable: true)
      desktop.add(icon)
      desktop.add(other)
      icon.focus
      visited = Array.new(2) do
        router.route(TAB)
        {icon.focused?, other.focused?}
      end
      expect(visited).to eq([{false, true}, {true, false}])
    end
  end

  it "offers shortcuts to the window in focus, and to no other" do
    router.route(Key.new('s', Modifiers::Ctrl))
    expect({first_content.shortcuts.empty?, second_content.shortcuts}).to eq({true, [Key.new('s', Modifiers::Ctrl)]})
  end
end

Spectator.describe Termify::Vision::Window do
  it "cuts its title at the frame" do
    window = Window.new("A long title", Rect.new(0, 0, 8, 3), Tile.new('.'))
    expect(dump(window, 8, 3)).to eq("╔═ A lo╗\n║......║\n╚══════╝")
  end

  it "has the focus itself when nothing in it can" do
    window = Window.new("Text", Rect.new(0, 0, 8, 3), Tile.new('.'))
    Desktop.new.add(window)
    expect(window.focused?).to be_true
  end

  describe "with a theme" do
    let(theme) do
      Theme.new.tap do |theme|
        theme.set("window", Look.new(fg: Color::Black, bg: Color::Cyan, bold: true))
        theme.set("window-frame", Look.new(border: Painter::Border::Rounded),
          active: Look.new(fg: Color::White), arranging: Look.new(fg: Color::Red))
        theme.set("window-title", active: Look.new(bold: true))
      end
    end
    let(window) { Window.new("T", Rect.new(0, 0, 7, 3), Tile.new('x', focusable: true)) }
    let(surface) { Surface.new(7, 3) }

    # The styles of the frame, the title and the content.
    def styles : {Style, Style, Style}
      window.draw(Painter.new(surface, theme: theme))
      {surface[0, 0].style, surface[3, 0].style, surface[1, 1].style}
    end

    it "gives its colours, and no attributes, to what it holds" do
      on_cyan = Style.new(fg: Color::Black, bg: Color::Cyan)
      expect(styles).to eq({on_cyan.copy_with(fg: Color::White), on_cyan.copy_with(attrs: Style::Attr::Bold), on_cyan})
      expect(surface.to_s).to eq("╔═ T ═╗\n║xxxxx║\n╚═════╝")
    end

    it "shows that it is being arranged before that it is in focus" do
      window.start_arranging
      expect(styles[0]).to eq(Style.new(fg: Color::Red, bg: Color::Cyan))
      expect(surface.to_s).to eq("┏━ T ━┓\n┃xxxxx┃\n┗━━━━━┛")
    end

    it "uses the plain look of the frame out of focus" do
      desktop = Desktop.new
      desktop.bounds = Rect.new(0, 0, 7, 3)
      desktop.add(window)
      desktop.add(Window.new("U", Rect.new(6, 2, 1, 1), Tile.new('u')))
      expect(styles[0]).to eq(Style.new(fg: Color::Black, bg: Color::Cyan))
      expect(surface.to_s).to eq("╭─ T ─╮\n│xxxxx│\n╰─────╯")
    end
  end
end
