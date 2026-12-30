require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Column = Termify::Vision::Column
private alias EventRouter = Termify::Vision::EventRouter
private alias Fold = Termify::Vision::Fold
private alias Key = Termify::Vision::Key
private alias Label = Termify::Vision::Label
private alias List = Termify::Vision::List
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Row = Termify::Vision::Row
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias Theme = Termify::Vision::Theme
private alias View = Termify::Vision::View

private LEFT  = Key.new(Key::Name::Left)
private RIGHT = Key.new(Key::Name::Right)
private ENTER = Key.new(Key::Name::Enter)

private def painted(view : View, width : Int32, height : Int32) : Surface
  view.bounds = Rect.new(0, 0, width, height)
  view.update_layout
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface))
  surface
end

private def drawn(view : View, width : Int32, height : Int32) : Array(String)
  painted(view, width, height).to_s.lines.map(&.rstrip)
end

private def click(router : EventRouter, x : Int32, y : Int32) : Nil
  router.route(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y))
  router.route(Mouse.new(Mouse::Action::Release, Mouse::Button::Left, x, y))
end

Spectator.describe Fold do
  let(body) { Label.new("one two three", wrap: true) }
  let(fold) { Fold.new("Thinking", body) }
  let(screen) do
    Column.new.tap do |column|
      column.add(fold, size: :fit)
      column.add(Label.new("next"), size: :fit)
    end
  end
  let(router) { EventRouter.new(screen) }

  it "shows its body beneath the title once it is open, and moves what follows" do
    expect(drawn(screen, 10, 4)).to eq(["> Thinking", "next", "", ""])
    fold.open = true
    expect(drawn(screen, 10, 4)).to eq(["v Thinking", "  one two", "  three", "next"])
  end

  it "can be open to begin with" do
    expect(Fold.new("a", body, open: true).height_for(20)).to eq(2)
  end

  it "is toggled by a click anywhere on the title" do
    painted(screen, 20, 4)
    click(router, 15, 0)
    expect(fold.open?).to be_true
    click(router, 0, 0)
    expect(fold.open?).to be_false
  end

  it "is toggled by Enter and Space, opened by Right and closed by Left" do
    painted(screen, 20, 4)
    open = {ENTER, ENTER, RIGHT, LEFT, Key.new(' ')}.map do |key|
      router.route(key)
      fold.open?
    end
    expect(open).to eq({true, false, true, false, true})
  end

  it "leaves an arrow alone that would change nothing" do
    painted(screen, 20, 4)
    expect(router.route(LEFT)).to be_false
    fold.open = true
    expect(router.route(RIGHT)).to be_false
  end

  it "says when the user toggles it, but not when the program does" do
    toggles = [] of Bool
    fold.on_toggle { |open| toggles << open }
    fold.open = true
    painted(screen, 20, 4)
    router.route(ENTER)
    router.route(ENTER)
    expect(toggles).to eq([false, true])
  end

  describe "the note" do
    it "is at the right end, and can change with the title" do
      fold.note = "12 s"
      expect(drawn(fold, 20, 1)).to eq(["> Thinking      12 s"])
      fold.title = "Thought"
      fold.note = "done"
      expect(drawn(fold, 20, 1)).to eq(["> Thought       done"])
    end

    it "is kept when the title is too long, unless it would take half of the row" do
      fold.note = "done"
      expect(drawn(fold, 14, 1)).to eq(["> Thinki  done"])
      expect(drawn(fold, 11, 1)).to eq(["> Thinking"])
    end
  end

  it "marks the title that has the focus, and not the note" do
    fold.note = "x"
    surface = painted(fold, 14, 1)
    expect({surface[0, 0].style.attrs, surface[11, 0].style.attrs, surface[13, 0].style.attrs}).to eq({Attr::Reverse, Attr::None, Attr::Dim})
  end

  it "has the marks of the theme" do
    theme = Theme.new
    theme.replace_symbols("fold", open: "▾", closed: "▸")
    marks = {false, true}.map do |open|
      fold.open = open
      fold.bounds = Rect.new(0, 0, 10, 1)
      surface = Surface.new(10, 1)
      fold.draw(Painter.new(surface, theme: theme))
      surface[0, 0].glyph.char
    end
    expect(marks).to eq({'▸', '▾'})
  end

  it "gives the focus back to its title when it closes around it" do
    field = TextField.new
    fold = Fold.new("Name", field, open: true)
    group = Column.new
    group.add(fold, size: :fit)
    field.focus
    fold.open = false
    expect(group.focus_end.focused?).to be_true
    expect(field.focused?).to be_false
    expect(group.tab_stops.size).to eq(1)
  end

  it "would like the width of its title and note, or of its body if that shows" do
    fold.note = "ok"
    expect(fold.width).to eq(14)
    fold.open = true
    expect(fold.width).to eq(15)
    row = Row.new
    row.add(fold, size: :fit)
    expect(row.width).to eq(15)
  end

  it "has no wish of its own when its body has none" do
    expect(Fold.new("a", List.new(["b"]), open: true).height_for(9)).to be_nil
  end

  describe "in a view that scrolls and follows the end" do
    let(long) { Fold.new("Long", Label.new((1..9).join('\n'))) }
    let(scroll) { ScrollView.new(content, follow: true) }
    let(content) do
      Column.new.tap do |column|
        column.add(Label.new("a\nb\nc"), size: :fit)
        column.add(long, size: :fit)
      end
    end

    it "keeps its title in sight when it opens, by key or click" do
      router = EventRouter.new(scroll)
      expect(drawn(scroll, 8, 3).map(&.[0])).to eq(['b', 'c', '>'])
      router.route(ENTER)
      expect(drawn(scroll, 8, 3).map(&.[0])).to eq(['v', ' ', ' '])
      router.route(ENTER)
      drawn(scroll, 8, 3)
      click(router, 0, 2)
      expect(drawn(scroll, 8, 3).map(&.[0])).to eq(['v', ' ', ' '])
    end
  end
end
