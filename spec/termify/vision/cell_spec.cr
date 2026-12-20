require "../../spec_helper"
require "../../../src/termify/vision"

private alias Cell = Termify::Vision::Cell
private alias Glyph = Termify::Vision::Glyph
private alias Style = Termify::Vision::Style

Spectator.describe Termify::Vision::Cell do
  it "is Narrow for a glyph of width 1" do
    expect(Cell.new(Glyph.new('a')).occupancy).to eq(Cell::Occupancy::Narrow)
  end

  it "is a Lead for a glyph of width 2" do
    expect(Cell.new(Glyph.new('漢')).occupancy).to eq(Cell::Occupancy::Lead)
  end

  it "is blank as a narrow space in the given style" do
    style = Style.new(bg: Colorize::ColorANSI::Blue)
    expect(Cell.blank(style)).to eq(Cell.new(Glyph::SPACE, style, Cell::Occupancy::Narrow))
  end

  it "tells a continuation from a cell of width zero" do
    cell = Cell.continuation
    expect({cell.continuation?, cell.lead?, cell.narrow?}).to eq({true, false, false})
  end

  it "compares glyph, style and occupancy" do
    expect(Cell.blank).not_to eq(Cell.continuation)
    expect(Cell.blank).not_to eq(Cell.blank(Style.new(attrs: Style::Attr::Bold)))
  end
end
