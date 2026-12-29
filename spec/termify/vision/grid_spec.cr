require "../../spec_helper"
require "../../../src/termify/vision"

private alias Column = Termify::Vision::Column
private alias Dialog = Termify::Vision::Dialog
private alias EventRouter = Termify::Vision::EventRouter
private alias Grid = Termify::Vision::Grid
private alias Key = Termify::Vision::Key
private alias Label = Termify::Vision::Label
private alias List = Termify::Vision::List
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias TextArea = Termify::Vision::TextArea
private alias TextField = Termify::Vision::TextField
private alias View = Termify::Vision::View

private def drawn(view : View, width : Int32, height : Int32) : Array(String)
  view.bounds = Rect.new(0, 0, width, height)
  view.update_layout
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface))
  surface.to_s.lines
end

private def label(text : String, wrap : Bool = false) : Label
  Label.new(text, wrap: wrap)
end

Spectator.describe Grid do
  it "lines up its columns, as wide as the widest view in them" do
    grid = Grid.new(:fit, :fill, gap: 1)
    grid.add_row(label("Name"), label("Ada"))
    grid.add_row(label("Birthday"), label("10 December"))
    expect(drawn(grid, 20, 2)).to eq(["Name     Ada        ", "Birthday 10 December"])
  end

  it "takes sizes for its columns as a row does" do
    grid = Grid.new(3, 50.percent, :fill, gap: 1)
    grid.add_row(label("a"), label("b"), label("c"))
    grid.bounds = Rect.new(0, 0, 22, 1)
    grid.update_layout
    expect(grid.children.map { |child| {child.bounds.x, child.bounds.width} }).to eq([{0, 3}, {4, 10}, {15, 7}])
  end

  it "makes each row as high as the highest view in it" do
    grid = Grid.new(:fit, :fill, gap: 1, row_gap: 1)
    grid.add_row(label("Note"), label("one two three", wrap: true))
    grid.add_row(label("Name"), label("Ada"))
    expect(grid.height_for(13)).to eq(4)
    expect(drawn(grid, 13, 4)).to eq(["Note one two ", "     three   ", "             ", "Name Ada     "])
  end

  it "leaves a place empty for nil, and where there are too few views" do
    grid = Grid.new(:fit, :fit, gap: 1)
    grid.add_row(label("aa"), label("bb"))
    grid.add_row(nil, label("cc"))
    grid.add_row(label("dd"))
    expect(drawn(grid, 5, 3)).to eq(["aa bb", "   cc", "dd   "])
  end

  it "gives a row the height it is given, or what is left" do
    grid = Grid.new(:fit, :fill)
    list = List.new(["one"])
    grid.add_row(label("a"), label("b"), size: 2)
    grid.add_row(list)
    grid.add_row(label("c"))
    grid.bounds = Rect.new(0, 0, 9, 9)
    grid.update_layout
    expect({list.bounds.y, list.bounds.height}).to eq({2, 6})
    expect(grid.height_for(9)).to be_nil
  end

  it "says how wide it would like to be, if every column has a wish" do
    grid = Grid.new(:fit, :fit, gap: 2)
    grid.add_row(label("abc"), TextField.new)
    expect(grid.width).to be_nil
    grid.add_row(label("a"), label("de"))
    expect(grid.width).to eq(7)
  end

  it "gives no room to a column that fits when nothing is in it" do
    grid = Grid.new(:fit, :fill)
    grid.add_row(nil, label("abc"))
    expect(drawn(grid, 5, 1)).to eq(["abc  "])
  end

  describe "when something changes" do
    let(name) { label("Name") }
    let(grid) { Grid.new(:fit, :fill, gap: 1) }

    before_each do
      grid.add_row(name, label("Ada"))
      grid.add_row(label("Port"), label("80"))
      drawn(grid, 12, 2)
    end

    it "makes a column wider for a longer label" do
      name.text = "Surname"
      expect(drawn(grid, 12, 2)).to eq(["Surname Ada ", "Port    80  "])
    end

    it "moves the rows beneath a field that grows" do
      area = TextArea.new("x")
      form = Grid.new(:fit, :fill, gap: 1)
      form.add_row(label("a"), area)
      form.add_row(label("b"))
      expect(drawn(form, 4, 3).map(&.[0])).to eq(['a', 'b', ' '])
      area.text = "x\ny"
      expect(drawn(form, 4, 3).map(&.[0])).to eq(['a', ' ', 'b'])
    end

    it "keeps the place of one hidden view, and closes up a row that is all hidden" do
      name.visible = false
      expect(drawn(grid, 9, 2)).to eq(["     Ada ", "Port 80  "])
      grid.children[1].visible = false
      expect(drawn(grid, 9, 2)).to eq(["Port 80  ", "         "])
      expect(grid.height_for(9)).to eq(1)
    end

    it "drops a row with the last view in it" do
      ada = grid.children[1]
      grid.remove(name)
      expect(drawn(grid, 9, 2)).to eq(["     Ada ", "Port 80  "])
      grid.remove(ada)
      expect(drawn(grid, 9, 2)).to eq(["Port 80  ", "         "])
      grid.add_row(name, ada)
      expect(drawn(grid, 9, 2)).to eq(["Port 80  ", "Name Ada "])
    end
  end

  it "goes along each row with Tab" do
    fields = Array.new(4) { TextField.new }
    grid = Grid.new(:fill, :fill)
    grid.add_row(fields[0], fields[1])
    grid.add_row(fields[2], fields[3])
    router = EventRouter.new(grid)
    order = Array.new(4) do
      focused = fields.index(&.focused?)
      router.route(Key.new(Key::Name::Tab))
      focused
    end
    expect(order).to eq([0, 1, 2, 3])
  end

  it "scrolls" do
    grid = Grid.new(:fit, :fill, gap: 1)
    3.times { |index| grid.add_row(label("Row #{index}"), TextField.new) }
    view = ScrollView.new(grid)
    drawn(view, 12, 2)
    grid.children.last.focus
    expect(drawn(view, 12, 2).map(&.[0, 5])).to eq(["Row 1", "Row 2"])
  end

  it "leaves a dialog where it is" do
    grid = Grid.new(:fit)
    grid.add_row(label("a"))
    dialog = Dialog(Bool).new("Sure?", Rect.new(1, 2, 8, 4), label("b")) { }
    grid.add(dialog)
    drawn(grid, 12, 6)
    expect(dialog.bounds).to eq(Rect.new(1, 2, 8, 4))
    expect(grid.height_for(12)).to eq(1)
  end

  it "refuses what it has no place for, and adds none of it" do
    grid = Grid.new(:fit, :fit)
    taken = label("taken")
    Column.new.add(taken)
    expect { grid.add_row(label("a"), label("b"), label("c")) }.to raise_error(ArgumentError, /3 views for 2 columns/)
    expect { grid.add_row(label("a"), taken) }.to raise_error(ArgumentError, /already in a group/)
    expect(grid.children).to be_empty
  end
end
