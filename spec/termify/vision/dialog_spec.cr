require "../../spec_helper"
require "../../../src/termify/vision"

private alias Button = Termify::Vision::Button
private alias Desktop = Termify::Vision::Desktop
private alias Event = Termify::Vision::Event
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Look = Termify::Vision::Look
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Style = Termify::Vision::Style
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias Theme = Termify::Vision::Theme
private alias View = Termify::Vision::View
private alias Window = Termify::Vision::Window

# Can have the focus, and records the events it is offered.
private class Field < View
  getter seen = [] of Event

  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
  end

  def handle(event : Event) : Bool
    @seen << event
    false
  end
end

private ESCAPE = Key.new(Key::Name::Escape)
private F6     = Key.new(Key::Name::F6)
private ENTER  = Key.new(Key::Name::Enter)
private TAB    = Key.new(Key::Name::Tab)

private def mouse(action : Mouse::Action, x : Int32, y : Int32, button = Mouse::Button::Left) : Mouse
  Mouse.new(action, button, x, y)
end

private def press(x : Int32, y : Int32) : Mouse
  mouse(Mouse::Action::Press, x, y)
end

Spectator.describe Termify::Vision::Dialog do
  let(root) { Group.new }
  let(desktop) { Desktop.new }
  let(status) { Field.new }
  let(behind) { Field.new }
  let(window) { Window.new("W", Rect.new(0, 0, 8, 3), behind) }
  let(field) { Field.new }
  let(answers) { [] of Bool? }
  let(dialog) { Termify::Vision::Dialog(Bool).new("D", Rect.new(6, 1, 8, 3), field) { |answer| answers << answer } }
  let(router) { EventRouter.new(root) }

  before_each do
    root.bounds = Rect.new(0, 0, 20, 6)
    root.add(desktop, Rect.new(0, 0, 20, 5))
    root.add(status, Rect.new(0, 5, 20, 1))
    desktop.add(window)
  end

  describe "the focus" do
    it "moves into the dialog, and back to where it was, wherever that is" do
      status.focus
      desktop.add(dialog)
      during = {status.focused?, field.focused?, window.active?}
      dialog.cancel
      expect({during, status.focused?}).to eq({ {false, true, false}, true })
    end

    it "goes to the dialog opened last, then back through the others" do
      inner = Field.new
      second = Termify::Vision::Dialog(Bool).new("E", Rect.new(2, 0, 8, 3), inner) { }
      desktop.add(dialog)
      desktop.add(second)
      both = {inner.focused?, field.focused?}
      second.cancel
      one = field.focused?
      dialog.cancel
      expect({both, one, behind.focused?}).to eq({ {true, false}, true, true })
    end

    it "is limited in the same way in a group that is not a desktop" do
      group = Group.new
      name = Field.new
      group.add(name)
      group.add(dialog)
      during = name.focused?
      dialog.cancel
      expect({during, name.focused?}).to eq({false, true})
    end
  end

  describe "closing" do
    it "passes on the answer, once" do
      desktop.add(dialog)
      dialog.close(true)
      dialog.close(false)
      expect({answers, dialog.parent}).to eq({[true], nil})
    end

    it "passes on nil for Escape" do
      desktop.add(dialog)
      router.route(ESCAPE)
      expect({answers, dialog.parent}).to eq({[nil], nil})
    end

    it "ignores Escape when told to" do
      dialog.escape_cancels = false
      desktop.add(dialog)
      expect({router.route(ESCAPE), answers.empty?, field.focused?}).to eq({true, true, true})
    end
  end

  describe "input" do
    before_each { desktop.add(dialog) }

    it "goes no further when the dialog leaves a key alone" do
      handled = {router.route(Key.new('q')), router.route(F6)}
      expect({handled, behind.seen.empty?, field.focused?}).to eq({ {true, true}, true, true })
    end

    it "leaves Ctrl-C and Ctrl-Z to the application, once the dialog has no use for them" do
      keys = {'c', 'z'}.map { |char| Key.new(char, Termify::Vision::Modifiers::Ctrl) }
      handled = keys.map { |key| router.route(key) }
      expect({handled, field.seen, behind.seen.empty?}).to eq({ {false, false}, keys.to_a, true })
    end

    it "is consumed outside the dialog, without moving the focus" do
      wheel = mouse(Mouse::Action::Scroll, 1, 1, Mouse::Button::WheelUp)
      handled = [press(1, 1), press(1, 5), wheel].map { |event| router.route(event) }
      dialog.cancel
      expect({handled, behind.seen.empty?, status.seen.empty?, behind.focused?})
        .to eq({[true, true, true], true, true, true})
    end

    it "reaches the dialog in its own coordinates" do
      router.route(press(8, 2))
      expect(field.seen).to eq([press(1, 0)])
    end

    it "still moves the dialog by its title" do
      router.route(press(8, 1))
      router.route(mouse(Mouse::Action::Drag, 9, 2))
      expect(dialog.bounds).to eq(Rect.new(7, 2, 8, 3))
    end
  end

  it "cancels a drag in progress behind it" do
    router.route(press(2, 0))
    desktop.add(dialog)
    router.route(mouse(Mouse::Action::Drag, 9, 3))
    expect(window.bounds).to eq(Rect.new(0, 0, 8, 3))
  end

  it "stays above a window opened or focused behind it, which has the focus afterwards" do
    desktop.add(dialog)
    desktop.add(Window.new("N", Rect.new(0, 0, 8, 3), Field.new))
    window.focus
    during = {desktop.children.last.same?(dialog), desktop.windows.last.title, field.focused?}
    dialog.cancel
    expect({during, behind.focused?}).to eq({ {true, "W", true}, true })
  end

  it "keeps windows behind it from being arranged" do
    desktop.add(dialog)
    expect({desktop.arrange_window, window.arranging?}).to eq({false, false})
  end

  it "can be centered" do
    expect(desktop.centered(10, 3)).to eq(Rect.new(5, 1, 10, 3))
  end

  it "has looks of its own, apart from a window's" do
    theme = Theme.new
    theme.set("window", Look.new(bg: Colorize::ColorANSI::Blue))
    theme.set("dialog", Look.new(reverse: true))
    surface = Surface.new(20, 6)
    desktop.add(dialog)
    root.draw(Painter.new(surface, theme: theme))
    expect({surface[1, 1].style, surface[7, 2].style, surface[7, 1].style})
      .to eq({Style.new(bg: Colorize::ColorANSI::Blue), Style.new(attrs: Style::Attr::Reverse),
              Style.new(attrs: Style::Attr::Reverse)})
  end

  describe "with buttons" do
    let(name) { TextField.new }
    let(names) { [] of String? }
    let(surface) { Surface.new(20, 6) }
    let(form) do
      Termify::Vision::Dialog(String).new("Name", Rect.new(0, 0, 20, 4), name) { |answer| names << answer }
    end

    before_each do
      form.button("Save", default: true) { name.text unless name.text.blank? }
      form.button("Stop") { form.cancel }
      desktop.add(form)
    end

    def type(string : String) : Nil
      string.each_char { |char| router.route(Key.new(char)) }
    end

    # The attributes that the first and second buttons are drawn with.
    def looks : {Style::Attr, Style::Attr}
      root.draw(Painter.new(surface))
      {surface[1, 2].style.attrs, surface[11, 2].style.attrs}
    end

    it "places them beneath the content, which has the focus" do
      type("Ada")
      root.draw(Painter.new(surface))
      expect(surface.to_s.lines.first(4))
        .to eq(["╔═ Name ═══════════╗", "║Ada               ║", "║[ Save ]  [ Stop ]║", "╚══════════════════╝"])
    end

    it "closes with what the button's block returns" do
      type("Ada")
      router.route(TAB)
      router.route(ENTER)
      expect({names, form.parent}).to eq({["Ada"], nil})
    end

    it "stays open when that is nil" do
      router.route(ENTER)
      still_open = !form.parent.nil?
      type("Ada")
      router.route(ENTER)
      expect({still_open, names}).to eq({true, ["Ada"]})
    end

    it "lets another button that has the focus take Enter" do
      type("Ada")
      2.times { router.route(TAB) }
      router.route(ENTER)
      expect(names).to eq([nil])
    end

    it "marks the default only while Enter would press it" do
      in_field = looks
      router.route(TAB)
      on_save = looks
      router.route(TAB)
      expect({in_field, on_save, looks}).to eq({
        {Style::Attr::Bold, Style::Attr::None},
        {Style::Attr::Bold | Style::Attr::Reverse, Style::Attr::None},
        {Style::Attr::None, Style::Attr::Reverse},
      })
    end

    it "has one default at most, the last" do
      form.button("x", default: true) { nil }
      router.route(ENTER)
      expect({names, form.parent.nil?}).to eq({[] of String?, false})
    end
  end

  it "accepts false as an answer" do
    dialog.button("No") { false }
    desktop.add(dialog)
    router.route(TAB)
    router.route(ENTER)
    expect(answers).to eq([false])
  end

  it "gives the default button the focus when the content cannot have it" do
    question = Termify::Vision::Dialog(Bool).new("Q", Rect.new(0, 0, 20, 4), Group.new) { |answer| answers << answer }
    question.button("Yes") { true }
    no = question.button("No", default: true) { false }
    desktop.add(question)
    expect(no.focused?).to be_true
  end

  it "leaves Enter alone without a default button" do
    dialog.button("No") { false }
    desktop.add(dialog)
    router.route(ENTER)
    expect({answers, field.focused?}).to eq({[] of Bool?, true})
  end
end
