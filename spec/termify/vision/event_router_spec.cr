require "../../spec_helper"
require "../../../src/termify/vision"

private alias Action = Termify::Vision::Mouse::Action
private alias Event = Termify::Vision::Event
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Paste = Termify::Vision::Paste
private alias Rect = Termify::Vision::Rect
private alias Resize = Termify::Vision::Resize
private alias View = Termify::Vision::View

# Records what it is offered, and handles it or not as told.
private class Probe < View
  getter seen = [] of Event
  getter focus_changes = [] of Bool
  getter? focusable : Bool
  getter times_left = 0

  def initialize(@takes : Bool = false, @focusable : Bool = false)
  end

  def draw(painter : Painter) : Nil
  end

  def handle(event : Event) : Bool
    @seen << event
    @takes
  end

  def focus_changed(focused : Bool) : Nil
    @focus_changes << focused
  end

  def pointer_left : Nil
    @times_left += 1
  end
end

private class ProbeGroup < Group
  getter seen = [] of Event

  def handle(event : Event) : Bool
    @seen << event
    false
  end
end

private TAB       = Key.new(Key::Name::Tab)
private SHIFT_TAB = Key.new(Key::Name::Tab, Modifiers::Shift)

private def mouse(action : Action, x : Int32, y : Int32, button = Mouse::Button::Left) : Mouse
  Mouse.new(action, button, x, y)
end

