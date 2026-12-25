require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface

private UP        = Key.new(Key::Name::Up)
private DOWN      = Key.new(Key::Name::Down)
private PAGE_UP   = Key.new(Key::Name::PageUp)
private PAGE_DOWN = Key.new(Key::Name::PageDown)
private HOME      = Key.new(Key::Name::Home)
private FINISH    = Key.new(Key::Name::End)
private ENTER     = Key.new(Key::Name::Enter)

private def mouse(action : Mouse::Action, y : Int32, button = Mouse::Button::Left) : Mouse
  Mouse.new(action, button, 1, y)
end

Spectator.describe Termify::Vision::List do
  let(list) { Termify::Vision::List.new((1..10).to_a) { |number| "n#{number}" } }
  let(selected) { [] of Int32 }
  let(surface) { Surface.new(5, 4) }

  before_each do
    list.bounds = Rect.new(0, 0, 5, 4)
    list.on_select { |number| selected << number }
  end

  def press(*keys : Key) : Nil
    keys.each { |key| list.handle(key) }
  end

  def show : String
    list.draw(Painter.new(surface))
    surface.to_s
  end

  # The attributes of the first column of each row.
  def looks : Array(Attr)
    show
    (0...4).map { |row| surface[0, row].style.attrs }
  end

  describe "drawing" do
    it "shows the rows that fit, and a bar for the rest" do
      expect(show).to eq("n1  █\nn2  │\nn3  │\nn4  │")
    end

    it "has no bar when every row fits" do
      list.items = [1, 2]
      expect(show).to eq("n1   \nn2   \n     \n     ")
    end

    it "shows to_s without a block" do
      list = Termify::Vision::List.new(['a', 'b'])
      list.bounds = Rect.new(0, 0, 5, 4)
      list.draw(Painter.new(surface))
      expect(surface.to_s).to eq("a    \nb    \n     \n     ")
    end

    it "marks the selected row, for its whole width, whether or not it has the focus" do
      press(DOWN)
      in_focus = looks
      whole = (0...5).map { |column| surface[column, 1].style.attrs.reverse? }
      other = Termify::Vision::Button.new("x")
      group = Termify::Vision::Group.new
      group.add(other)
      group.add(list)
      expect({in_focus, whole, looks}).to eq({
        [Attr::None, Attr::Bold | Attr::Reverse, Attr::None, Attr::None],
        [true, true, true, true, false],
        [Attr::None, Attr::Bold, Attr::None, Attr::None],
      })
    end

    it "puts the thumb at an end only when the list is" do
      thumbs = (0..6).map do |scroll|
        press(HOME)
        list.select_row(3 + scroll)
        show.lines.index!(&.ends_with?('█'))
      end
      expect(thumbs).to eq([0, 1, 1, 1, 2, 2, 3])
    end

    it "draws nothing in no space, or with no items" do
      list.bounds = Rect.new(0, 0, 0, 0)
      list.draw(Painter.new(surface).within(list.bounds))
      list.bounds = Rect.new(0, 0, 5, 4)
      list.items = [] of Int32
      expect(show).to eq("     \n     \n     \n     ")
    end
  end

  describe "the keyboard" do
    it "moves the selection, scrolling as little as it can" do
      press(DOWN, DOWN, DOWN, DOWN)
      expect({list.selected, show}).to eq({5, "n2  │\nn3  █\nn4  │\nn5  │"})
      press(UP)
      expect({list.selected, show}).to eq({4, "n2  │\nn3  █\nn4  │\nn5  │"})
    end

    it "moves by a page, leaving one row in common, and to the ends" do
      press(PAGE_DOWN)
      down = list.selected
      press(FINISH)
      last = list.selected
      press(PAGE_UP)
      up = list.selected
      press(HOME)
      expect({down, last, up, list.selected}).to eq({4, 10, 7, 1})
    end

    it "stops at the ends, keeping the key but reporting nothing" do
      expect({list.handle(UP), list.handle(PAGE_UP), selected}).to eq({true, true, [] of Int32})
      press(FINISH, DOWN)
      expect(selected).to eq([10])
    end

    it "chooses with Enter, once there is a block for it" do
      before = list.handle(ENTER)
      chosen = [] of Int32
      list.on_choose { |number| chosen << number }
      press(DOWN)
      expect({before, list.handle(ENTER), chosen}).to eq({false, true, [2]})
    end

    it "leaves other keys alone" do
      keys = {Key.new('a'), Key.new(' '), Key.new(Key::Name::Tab), Key.new(Key::Name::Left),
              Key.new(Key::Name::Down, Modifiers::Shift)}
      expect(keys.map { |key| list.handle(key) }.to_a.uniq!).to eq([false])
    end
  end

  describe "the mouse" do
    it "selects with a click, and never chooses" do
      chosen = [] of Int32
      list.on_choose { |number| chosen << number }
      2.times do
        list.handle(mouse(Mouse::Action::Press, 2))
        list.handle(mouse(Mouse::Action::Release, 2))
      end
      expect({selected, chosen}).to eq({[3], [] of Int32})
    end

    it "ignores a click beneath the last row" do
      list.items = [1, 2]
      list.handle(mouse(Mouse::Action::Press, 3))
      expect({list.selected, selected}).to eq({1, [] of Int32})
    end

    it "follows a drag, and scrolls beyond the edges" do
      list.handle(mouse(Mouse::Action::Press, 1))
      list.handle(mouse(Mouse::Action::Drag, 3))
      2.times { list.handle(mouse(Mouse::Action::Drag, 9)) }
      down = list.selected
      5.times { list.handle(mouse(Mouse::Action::Drag, -4)) }
      expect({down, list.selected, selected}).to eq({6, 1, [2, 4, 5, 6, 2, 1]})
    end

    it "scrolls with the wheel and keeps the selection, to which the keyboard returns" do
      3.times { list.handle(mouse(Mouse::Action::Scroll, 0, Mouse::Button::WheelDown)) }
      expect({show, list.selected}).to eq({"n7  │\nn8  │\nn9  │\nn10 █", 1})
      press(DOWN)
      expect({show, list.selected}).to eq({"n2  │\nn3  █\nn4  │\nn5  │", 2})
      list.handle(mouse(Mouse::Action::Scroll, 0, Mouse::Button::WheelUp))
      expect(show).to eq("n1  █\nn2  │\nn3  │\nn4  │")
    end
  end

  describe "#items=" do
    it "keeps what was selected, wherever it is now" do
      press(DOWN, DOWN)
      list.items = [9, 8, 7, 3]
      expect({list.selected, list.selected_index, selected}).to eq({3, 3, [2, 3]})
    end

    it "keeps the row when that is gone, or takes the last" do
      press(DOWN, DOWN)
      list.items = [9, 8, 7, 6]
      same_row = list.selected
      list.items = [5]
      expect({same_row, list.selected}).to eq({7, 5})
    end

    it "copes with none, and with some again" do
      list.items = [] of Int32
      press(DOWN, ENTER)
      list.handle(mouse(Mouse::Action::Press, 0))
      list.handle(mouse(Mouse::Action::Drag, 2))
      none = {list.selected, list.selected_index}
      list.items = [4, 5]
      expect({none, list.selected, selected}).to eq({ {nil, nil}, 4, [] of Int32 })
    end
  end

  it "keeps the selected row in view when it is made smaller" do
    press(DOWN, DOWN, DOWN)
    list.bounds = Rect.new(0, 0, 5, 2)
    surface.resize(5, 2)
    expect(show).to eq("n3  █\nn4  │")
  end

  it "leaves Enter to a dialog's default button" do
    answers = [] of Int32?
    root = Termify::Vision::Group.new
    root.bounds = Rect.new(0, 0, 20, 8)
    dialog = Termify::Vision::Dialog(Int32).new("Pick", root.bounds, list) { |answer| answers << answer }
    dialog.button("Open", default: true) { list.selected }
    root.add(dialog)
    router = Termify::Vision::EventRouter.new(root)
    router.route(DOWN)
    router.route(ENTER)
    expect(answers).to eq([2])
  end
end
