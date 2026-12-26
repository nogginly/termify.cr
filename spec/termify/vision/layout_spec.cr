require "../../spec_helper"
require "../../../src/termify/vision"

private alias Group = Termify::Vision::Group
private alias Label = Termify::Vision::Label
private alias Memo = Termify::Vision::Memo
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface

# Places its children one beneath another, each as high as it likes.
private class Stack < Group
  getter layouts = 0

  def layout : Nil
    @layouts += 1
    row = 0
    children.each do |child|
      height = child.height_for(bounds.width) || 1
      child.bounds = Rect.new(0, row, bounds.width, height)
      row += height
    end
  end

  def height_for(width : Int32) : Int32?
    children.sum { |child| child.height_for(width) || 1 }
  end
end

Spectator.describe "Layout by height" do
  let(stack) { Stack.new }
  let(text) { Label.new("one two three", wrap: true) }
  let(last) { Label.new("end") }

  before_each do
    stack.add(text)
    stack.add(last)
    stack.bounds = Rect.new(0, 0, 8, 6)
    stack.update_layout
  end

  # What the stack shows, without the empty rows at the bottom.
  def show : Array(String)
    stack.update_layout
    surface = Surface.new(stack.bounds.width, 6)
    stack.draw(Painter.new(surface))
    surface.to_s.lines.map(&.rstrip).reverse.skip_while(&.empty?).reverse!
  end

  it "places a view that wraps" do
    expect(show).to eq(["one two", "three", "end"])
  end

  it "follows a change of text, with nothing told" do
    text.text = "one two three four five"
    expect(show).to eq(["one two", "three", "four", "five", "end"])
    text.text = "one"
    expect(show).to eq(["one", "end"])
  end

  it "follows a change of width" do
    stack.bounds = Rect.new(0, 0, 20, 6)
    expect(show).to eq(["one two three", "end"])
  end

  it "follows children that come and go" do
    more = Label.new("more")
    stack.add(more)
    added = show
    stack.remove(text)
    expect({added, show}).to eq({["one two", "three", "end", "more"], ["end", "more"]})
  end

  it "reaches a group within a group" do
    outer = Stack.new
    below = Label.new("below")
    outer.add(stack)
    outer.add(below)
    outer.bounds = Rect.new(0, 0, 8, 9)
    outer.update_layout
    text.text = "one two three four"
    outer.update_layout
    expect({stack.bounds.height, below.bounds.y, last.bounds.y}).to eq({4, 4, 3})
  end

  it "lays out nothing while nothing changes" do
    before = stack.layouts
    3.times { stack.update_layout }
    text.text = "two one three" # another text, as high as the last
    stack.update_layout
    expect(stack.layouts).to eq(before)
  end
end

Spectator.describe Termify::Vision::Memo do
  it "works out an answer once for as long as the key is equal" do
    memo = Memo({String, Int32}, Int32).new
    worked = 0
    answers = [{"a", 1}, {"a", 1}, {"a", 2}, {"a", 1}].map do |key|
      memo.get(key) { worked += 1 }
    end
    expect(answers).to eq([1, 1, 2, 3])
  end

  it "remembers nil as an answer" do
    memo = Memo(Int32, Int32?).new
    worked = 0
    2.times do
      memo.get(1) do
        worked += 1
        nil
      end
    end
    expect(worked).to eq(1)
  end
end
