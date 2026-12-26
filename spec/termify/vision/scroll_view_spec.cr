require "../../spec_helper"
require "../../../src/termify/vision"

private alias Button = Termify::Vision::Button
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Label = Termify::Vision::Label
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias View = Termify::Vision::View

private TAB  = Key.new(Key::Name::Tab)
private DOWN = Key.new(Key::Name::Down)

private def wheel(button : Mouse::Button, y : Int32 = 0) : Mouse
  Mouse.new(Mouse::Action::Scroll, button, 0, y)
end

# Places its children one beneath another, each as high as it likes, or three rows.
private class Column < Group
  def layout : Nil
    row = 0
    children.each do |child|
      height = child.height_for(bounds.width) || 3
      child.bounds = Rect.new(0, row, bounds.width, height)
      row += height
    end
  end

  def height_for(width : Int32) : Int32?
    children.sum { |child| child.height_for(width) || 3 }
  end
end

# Counts how often it is measured and which rows it is asked to draw.
private class Probe < View
  getter measured = 0
  getter visible = Rect.new(0, 0, 0, 0)

  def height_for(width : Int32) : Int32?
    @measured += 1
    100
  end

  def draw(painter : Painter) : Nil
    @visible = painter.visible
  end
end

Spectator.describe Termify::Vision::ScrollView do
  let(text) { Label.new((1..9).join('\n') { |number| "n#{number}" }) }
  let(view) { ScrollView.new(text) }
  let(root) { Group.new }
  let(router) { EventRouter.new(root) }
  let(surface) { Surface.new(4, 4) }

  before_each { put(view) }

  # Make *scroller* fill the root, which is four by four.
  def put(scroller : View) : Nil
    root.children.each { |child| root.remove(child) }
    root.bounds = Rect.new(0, 0, 4, 4)
    root.add(scroller, root.bounds)
  end

  def show : String
    root.update_layout
    painter = Painter.new(surface)
    painter.fill
    root.draw(painter)
    surface.to_s
  end

  # The text of each row, without the bar.
  def rows : Array(String)
    show.lines.map(&.[0, 3].rstrip)
  end

  def press(*keys : Key::Name) : Array(Bool)
    show
    keys.map { |name| router.route(Key.new(name)) }.to_a
  end

  describe "drawing" do
    it "shows the first rows, and a bar" do
      expect(show).to eq("n1 █\nn2 │\nn3 │\nn4 │")
    end

    it "has no bar when everything fits, and keeps its column" do
      text.text = "abcd\nb"
      expect(show).to eq("abc \nb   \n    \n    ")
    end

    it "wraps text to what the bar leaves" do
      text.text = "ab cd"
      text.wrap = true
      expect(rows).to eq(["ab", "cd", "", ""])
    end

    it "tells its content which rows show" do
      probe = Probe.new
      scroller = ScrollView.new(probe)
      put(scroller)
      show
      scroller.scroll_to(50)
      show
      expect(probe.visible).to eq(Rect.new(0, 50, 3, 4))
    end

    it "draws nothing in no space" do
      root.bounds = Rect.new(0, 0, 4, 4)
      view.bounds = Rect.new(0, 0, 0, 0)
      expect(show).to eq("    \n    \n    \n    ")
    end
  end

  describe "scrolling" do
    it "answers keys and the wheel" do
      seen = {Key::Name::Down, Key::Name::PageDown, Key::Name::Up, Key::Name::End, Key::Name::Home}.map do |name|
        press(name)
        view.scroll
      end
      router.route(wheel(Mouse::Button::WheelDown))
      expect({seen, view.scroll}).to eq({ {1, 4, 3, 5, 0}, 3 })
    end

    it "leaves them alone at the ends, for a view around it" do
      at_top = press(Key::Name::Up, Key::Name::PageUp, Key::Name::Home) + [router.route(wheel(Mouse::Button::WheelUp))]
      view.scroll_to_end
      at_end = press(Key::Name::Down, Key::Name::End) + [router.route(wheel(Mouse::Button::WheelDown))]
      expect({at_top.uniq!, at_end.uniq!}).to eq({[false], [false]})
    end

    it "keeps to the content when that shrinks" do
      show
      view.scroll_to_end
      text.text = "a\nb\nc\nd\ne"
      expect({rows, view.scroll}).to eq({["b", "c", "d", "e"], 1})
    end

    it "can have the focus only when there is something to scroll" do
      show
      scrolls = view.focused?
      text.text = "a"
      show
      expect({scrolls, view.focused?}).to eq({true, false})
    end
  end

  describe "its height" do
    it "is that of the content, between the limits" do
      view.min_height = 3
      view.max_height = 5
      heights = ["a", "a\nb\nc\nd", "a\nb\nc\nd\ne\nf"].map do |lines|
        text.text = lines
        view.height_for(4)
      end
      expect(heights).to eq([3, 4, 5])
    end

    it "is measured for one width, and once a frame when nothing changes" do
      probe = Probe.new
      put(ScrollView.new(probe))
      show
      before = probe.measured
      10.times { root.update_layout }
      # Once for the view's own height, and once for the content's.
      expect(probe.measured - before).to eq(20)
    end
  end

  describe "following the end" do
    let(view) { ScrollView.new(text, follow: true) }

    before_each { show }

    it "stays at the end as text arrives" do
      text.text += "\nn10"
      expect(rows).to eq(["n7", "n8", "n9", "n10"])
    end

    it "stays with the reader who has scrolled up, until they return" do
      router.route(wheel(Mouse::Button::WheelUp))
      text.text += "\nn10"
      reading = rows
      router.route(wheel(Mouse::Button::WheelDown))
      router.route(wheel(Mouse::Button::WheelDown))
      text.text += "\nn11"
      expect({reading, rows}).to eq({["n3", "n4", "n5", "n6"], ["n8", "n9", "n10", "n11"]})
    end

    it "keeps the last rows in view when it is made lower, or the rows being read" do
      view.bounds = Rect.new(0, 0, 4, 2)
      at_end = rows.first(2)
      view.scroll_to(3)
      view.bounds = Rect.new(0, 0, 4, 1)
      expect({at_end, rows.first(1)}).to eq({["n8", "n9"], ["n4"]})
    end
  end

  describe "the focus" do
    let(fields) { (1..8).map { |number| TextField.new("f#{number}") } }
    let(form) { Column.new.tap { |column| fields.each { |field| column.add(field) } } }

    before_each do
      put(ScrollView.new(form))
      show
    end

    it "is brought into sight, scrolling no more than it must" do
      5.times { router.route(TAB) }
      down = rows
      4.times { router.route(Key.new(Key::Name::Tab, Termify::Vision::Modifiers::Shift)) }
      expect({down, rows}).to eq({["f3", "f4", "f5", "f6"], ["f2", "f3", "f4", "f5"]})
    end

    it "can be scrolled away from, until the next key typed there" do
      2.times { router.route(wheel(Mouse::Button::WheelDown)) }
      away = {rows, rows, root.focused_cursor}
      router.route(Key.new('!'))
      expect({away, rows}).to eq({ {["f5", "f6", "f7", "f8"], ["f5", "f6", "f7", "f8"], nil}, ["1!", "f2", "f3", "f4"] })
    end

    it "is left alone when text that grows above it moves it" do
      above = Label.new("-")
      column = Column.new
      column.add(above)
      column.add(fields.first.tap { form.remove(fields.first) })
      10.times { column.add(Label.new("+")) }
      put(ScrollView.new(column))
      show
      2.times { router.route(wheel(Mouse::Button::WheelDown)) }
      above.text = "-\n-"
      expect({rows, fields.first.focused?}).to eq({["+", "+", "+", "+"], true})
    end

    it "stays on the selected row of a list that is higher than the view" do
      list = Termify::Vision::List.new((1..9).to_a)
      column = Column.new
      5.times { column.add(Label.new("-")) }
      column.add(list)
      put(ScrollView.new(column))
      show
      top = rows
      2.times { router.route(DOWN) }
      expect({top.map(&.[0]), rows.map(&.[0])}).to eq({['-', '-', '-', '1'], ['-', '1', '2', '3']})
    end

    it "leaves a view that shows in part where it is" do
      list = Termify::Vision::List.new((1..9).to_a)
      column = Column.new
      column.add(Button.new("a"))
      2.times { column.add(Label.new("-")) }
      column.add(list)
      put(ScrollView.new(column))
      show
      router.route(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, 0, 3))
      expect({rows.last[0], list.focused?, list.selected}).to eq({'1', true, 1})
    end
  end

  it "takes the wheel over once a list within has nowhere further to go" do
    list = Termify::Vision::List.new((1..5).to_a)
    column = Column.new
    column.add(list)
    column.add(Label.new((1..9).join('\n') { |number| "n#{number}" }))
    scroller = ScrollView.new(column)
    put(scroller)
    show
    seen = (1..3).map do
      router.route(wheel(Mouse::Button::WheelDown))
      {show.lines.first[0], scroller.scroll}
    end
    expect(seen).to eq([{'3', 0}, {'n', 3}, {'n', 6}])
  end
end
