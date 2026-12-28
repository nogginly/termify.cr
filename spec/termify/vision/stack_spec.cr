require "../../spec_helper"
require "../../../src/termify/vision"

private alias Button = Termify::Vision::Button
private alias Column = Termify::Vision::Column
private alias Dialog = Termify::Vision::Dialog
private alias Group = Termify::Vision::Group
private alias Label = Termify::Vision::Label
private alias List = Termify::Vision::List
private alias Painter = Termify::Vision::Painter
private alias Percent = Termify::Vision::Percent
private alias Rect = Termify::Vision::Rect
private alias Row = Termify::Vision::Row
private alias ScrollView = Termify::Vision::ScrollView
private alias Stack = Termify::Vision::Stack
private alias Surface = Termify::Vision::Surface
private alias TextArea = Termify::Vision::TextArea
private alias View = Termify::Vision::View

# Has no wish of any kind.
private class Pane < View
  def draw(painter : Painter) : Nil
  end
end

private def pane : Pane
  Pane.new
end

private def shown(view : View, width : Int32, height : Int32) : Array(String)
  view.bounds = Rect.new(0, 0, width, height)
  redrawn(view)
end

private def redrawn(view : View) : Array(String)
  view.update_layout if view.is_a?(Group)
  surface = Surface.new(view.bounds.width, view.bounds.height)
  view.draw(Painter.new(surface))
  surface.to_s.lines
end

private def columns(row : Row, width : Int32) : Array({Int32, Int32})
  row.bounds = Rect.new(0, 0, width, 5)
  row.update_layout
  row.children.map { |child| {child.bounds.x, child.bounds.width} }
end

private def rows(column : Column, height : Int32) : Array({Int32, Int32})
  column.bounds = Rect.new(0, 0, 10, height)
  column.update_layout
  column.children.map { |child| {child.bounds.y, child.bounds.height} }
end

Spectator.describe Row do
  it "divides its width equally, with a column left over going to the first" do
    row = Row.new
    3.times { row.add(pane) }
    expect(columns(row, 11)).to eq([{0, 4}, {4, 4}, {8, 3}])
  end

  it "places its children side by side, as high as itself" do
    row = Row.new(gap: 1)
    row.add(pane, size: 3)
    row.add(pane)
    row.bounds = Rect.new(0, 0, 10, 5)
    row.update_layout
    expect(row.children.map(&.bounds)).to eq([Rect.new(0, 0, 3, 5), Rect.new(4, 0, 6, 5)])
  end

  it "takes the gaps off before it works out a percentage" do
    row = Row.new(gap: 1)
    2.times { row.add(pane, size: 50.percent) }
    expect(columns(row, 21)).to eq([{0, 10}, {11, 10}])
  end

  it "keeps a percentage above its minimum" do
    row = Row.new
    row.add(pane, size: 25.percent, min: 16)
    row.add(pane)
    expect(columns(row, 100)).to eq([{0, 25}, {25, 75}])
    expect(columns(row, 40)).to eq([{0, 16}, {16, 24}])
  end

  it "gives a child that fits the width it would like" do
    row = Row.new(gap: 1)
    row.add(Button.new("OK"), size: :fit)
    row.add(Label.new("漢字"), size: :fit)
    row.add(pane)
    expect(columns(row, 20)).to eq([{0, 6}, {7, 4}, {12, 8}])
  end

  it "lets a child fill when it is to fit but has no wish" do
    row = Row.new
    row.add(pane, size: 4)
    row.add(List.new(["one", "two"]), size: :fit)
    expect(columns(row, 10)).to eq([{0, 4}, {4, 6}])
  end

  it "places the others anew when a child that fits would like another width" do
    label = Label.new("ab")
    row = Row.new
    row.add(label, size: :fit)
    row.add(pane)
    expect(columns(row, 10)).to eq([{0, 2}, {2, 8}])
    label.text = "abcde"
    row.update_layout
    expect(row.children.map(&.bounds.width)).to eq([5, 5])
  end

  it "wraps a label that would like more than there is" do
    row = Row.new
    row.add(Label.new("one two three", wrap: true), size: :fit)
    expect(row.height_for(8)).to eq(2)
    expect(shown(row, 8, 2)).to eq(["one two ", "three   "])
  end

  it "is as high as the highest child, at the widths they get" do
    row = Row.new(gap: 1)
    row.add(Label.new("a"), size: 3)
    row.add(Label.new("one two three", wrap: true))
    expect(row.height_for(12)).to eq(2)
    expect(row.height_for(9)).to eq(3)
  end

  it "would like the width of all its children" do
    row = Row.new(gap: 2)
    row.add(Label.new("abc"), size: :fit)
    row.add(pane, size: 4)
    expect(row.width).to eq(9)
    row.add(pane)
    expect(row.width).to be_nil
  end
end

