require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Popup = Termify::Vision::Popup
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface

private DOWN   = Key.new(Key::Name::Down)
private UP     = Key.new(Key::Name::Up)
private ENTER  = Key.new(Key::Name::Enter)
private ESCAPE = Key.new(Key::Name::Escape)
private SPACE  = Key.new(' ')

Spectator.describe Termify::Vision::PullDown do
  let(size) { Termify::Vision::PullDown.new([1, 2, 3]) { |number| "size #{number}" } }
  let(root) { Group.new }
  let(router) { EventRouter.new(root) }
  let(chosen) { [] of Int32 }

  before_each do
    root.bounds = Rect.new(0, 0, 14, 7)
    root.add(size, Rect.new(1, 0, size.width, 1))
    size.on_change { |number| chosen << number }
  end

  def press(*keys : Key) : Nil
    keys.each { |key| router.route(key) }
  end

  def click(x : Int32, y : Int32) : Nil
    router.route(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y))
    router.route(Mouse.new(Mouse::Action::Release, Mouse::Button::Left, x, y))
  end

  def show : String
    surface = Surface.new(14, 7)
    painter = Painter.new(surface)
    root.draw(painter)
    Popup.open_in(root).try(&.draw(painter))
    surface.to_s.lines.map(&.rstrip).join('\n').rstrip
  end

  it "shows its choice, and has the focus without being open" do
    expect({size.focused?, size.open?, show}).to eq({true, false, " size 1 ▾"})
  end

  it "opens over what is beneath, with the choice selected" do
    size.select_row(1)
    press(SPACE)
    expect(show).to eq(" size 2 ▾\n┌────────┐\n│size 1  │\n│size 2  │\n│size 3  │\n└────────┘")
    expect(size.selected).to eq(2)
  end

  describe "the keyboard" do
    it "opens with space, or an arrow either way" do
      opened = {SPACE, DOWN, UP}.map do |key|
        press(key)
        open = size.open?
        press(ESCAPE)
        {open, size.open?}
      end
      expect(opened.to_a.uniq!).to eq([{true, false}])
    end

    it "leaves Enter alone while closed, for a default button" do
      expect({router.route(ENTER), size.open?}).to eq({false, false})
    end

    it "picks with Enter or space, once per choice" do
      press(DOWN, DOWN, ENTER)
      first = {size.selected, size.open?, chosen.dup}
      press(SPACE, DOWN, SPACE)
      press(SPACE, SPACE)
      expect({first, size.selected, size.open?, chosen}).to eq({ {2, false, [2]}, 3, false, [2, 3] })
    end

    it "keeps the choice as it was after Escape, and starts from it again" do
      press(SPACE, DOWN, DOWN, ESCAPE)
      kept = {size.selected, chosen.dup}
      press(SPACE, DOWN, ENTER)
      expect({kept, size.selected}).to eq({ {1, [] of Int32}, 2 })
    end
  end

  describe "the mouse" do
    it "opens it with a click, and closes it with another" do
      click(3, 0)
      open = size.open?
      click(3, 0)
      expect({open, size.open?, chosen}).to eq({true, false, [] of Int32})
    end

    it "picks a row and closes" do
      click(3, 0)
      click(3, 3)
      expect({size.selected, size.open?, chosen}).to eq({2, false, [2]})
    end

    it "does not pick when released outside the rows" do
      click(3, 0)
      router.route(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, 3, 3))
      router.route(Mouse.new(Mouse::Action::Release, Mouse::Button::Left, 12, 6))
      expect({size.selected, size.open?}).to eq({1, true})
    end

    it "keeps the choice when the press is elsewhere" do
      press(SPACE, DOWN)
      click(12, 6)
      expect({size.selected, size.open?, chosen}).to eq({1, false, [] of Int32})
    end
  end

  it "shows a few rows of a long list, and a bar" do
    size.rows = 2
    press(SPACE)
    expect(show).to eq(" size 1 ▾\n┌────────┐\n│size 1 █│\n│size 2 ││\n└────────┘")
  end

  it "has nothing to open without items" do
    empty = Termify::Vision::PullDown.new([] of String)
    root.remove(size)
    root.add(empty, Rect.new(1, 0, 5, 1))
    press(SPACE)
    expect({empty.open?, empty.selected, show}).to eq({false, nil, "     ▾"})
  end

  it "marks the focus, and keeps to its place" do
    surface = Surface.new(14, 1)
    root.draw(Painter.new(surface))
    expect((0..9).map { |column| surface[column, 0].style.attrs.reverse? }).to eq([false] + [true] * 8 + [false])
  end
end
