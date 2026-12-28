require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Button = Termify::Vision::Button
private alias CheckBox = Termify::Vision::CheckBox
private alias Column = Termify::Vision::Column
private alias Desktop = Termify::Vision::Desktop
private alias Dialog = Termify::Vision::Dialog
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Label = Termify::Vision::Label
private alias List = Termify::Vision::List
private alias Look = Termify::Vision::Look
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Row = Termify::Vision::Row
private alias ScrollView = Termify::Vision::ScrollView
private alias Style = Termify::Vision::Style
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias Theme = Termify::Vision::Theme
private alias View = Termify::Vision::View
private alias Window = Termify::Vision::Window

private TAB   = Key.new(Key::Name::Tab)
private ENTER = Key.new(Key::Name::Enter)

private def press(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y)
end

private def release(x : Int32, y : Int32) : Mouse
  Mouse.new(Mouse::Action::Release, Mouse::Button::Left, x, y)
end

private def painted(view : View, width : Int32, height : Int32, theme : Theme = Theme::DEFAULT) : Surface
  view.bounds = Rect.new(0, 0, width, height)
  view.update_layout
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface, theme: theme))
  surface
end

# Which cells of a row are dim.
private def dim(surface : Surface, row : Int32) : String
  String.build { |io| surface.width.times { |x| io << (surface[x, row].style.attrs.dim? ? 'd' : '.') } }
end

# Two fields and a button, one to a row.
private class Form < Column
  getter first = TextField.new("one")
  getter second = TextField.new("two")
  getter button = Button.new("Go")
  getter presses = 0

  def initialize
    super
    button.on_press { @presses += 1 }
    {first, second, button}.each { |view| add(view, size: 1) }
  end
end

private def form : Form
  Form.new.tap(&.bounds=(Rect.new(0, 0, 10, 3)))
end

# Draws in a style of its own, and not one from the theme.
private class Plain < View
  STYLE = Style.new(attrs: Attr::Bold | Attr::Underline)

  def draw(painter : Painter) : Nil
    painter.text(0, 0, "ab", STYLE)
    painter.put(2, 0, Termify::Vision::Glyph.new('c'), STYLE)
    painter.fill(Rect.new(3, 0, 2, 1), STYLE, 'd')
  end
end