Spectator.describe Column do
  it "gives what is left to the child that fills, between those that do not" do
    column = Column.new
    column.add(pane, size: 1)
    column.add(pane)
    column.add(Label.new("one\ntwo"), size: :fit)
    expect(rows(column, 10)).to eq([{0, 1}, {1, 7}, {8, 2}])
  end

  it "serves its children in order when there is not room for all" do
    column = Column.new
    column.add(pane, size: 2)
    column.add(pane, min: 3)
    column.add(pane, size: 2)
    expect(rows(column, 6)).to eq([{0, 2}, {2, 3}, {5, 1}])
    expect(rows(column, 4)).to eq([{0, 2}, {2, 2}, {4, 0}])
    expect(rows(column, 0)).to eq([{0, 0}, {0, 0}, {0, 0}])
  end

  it "meets a minimum above the equal share before the others divide the rest" do
    column = Column.new
    column.add(pane)
    column.add(pane, min: 6)
    column.add(pane)
    expect(rows(column, 10)).to eq([{0, 2}, {2, 6}, {8, 2}])
    expect(rows(column, 24)).to eq([{0, 8}, {8, 8}, {16, 8}])
  end

  it "makes room as a prompt grows" do
    prompt = TextArea.new("one")
    column = Column.new
    column.add(Label.new("top"))
    column.add(ScrollView.new(prompt, max_height: 2), size: :fit)
    expect(rows(column, 6)).to eq([{0, 5}, {5, 1}])
    prompt.text = "one\ntwo\nthree"
    column.update_layout
    expect(column.children.map(&.bounds.height)).to eq([4, 2])
  end

  it "would like the rows that its children need" do
    column = Column.new(gap: 1)
    column.add(Label.new("one two", wrap: true), size: :fit)
    column.add(pane, size: 4)
    expect(column.height_for(10)).to eq(6)
    expect(column.height_for(4)).to eq(7)
  end

  it "would like enough for every child that fills, though they get equal shares" do
    column = Column.new
    column.add(Label.new("one\ntwo\nthree"))
    column.add(Label.new("one"))
    expect(column.height_for(10)).to eq(6)
    expect(shown(column, 5, 6)).to eq(["one  ", "two  ", "three", "one  ", "     ", "     "])
  end

  it "has no wish when a child has none, unless that has a minimum" do
    column = Column.new
    column.add(Label.new("one"), size: :fit)
    expect(column.height_for(10)).to eq(1)
    list = List.new(["a"])
    column.add(list)
    expect(column.height_for(10)).to be_nil
    column.remove(list)
    column.add(list, min: 3)
    expect(column.height_for(10)).to eq(4)
  end

  it "scrolls" do
    column = Column.new
    3.times { |index| column.add(Label.new("line #{index}"), size: :fit) }
    expect(shown(ScrollView.new(column), 8, 2).first).to start_with("line 0")
    expect(column.height_for(7)).to eq(3)
  end

  it "holds rows that hold columns" do
    inner = Column.new
    inner.add(Label.new("a"), size: 1)
    inner.add(Label.new("b"), size: 1)
    row = Row.new(gap: 1)
    row.add(Label.new("left"), size: :fit)
    row.add(inner)
    screen = Column.new
    screen.add(Label.new("top"), size: 1)
    screen.add(row)
    screen.add(Label.new("end"), size: 1)
    expect(shown(screen, 7, 4)).to eq(["top    ", "left a ", "     b ", "end    "])
  end
end

Spectator.describe Stack do
  it "lays out anew when its gap changes" do
    row = Row.new
    2.times { row.add(pane) }
    expect(columns(row, 9)).to eq([{0, 5}, {5, 4}])
    row.gap = 1
    expect(row.children.map(&.bounds.x)).to eq([0, 5])
    expect(row.children.map(&.bounds.width)).to eq([4, 4])
  end

  it "leaves a dialog where it is, on top of the others" do
    column = Column.new(gap: 1)
    column.add(pane, size: 1)
    column.add(pane)
    before = rows(column, 9)
    column.add(Dialog(Bool).new("Sure?", Rect.new(1, 2, 8, 4), pane) { })
    expect(rows(column, 9)).to eq(before + [{2, 4}])
  end

  it "forgets the size of a child that is removed" do
    row = Row.new
    child = pane
    row.add(child, size: 2)
    row.remove(child)
    row.add(child)
    expect(columns(row, 9)).to eq([{0, 9}])
  end

  it "leaves a view in another group alone" do
    child = pane
    Row.new.add(child, size: 2)
    row = Row.new
    expect { row.add(child, size: 3) }.to raise_error(ArgumentError, /already in a group/)
    expect(row.children).to be_empty
  end

  it "fills with a child added as to any other group" do
    row = Row.new
    row.add(pane, Rect.new(3, 3, 3, 3))
    expect(columns(row, 9)).to eq([{0, 9}])
  end
end

Spectator.describe Percent do
  it "is a share, rounded down" do
    expect(33.percent.of(10)).to eq(3)
    expect(100.percent.of(Int32::MAX)).to eq(Int32::MAX)
  end

  it "is from 0 to 100" do
    expect { 101.percent }.to raise_error(ArgumentError, "Not from 0 to 100 percent: 101")
    expect { -1.percent }.to raise_error(ArgumentError, "Not from 0 to 100 percent: -1")
  end
end