Spectator.describe Termify::Vision::EventRouter do
  let(root) { ProbeGroup.new.tap(&.bounds=(Rect.new(0, 0, 20, 10))) }
  let(router) { EventRouter.new(root) }

  describe "keys and pastes" do
    it "go to the focused view, then up through its parents" do
      inner = ProbeGroup.new
      root.add(inner)
      other = inner.add(Probe.new(focusable: true)).as(Probe)
      view = inner.add(Probe.new(focusable: true)).as(Probe)
      view.focus

      key, paste = Key.new('a'), Paste.new("text")
      expect({router.route(key), router.route(paste)}).to eq({false, false})
      expect({view.seen, inner.seen, root.seen, other.seen})
        .to eq({[key, paste], [key, paste], [key, paste], [] of Event})
    end

    it "stop at the view that handles them" do
      view = root.add(Probe.new(takes: true, focusable: true)).as(Probe)
      expect({router.route(Key.new('a')), view.seen.size, root.seen.size}).to eq({true, 1, 0})
    end
  end

  describe "Tab" do
    it "visits every focusable view in the tree, and goes round" do
      inner = Group.new
      first, second, third = Probe.new(focusable: true), Probe.new(focusable: true), Probe.new(focusable: true)
      root.add(first)
      root.add(Probe.new)
      root.add(inner)
      inner.add(second)
      root.add(third)

      visited = [TAB, TAB, TAB, SHIFT_TAB].map do |key|
        router.route(key)
        [first, second, third].index(&.focused?)
      end
      expect(visited).to eq([1, 2, 0, 2])
    end

    it "stays with a view that handles it" do
      editor = root.add(Probe.new(takes: true, focusable: true))
      root.add(Probe.new(focusable: true))
      router.route(TAB)
      expect(editor.focused?).to be_true
    end

    it "is unhandled when nothing can have the focus" do
      expect(router.route(TAB)).to be_false
    end
  end

  describe "the mouse" do
    it "goes to the topmost view under it, in that view's coordinates" do
      below = root.add(Probe.new(takes: true), Rect.new(0, 0, 10, 5)).as(Probe)
      above = root.add(Probe.new(takes: true), Rect.new(3, 2, 10, 5)).as(Probe)
      router.route(mouse(Action::Press, 4, 4))
      router.route(mouse(Action::Press, 1, 1))
      expect({above.seen, below.seen}).to eq({[mouse(Action::Press, 1, 2)], [mouse(Action::Press, 1, 1)]})
    end

    it "passes through a view that does not handle it, to what is beneath and then the parent" do
      button = root.add(Probe.new, Rect.new(0, 0, 10, 5)).as(Probe)
      overlay = root.add(Probe.new, Rect.new(0, 0, 10, 5)).as(Probe)
      handled = router.route(mouse(Action::Press, 2, 2))
      expect({handled, overlay.seen.size, button.seen.size, root.seen.size}).to eq({false, 1, 1, 1})
    end

    it "focuses a focusable view with a press, and stops there" do
      root.add(Probe.new(focusable: true), Rect.new(0, 0, 5, 5))
      beneath = root.add(Probe.new(takes: true), Rect.new(5, 0, 5, 5)).as(Probe)
      field = root.add(Probe.new(focusable: true), Rect.new(5, 0, 5, 5))
      expect({router.route(mouse(Action::Press, 6, 1)), field.focused?, beneath.seen.size}).to eq({true, true, 0})
    end

    it "does not move the focus with the wheel" do
      first = root.add(Probe.new(focusable: true), Rect.new(0, 0, 5, 5))
      second = root.add(Probe.new(takes: true, focusable: true), Rect.new(5, 0, 5, 5)).as(Probe)
      router.route(mouse(Action::Scroll, 6, 1, Mouse::Button::WheelUp))
      expect({first.focused?, second.seen.size}).to eq({true, 1})
    end

    it "sends every drag and the release to whoever took the press, wherever they are" do
      view = root.add(Probe.new(takes: true), Rect.new(5, 5, 2, 2)).as(Probe)
      actions = [mouse(Action::Press, 5, 5), mouse(Action::Drag, 0, 0), mouse(Action::Release, 19, 9)]
      handled = actions.map { |action| router.route(action) }
      after = router.route(mouse(Action::Drag, 5, 5))
      expect({handled, after}).to eq({[true, true, true], false})
      expect(view.seen).to eq([mouse(Action::Press, 0, 0), mouse(Action::Drag, -5, -5), mouse(Action::Release, 14, 4)])
    end

    it "starts afresh on a second press whose release never arrived" do
      left = root.add(Probe.new(takes: true), Rect.new(0, 0, 5, 5)).as(Probe)
      right = root.add(Probe.new(takes: true), Rect.new(5, 0, 5, 5)).as(Probe)
      router.route(mouse(Action::Press, 1, 1))
      router.route(mouse(Action::Press, 6, 1))
      expect({left.seen.size, right.seen.size}).to eq({1, 1})
    end

    it "drops the rest of a drag whose view has been removed" do
      view = root.add(Probe.new(takes: true), Rect.new(0, 0, 5, 5)).as(Probe)
      router.route(mouse(Action::Press, 1, 1))
      root.remove(view)
      expect({router.route(mouse(Action::Drag, 2, 2)), view.seen.size, root.seen.size}).to eq({true, 1, 0})
    end
  end

  it "tells the view that took a move when the pointer goes elsewhere" do
    left = root.add(Probe.new(takes: true), Rect.new(0, 0, 5, 5)).as(Probe)
    right = root.add(Probe.new(takes: true), Rect.new(5, 0, 5, 5)).as(Probe)
    counts = [{1, 1}, {2, 1}, {6, 1}, {12, 1}, {13, 1}].map do |x, y|
      router.route(mouse(Action::Move, x, y, Mouse::Button::None))
      {left.times_left, right.times_left}
    end
    expect(counts).to eq([{0, 0}, {0, 0}, {1, 0}, {1, 1}, {1, 1}])
  end

  it "tells views when the focus moves, however it moved" do
    first = root.add(Probe.new(focusable: true)).as(Probe)
    second = root.add(Probe.new(focusable: true)).as(Probe)
    router.route(Resize.new(20, 10))
    router.route(TAB)
    root.remove(second)
    router.route(Key.new('a'))
    expect({first.focus_changes, second.focus_changes}).to eq({[true, false, true], [true, false]})
  end

  it "gives the root the size of the screen" do
    expect({router.route(Resize.new(30, 12)), root.bounds}).to eq({true, Rect.new(0, 0, 30, 12)})
  end
end
