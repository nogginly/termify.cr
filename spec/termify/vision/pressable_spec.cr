require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Button = Termify::Vision::Button
private alias CheckBox = Termify::Vision::CheckBox
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface

private SPACE = Key.new(' ')
private ENTER = Key.new(Key::Name::Enter)

private def mouse(action : Mouse::Action, x : Int32, y : Int32 = 0, button = Mouse::Button::Left) : Mouse
  Mouse.new(action, button, x, y)
end

Spectator.describe Termify::Vision::Pressable do
  let(root) { Group.new }
  let(button) { Button.new("OK") }
  let(box) { CheckBox.new("Wrap") }
  let(router) { EventRouter.new(root) }
  let(surface) { Surface.new(10, 2) }
  let(presses) { [] of String }

  before_each do
    root.bounds = Rect.new(0, 0, 10, 2)
    root.add(box, Rect.new(0, 0, box.width, 1))
    root.add(button, Rect.new(2, 1, button.width, 1))
    button.on_press { presses << "OK" }
    box.on_change { |ticked| presses << "ticked #{ticked}" }
  end

  def draw : String
    root.draw(Painter.new(surface))
    surface.to_s
  end

  # The attributes the button is drawn with.
  def look : Attr
    draw
    surface[2, 1].style.attrs
  end

  it "knows how wide it is, in columns" do
    expect({button.width, box.width, Button.new("漢字").width}).to eq({6, 8, 8})
    expect(draw).to eq("[ ] Wrap  \n  [ OK ]  ")
  end

  describe "the keyboard" do
    it "presses a button with Enter or space" do
      button.focus
      expect({router.route(ENTER), router.route(SPACE), router.route(Key.new('x'))}).to eq({true, true, false})
      expect(presses).to eq(["OK", "OK"])
    end

    it "changes a check box with space, and leaves Enter to others" do
      box.focus
      expect({router.route(SPACE), router.route(ENTER)}).to eq({true, false})
      expect({presses, box.ticked?, draw}).to eq({["ticked true"], true, "[x] Wrap  \n  [ OK ]  "})
      router.route(SPACE)
      expect(presses).to eq(["ticked true", "ticked false"])
    end
  end

  describe "a click" do
    it "counts on release, and shows until then" do
      box.focus
      before = look
      router.route(mouse(Mouse::Action::Press, 3, 1))
      during = {look, presses.dup}
      router.route(mouse(Mouse::Action::Release, 3, 1))
      expect({before, during, look, presses}).to eq({Attr::None, {Attr::None, [] of String}, Attr::Reverse, ["OK"]})
    end

    it "is abandoned by sliding off, and taken up again by returning" do
      router.route(mouse(Mouse::Action::Press, 2, 1))
      held = button.pressed?
      router.route(mouse(Mouse::Action::Drag, 1, 1))
      off = button.pressed?
      router.route(mouse(Mouse::Action::Drag, 7, 1))
      back = button.pressed?
      router.route(mouse(Mouse::Action::Drag, 7, 0))
      router.route(mouse(Mouse::Action::Release, 7, 0))
      expect({held, off, back, button.pressed?, presses}).to eq({true, false, true, false, [] of String})
    end

    it "needs the left button" do
      router.route(mouse(Mouse::Action::Press, 3, 1, Mouse::Button::Right))
      router.route(mouse(Mouse::Action::Release, 3, 1, Mouse::Button::Right))
      expect({presses, button.focused?}).to eq({[] of String, true})
    end

    it "is dropped when a dialog opens before the release" do
      router.route(mouse(Mouse::Action::Press, 3, 1))
      dialog = Termify::Vision::Dialog(Bool).new("D", Rect.new(0, 0, 8, 2), Group.new) { }
      root.add(dialog)
      router.route(mouse(Mouse::Action::Release, 3, 1))
      dialog.cancel
      router.report_focus
      expect({button.pressed?, presses}).to eq({false, [] of String})
    end
  end

  it "does not report a check box that is set from code" do
    box.ticked = true
    expect({presses, draw}).to eq({[] of String, "[x] Wrap  \n  [ OK ]  "})
  end
end