Spectator.describe "View#enabled?" do
  describe "inherited from a group" do
    it "leaves what each child has of its own" do
      form = form()
      screen = Column.new
      screen.add(form)
      form.first.enabled = false
      form.enabled = false
      expect({form.first.enabled?, form.second.enabled?}).to eq({false, true})
      expect({form.first.usable?, form.second.usable?}).to eq({false, false})
      form.enabled = true
      expect({form.first.usable?, form.second.usable?}).to eq({false, true})
    end

    it "does nothing at the root" do
      form = form()
      form.enabled = false
      expect(form.first.usable?).to be_true
      expect(form.first.focused?).to be_true
    end
  end

  describe "the look" do
    it "covers a label and a field in a row, but nothing beside them" do
      port = Row.new(gap: 1)
      port.add(Label.new("Port"), size: :fit)
      port.add(TextField.new("80"))
      form = Column.new
      form.add(port, size: 1)
      form.add(Label.new("Name    "), size: 1)
      port.enabled = false
      surface = painted(form, 8, 2)
      expect(surface.to_s.lines).to eq(["Port 80 ", "Name    "])
      expect([dim(surface, 0), dim(surface, 1)]).to eq(["dddd.ddd", "........"])
    end

    it "is laid over a component that knows nothing of it, and keeps its other attributes" do
      group = Group.new
      plain = Plain.new
      group.add(plain, Rect.new(0, 0, 5, 1))
      plain.enabled = false
      surface = painted(group, 5, 1)
      group.bounds = Rect.new(0, 0, 5, 1)
      expect((0...5).map { |x| surface[x, 0].style.attrs }.uniq!).to eq([Attr::Dim | Attr::Underline])
    end

    it "is what the theme says" do
      theme = Theme.new
      theme.set("disabled", Look.new(fg: :dark_gray, dim: false))
      group = Group.new
      box = CheckBox.new("x")
      group.add(box, Rect.new(0, 0, 5, 1))
      box.enabled = false
      style = painted(group, 5, 1, theme)[0, 0].style
      expect({style.fg, style.attrs}).to eq({Colorize::ColorANSI::DarkGray, Attr::None})
    end

    it "keeps the room of the view" do
      form = form()
      form.second.enabled = false
      expect(painted(form, 6, 3).to_s.lines).to eq(["one   ", "two   ", "[ Go ]"])
    end
  end

  describe "the focus" do
    it "is passed over by Tab" do
      form = form()
      form.second.enabled = false
      EventRouter.new(form).route(TAB)
      expect(form.button.focused?).to be_true
    end

    it "goes elsewhere, and returns once the view is enabled" do
      form = form()
      form.button.focus
      form.button.enabled = false
      expect(form.first.focused?).to be_true
      expect(form.button.focus).to be_false
      form.button.enabled = true
      expect(form.button.focused?).to be_true
    end
  end

  describe "the mouse" do
    it "does not press a disabled button" do
      form = form()
      form.button.enabled = false
      router = EventRouter.new(form)
      router.route(press(1, 2))
      router.route(release(1, 2))
      expect({form.presses, form.first.focused?}).to eq({0, true})
    end

    it "abandons a press when the button is disabled before the release" do
      form = form()
      router = EventRouter.new(form)
      router.route(press(1, 2))
      form.button.enabled = false
      router.route(release(1, 2))
      expect({form.presses, form.button.pressed?}).to eq({0, false})
    end

    it "does not go through to what is beneath" do
      group = Group.new
      field = TextField.new
      cover = Button.new("cover")
      other = TextField.new
      group.add(other, Rect.new(0, 1, 10, 1))
      group.add(field, Rect.new(0, 0, 10, 1))
      group.add(cover, Rect.new(0, 0, 10, 1))
      group.bounds = Rect.new(0, 0, 10, 2)
      cover.enabled = false
      EventRouter.new(group).route(press(1, 0))
      expect(other.focused?).to be_true
    end

    it "scrolls what a disabled list is in" do
      column = Column.new
      list = List.new((1..9).map(&.to_s))
      column.add(list, size: 6)
      view = ScrollView.new(column)
      view.bounds = Rect.new(0, 0, 5, 3)
      view.update_layout
      list.enabled = false
      EventRouter.new(view).route(Mouse.new(Mouse::Action::Scroll, Mouse::Button::WheelDown, 0, 0))
      expect(view.scroll).to eq(3)
    end

    it "brings a window to the front by a press on a disabled button" do
      desktop = Desktop.new
      desktop.bounds = Rect.new(0, 0, 40, 10)
      form = form()
      behind = desktop.add(Window.new("A", Rect.new(0, 0, 12, 5), form))
      front = desktop.add(Window.new("B", Rect.new(20, 0, 12, 5), TextField.new))
      form.button.enabled = false
      router = EventRouter.new(desktop)
      expect(front.active?).to be_true
      router.route(press(2, 3))
      router.route(release(2, 3))
      expect({behind.active?, form.presses, form.first.focused?}).to eq({true, 0, true})
    end
  end

  it "leaves a window in focus when everything in it is disabled" do
    desktop = Desktop.new
    desktop.bounds = Rect.new(0, 0, 40, 10)
    form = form()
    window = desktop.add(Window.new("A", Rect.new(0, 0, 12, 5), form))
    form.enabled = false
    expect(window.focused?).to be_true
  end

  describe "in a dialog" do
    let(answers) { [] of Bool? }
    let(field) { TextField.new }
    let(behind) { TextField.new }
    let(group) { Group.new }
    let(router) { EventRouter.new(group) }
    let(dialog) do
      Dialog(Bool).new("Sure?", Rect.new(0, 1, 24, 4), field) { |answer| answers << answer }
    end

    before_each do
      group.add(behind, Rect.new(0, 0, 10, 1))
      group.add(dialog)
    end

    it "keeps Enter from pressing a disabled default button" do
      yes = dialog.button("Yes", default: true) { true }
      yes.enabled = false
      router.route(ENTER)
      expect(answers).to be_empty
      yes.enabled = true
      router.route(ENTER)
      expect(answers).to eq([true])
    end

    it "takes no input itself when it is disabled, and still lets none through" do
      dialog.button("Yes", default: true) { true }
      dialog.enabled = false
      {Key.new('a'), ENTER, Key.new(Key::Name::Escape), press(2, 0)}.each { |event| router.route(event) }
      expect({answers.empty?, field.text, behind.text, behind.focused?}).to eq({true, "", "", false})
      dialog.enabled = true
      router.route(Key.new('b'))
      expect(field.text).to eq("b")
    end
  end
end
