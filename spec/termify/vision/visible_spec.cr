require "../../spec_helper"
require "../../../src/termify/vision"

private alias Button = Termify::Vision::Button
private alias Column = Termify::Vision::Column
private alias Desktop = Termify::Vision::Desktop
private alias Dialog = Termify::Vision::Dialog
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Label = Termify::Vision::Label
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Row = Termify::Vision::Row
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias View = Termify::Vision::View
private alias Window = Termify::Vision::Window

private TAB   = Key.new(Key::Name::Tab)
private ENTER = Key.new(Key::Name::Enter)

private def drawn(view : View, width : Int32, height : Int32) : Array(String)
  view.bounds = Rect.new(0, 0, width, height)
  view.update_layout
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface))
  surface.to_s.lines
end

private def click(action : Mouse::Action, x : Int32, y : Int32) : Mouse
  Mouse.new(action, Mouse::Button::Left, x, y)
end

# Three fields, one to a row.
private class Form < Column
  getter first = TextField.new("one")
  getter second = TextField.new("two")
  getter third = TextField.new("three")

  def initialize
    super
    {first, second, third}.each { |field| add(field, size: 1) }
  end
end

private def form : Form
  Form.new.tap { |form| form.bounds = Rect.new(0, 0, 10, 3) }
end

# Counts the keys it is offered as shortcuts.
private class Ear < View
  getter heard = 0

  def draw(painter : Painter) : Nil
  end

  def shortcut(key : Key) : Bool
    @heard += 1
    false
  end
end

private def window(title : String) : Window
  Window.new(title, Rect.new(0, 0, 10, 3), TextField.new)
end

