require "../../spec_helper"
require "../../../src/termify/vision"

private alias Group = Termify::Vision::Group
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface
private alias View = Termify::Vision::View

# Fills itself with one character.
private class Tile < View
  getter? focusable : Bool

  def initialize(@char : Char = '#', @focusable = true)
  end

  def draw(painter : Painter) : Nil
    painter.fill(char: @char)
  end
end

# Splits its width between its children, and counts how often it had to.
private class Columns < Group
  getter layouts = 0

  def layout : Nil
    @layouts += 1
    width = bounds.width // children.size
    children.each_with_index { |child, index| child.bounds = Rect.new(index * width, 0, width, bounds.height) }
  end
end

private def dump(view : View, width : Int32, height : Int32) : String
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface).within(view.bounds))
  surface.to_s
end

Spectator.describe Termify::Vision::Group do
  describe "drawing" do
    it "draws children in the order added, never outside itself" do
      group = Group.new
      group.bounds = Rect.new(1, 0, 6, 2)
      group.add(Tile.new('a'), Rect.new(-1, 0, 4, 1))
      group.add(Tile.new('b'), Rect.new(2, 0, 9, 9))
      expect(dump(group, 8, 3)).to eq(" aabbbb \n   bbbb \n        ")
    end

    it "lays children out when its size changes, not when it moves" do
      columns = Columns.new
      columns.add(Tile.new('a'))
      columns.add(Tile.new('b'))
      columns.bounds = Rect.new(0, 0, 4, 1)
      columns.bounds = Rect.new(2, 0, 4, 1)
      expect({dump(columns, 6, 1), columns.layouts}).to eq({"  aabb", 1})
    end
  end

  describe "#add" do
    it "refuses a view that is already in a group" do
      tile = Tile.new
      Group.new.add(tile)
      expect { Group.new.add(tile) }.to raise_error(ArgumentError)
    end
  end

  describe "#origin" do
    it "adds up every group's position" do
      outer = Group.new
      inner = Group.new
      tile = Tile.new
      outer.add(inner, Rect.new(5, 3, 10, 10))
      inner.add(tile, Rect.new(-2, 1, 4, 4))
      expect(tile.origin).to eq({3, 4})
    end
  end

  describe "focus" do
    it "goes to the first view that can have it when none has been chosen" do
      group = Group.new
      label = group.add(Tile.new(focusable: false))
      tile = group.add(Tile.new)
      expect({label.focused?, tile.focused?}).to eq({false, true})
    end

    it "is one view, and each group remembers its own" do
      root = Group.new
      left = Group.new
      right = Group.new
      root.add(left)
      root.add(right)
      first, second = Tile.new, Tile.new
      left.add(first)
      left.add(second)
      other = Tile.new
      right.add(other)

      second.focus
      other.focus
      away = {first.focused?, second.focused?, other.focused?}
      left.focus
      expect({away, {first.focused?, second.focused?, other.focused?}})
        .to eq({ {false, false, true}, {false, true, false} })
    end

    it "is refused by a view that cannot have it" do
      group = Group.new
      label = group.add(Tile.new(focusable: false))
      tile = group.add(Tile.new)
      expect({label.focus, tile.focused?}).to eq({false, true})
    end

    it "passes to a neighbour when the focused view is removed" do
      group = Group.new
      first, second, third = Tile.new, Tile.new, Tile.new
      {first, second, third}.each { |tile| group.add(tile) }

      second.focus
      group.remove(second)
      above = third.focused?
      group.remove(third)
      expect({above, first.focused?, second.parent}).to eq({true, true, nil})
    end
  end
end
