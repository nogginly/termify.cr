require "../../spec_helper"
require "../../../src/termify/vision"

private alias Rect = Termify::Vision::Rect

Spectator.describe Termify::Vision::Rect do
  it "has exclusive right and bottom edges" do
    rect = Rect.new(2, 3, 4, 5)
    expect({rect.right, rect.bottom}).to eq({6, 8})
  end

  it "stores a negative size as zero" do
    rect = Rect.new(1, 1, -3, -2)
    expect({rect.width, rect.height, rect.empty?}).to eq({0, 0, true})
  end

  it "contains its first cell and not the cell at its right or bottom edge" do
    rect = Rect.new(2, 3, 4, 5)
    expect([rect.contains?(2, 3), rect.contains?(5, 7), rect.contains?(6, 3), rect.contains?(2, 8)])
      .to eq([true, true, false, false])
  end

  it "contains nothing when empty" do
    expect(Rect.new(0, 0, 0, 5).contains?(0, 0)).to be_false
  end

  describe "#intersect" do
    it "returns the overlap" do
      expect(Rect.new(0, 0, 10, 10).intersect(Rect.new(5, 3, 10, 4))).to eq(Rect.new(5, 3, 5, 4))
    end

    it "is empty for rectangles that only touch" do
      expect(Rect.new(0, 0, 5, 5).intersect(Rect.new(5, 0, 5, 5)).empty?).to be_true
    end

    it "is empty for rectangles that do not overlap" do
      expect(Rect.new(0, 0, 2, 2).intersect(Rect.new(10, 10, 2, 2)).empty?).to be_true
    end
  end
end