Spectator.describe "View#visible?" do
  describe "in a row or a column" do
    it "gives the room of a hidden child, and its gap, to the others" do
      side = Label.new("side")
      row = Row.new(gap: 1)
      row.add(side, size: :fit)
      row.add(Label.new("conversation"))
      expect(drawn(row, 12, 1)).to eq(["side convers"])
      side.visible = false
      expect(drawn(row, 12, 1)).to eq(["conversation"])
    end

    it "puts the child back where it was, at the size it had" do
      side = Label.new("side")
      row = Row.new(gap: 1)
      row.add(side, size: 50.percent)
      row.add(Label.new("main"))
      before = drawn(row, 11, 1)
      side.visible = false
      drawn(row, 11, 1)
      side.visible = true
      expect(drawn(row, 11, 1)).to eq(before)
    end

    it "counts for nothing in what the container would like" do
      note = Label.new("a long note")
      column = Column.new(gap: 1)
      column.add(Label.new("text"), size: :fit)
      column.add(note, size: :fit)
      expect({column.width, column.height_for(20)}).to eq({11, 3})
      note.visible = false
      expect({column.width, column.height_for(20)}).to eq({4, 1})
    end
  end

  it "is not drawn in a group that places its children by hand" do
    group = Group.new
    label = Label.new("here")
    group.add(label, Rect.new(0, 0, 4, 1))
    expect(drawn(group, 4, 1)).to eq(["here"])
    label.visible = false
    expect(drawn(group, 4, 1)).to eq(["    "])
  end

  it "keeps up with text that came while it was hidden" do
    text = Label.new("1", wrap: true)
    log = ScrollView.new(text, follow: true)
    column = Column.new
    column.add(log)
    drawn(column, 3, 2)
    log.visible = false
    drawn(column, 3, 2)
    text.text = "1\n2\n3\n4"
    drawn(column, 3, 2)
    log.visible = true
    drawn(column, 3, 2)
    expect(log.at_end?).to be_true
    expect(log.scroll).to eq(2)
  end

  describe "the focus" do
    it "goes elsewhere when its view is hidden, and returns with it" do
      form = form()
      form.second.focus
      form.second.visible = false
      expect(form.first.focused?).to be_true
      form.second.visible = true
      expect(form.second.focused?).to be_true
    end

    it "stays where the user has moved it since" do
      form = form()
      form.second.focus
      form.second.visible = false
      EventRouter.new(form).route(TAB)
      expect(form.third.focused?).to be_true
      form.second.visible = true
      expect(form.third.focused?).to be_true
    end

    it "is told to views as it goes" do
      form = form()
      group = Group.new
      group.add(form)
      router = EventRouter.new(group)
      button = Button.new("x")
      form.add(button, size: 1)
      form.bounds = Rect.new(0, 0, 10, 4)
      group.bounds = Rect.new(0, 0, 10, 4)
      router.route(click(Mouse::Action::Press, 1, 3))
      expect(button.pressed?).to be_true
      button.visible = false
      router.report_focus
      expect(button.pressed?).to be_false
    end

    it "is passed over by Tab" do
      form = form()
      form.second.visible = false
      EventRouter.new(form).route(TAB)
      expect(form.third.focused?).to be_true
    end

    it "cannot be given to a hidden view" do
      form = form()
      form.second.visible = false
      expect(form.second.focus).to be_false
      form.second.visible = true
      expect(form.first.focused?).to be_true
    end

    it "given within a hidden group, waits until that has it" do
      session = form()
      prompt = TextField.new
      screen = Column.new
      screen.add(prompt)
      screen.add(session)
      session.visible = false
      expect(session.third.focus).to be_true
      expect(prompt.focused?).to be_true
      session.visible = true
      expect(prompt.focused?).to be_true
      session.focus
      expect(session.third.focused?).to be_true
    end
  end

  describe "events" do
    it "get no further than what shows" do
      form = form()
      cover = Button.new("cover")
      form.add(cover, size: 1)
      cover.bounds = Rect.new(0, 1, 10, 1)
      cover.visible = false
      EventRouter.new(form).route(click(Mouse::Action::Press, 1, 1))
      expect(form.second.focused?).to be_true
    end

    it "are not offered as shortcuts" do
      ear = Ear.new
      group = Group.new
      inner = Group.new
      inner.add(ear)
      group.add(inner)
      router = EventRouter.new(group)
      router.route(Key.new('a'))
      inner.visible = false
      router.route(Key.new('a'))
      expect(ear.heard).to eq(1)
    end

    it "do not press a button hidden under the pointer" do
      presses = 0
      button = Button.new("Go")
      button.on_press { presses += 1 }
      inner = Column.new
      inner.add(button, size: 1)
      screen = Column.new
      screen.add(inner)
      screen.bounds = Rect.new(0, 0, 10, 1)
      router = EventRouter.new(screen)
      router.route(click(Mouse::Action::Press, 1, 0))
      inner.visible = false
      router.route(click(Mouse::Action::Release, 1, 0))
      expect(presses).to eq(0)
    end
  end

  describe "windows" do
    let(desktop) { Desktop.new.tap(&.bounds=(Rect.new(0, 0, 40, 10))) }
    let(one) { window("one") }
    let(two) { window("two") }
    let(three) { window("three") }

    before_each { {one, two, three}.each { |window| desktop.add(window) } }

    it "give the focus to the next one down when hidden" do
      three.visible = false
      expect(two.active?).to be_true
    end

    it "are passed over by the keys that go round them" do
      two.visible = false
      desktop.next_window
      expect(one.active?).to be_true
      desktop.previous_window
      expect(three.active?).to be_true
      expect(desktop.windows.size).to eq(3)
    end
  end

  describe "in a dialog" do
    it "closes up the buttons, and Enter does not press a hidden default" do
      answers = [] of Bool?
      dialog = Dialog(Bool).new("Sure?", Rect.new(0, 0, 24, 4), TextField.new) { |answer| answers << answer }
      yes = dialog.button("Yes", default: true) { true }
      dialog.button("No") { false }
      group = Group.new
      group.add(dialog)
      yes.visible = false
      expect(drawn(group, 24, 4)[2]).to eq("║        [ No ]        ║")
      EventRouter.new(group).route(ENTER)
      expect(answers).to be_empty
    end

    it "lets input through to what is behind once it is hidden" do
      field = TextField.new
      group = Group.new
      group.add(field, Rect.new(0, 0, 10, 1))
      dialog = Dialog(Bool).new("Sure?", Rect.new(0, 0, 24, 4), TextField.new) { }
      group.add(dialog)
      dialog.visible = false
      EventRouter.new(group).route(Key.new('a'))
      expect(field.text).to eq("a")
    end
  end

  it "is shown only when everything around it is" do
    form = form()
    group = Group.new
    outer = Group.new
    outer.add(group)
    group.add(form)
    expect(form.first.shown?).to be_true
    group.visible = false
    expect({form.first.visible?, form.first.shown?}).to eq({true, false})
  end

  it "does nothing to the view at the root" do
    form = form()
    form.visible = false
    expect(form.first.focused?).to be_true
    expect(form.first.focus).to be_true
    expect(form.first.shown?).to be_true
  end
end
