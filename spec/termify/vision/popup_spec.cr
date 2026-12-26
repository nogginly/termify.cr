require "../../spec_helper"
require "../../../src/termify/vision"

private alias Desktop = Termify::Vision::Desktop
private alias Event = Termify::Vision::Event
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Label = Termify::Vision::Label
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Popup = Termify::Vision::Popup
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias View = Termify::Vision::View
private alias Window = Termify::Vision::Window

private ESCAPE = Key.new(Key::Name::Escape)

private def press(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y)
end

private def release(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Release, Mouse::Button::Left, x, y)
end

# A field with a popup of three words, which hangs from its column *x*.
private class Opener < Group
  getter field = TextField.new
  getter words = Termify::Vision::List(String).new(["one", "two", "three"])
  property? open = true
  property x = 0
  property? framed = true

  def initialize
    add(field)
  end

  def layout : Nil
    field.bounds = Rect.new(0, 0, bounds.width, 1)
  end

  def popup : Popup?
    Popup.new(words, x: x, width: 5, height: 3, frame: framed?) { @open = false } if open?
  end
end

# Fills itself with dots, and counts presses.
private class Backdrop < View
  getter presses = 0

  def draw(painter : Painter) : Nil
    painter.fill(char: '.')
  end

  def handle(event : Event) : Bool
    @presses += 1 if event.is_a?(Mouse) && event.action.press?
    false
  end
end

Spectator.describe Termify::Vision::Popup do
  let(root) { Group.new }
  let(backdrop) { Backdrop.new }
  let(opener) { Opener.new }
  let(router) { EventRouter.new(root) }

  before_each do
    root.bounds = Rect.new(0, 0, 12, 8)
    root.add(backdrop, root.bounds)
    root.add(opener, Rect.new(2, 0, 8, 1))
  end

  def show : String
    root.update_layout
    surface = Surface.new(root.bounds.width, root.bounds.height)
    painter = Painter.new(surface)
    root.draw(painter)
    Popup.open_in(root).try(&.draw(painter))
    surface.to_s
  end

  describe "its place" do
    # The bounds of the popup when it hangs from this cell of the screen.
    def place(x : Int32, y : Int32) : Rect?
      opener.bounds = Rect.new(x, y, 8, 1)
      Popup.open_in(root).try(&.bounds)
    end

    it "is beneath, over whatever is there, with its text in line" do
      expect(show).to eq(<<-TEXT)
        ..        ..
        .┌─────┐....
        .│one  │....
        .│two  │....
        .│three│....
        .└─────┘....
        ............
        ............
        TEXT
    end

    it "is above when there is more room there" do
      expect({place(2, 2), place(2, 7), place(2, 5)})
        .to eq({Rect.new(1, 3, 7, 5), Rect.new(1, 2, 7, 5), Rect.new(1, 0, 7, 5)})
    end

    it "is lower than it would like when neither side has room" do
      root.bounds = Rect.new(0, 0, 12, 6)
      expect({place(2, 2), opener.words.bounds.height}).to eq({Rect.new(1, 3, 7, 3), 1})
    end

    it "is always on the screen" do
      opener.x = 6
      expect({place(0, 0), place(4, 0)}).to eq({Rect.new(5, 1, 7, 5), Rect.new(5, 1, 7, 5)})
      opener.x = 0
      expect(place(0, 0)).to eq(Rect.new(0, 1, 7, 5))
    end

    it "hangs from a cell of a view within others" do
      root.remove(opener)
      root.add(Window.new("W", Rect.new(3, 1, 8, 3), opener))
      expect(Popup.open_in(root).try(&.bounds)).to eq(Rect.new(3, 3, 7, 5))
    end

    it "is nowhere when the cell cannot be seen" do
      opener.x = 9
      expect(Popup.open_in(root)).to be_nil
      opener.x = 0
      expect(place(-1, 0)).to be_nil
    end

    it "takes no room for a frame it does not have" do
      opener.framed = false
      expect(Popup.open_in(root).try(&.bounds)).to eq(Rect.new(2, 1, 5, 3))
      expect(show.lines.first(3)).to eq(["..        ..", "..one  .....", "..two  ....."])
    end
  end

  describe "keys" do
    it "go to its content first, and then on" do
      router.route(Key.new(Key::Name::Down))
      router.route(Key.new('x'))
      expect({opener.words.selected, opener.field.text}).to eq({"two", "x"})
    end

    it "close it with Escape, which goes no further" do
      expect({router.route(ESCAPE), opener.open?, router.route(ESCAPE)}).to eq({true, false, false})
    end
  end

  describe "the mouse" do
    it "acts on what is in it, and leaves the focus alone" do
      router.route(press(3, 3))
      router.route(release(3, 3))
      expect({opener.words.selected, opener.open?, opener.field.focused?, backdrop.presses}).to eq({"two", true, true, 0})
    end

    it "keeps a drag that leaves it" do
      router.route(press(3, 2))
      router.route(Mouse.new(Mouse::Action::Drag, Mouse::Button::Left, 3, 7))
      router.route(release(3, 7))
      expect({opener.words.selected, opener.open?}).to eq({"three", true})
    end

    it "closes it with a press elsewhere, which then does its work" do
      router.route(press(11, 7))
      expect({opener.open?, backdrop.presses}).to eq({false, 1})
    end

    it "leaves a press on the view it hangs from to that" do
      router.route(press(4, 0))
      expect({opener.open?, backdrop.presses}).to eq({true, 0})
    end

    it "stops the press there when clicks do not pass through" do
      desktop = Desktop.new
      root.remove(opener)
      root.add(desktop, root.bounds)
      desktop.add(behind = Backdrop.new, root.bounds)
      desktop.add(Window.new("W", Rect.new(0, 0, 12, 3), opener))
      desktop.click_through = false
      handled = router.route(press(11, 7))
      first = {opener.open?, behind.presses}
      router.route(press(11, 7))
      expect({handled, first, behind.presses}).to eq({true, {false, 0}, 1})
    end
  end

  describe "the focus" do
    it "closes it by leaving, and does not open it by returning" do
      other = TextField.new
      root.add(other, Rect.new(0, 7, 5, 1))
      router.report_focus
      other.focus
      router.report_focus
      gone = {Popup.open_in(root).nil?, opener.open?}
      opener.focus
      router.report_focus
      expect({gone, Popup.open_in(root)}).to eq({ {true, false}, nil })
    end

    it "closes it when a dialog opens" do
      router.report_focus
      root.add(Termify::Vision::Dialog(Bool).new("D", Rect.new(0, 0, 8, 3), Label.new("a")) { })
      router.report_focus
      expect(opener.open?).to be_false
    end

    it "is where the popup comes from, in a dialog too" do
      root.remove(opener)
      dialog = Termify::Vision::Dialog(Bool).new("D", Rect.new(0, 0, 10, 3), opener) { }
      root.add(dialog)
      router.route(Key.new(Key::Name::Down))
      router.route(ESCAPE)
      expect({opener.words.selected, opener.open?, dialog.parent.nil?}).to eq({"two", false, false})
    end
  end
end
