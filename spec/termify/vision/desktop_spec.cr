require "../../spec_helper"
require "../../../src/termify/vision"

private alias Desktop = Termify::Vision::Desktop
private alias Event = Termify::Vision::Event
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface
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

private def press(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y)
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
end
