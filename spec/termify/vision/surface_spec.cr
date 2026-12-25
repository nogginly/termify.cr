require "../../spec_helper"
require "../../../src/termify/vision"

private alias Cell = Termify::Vision::Cell
private alias Glyph = Termify::Vision::Glyph
private alias Rect = Termify::Vision::Rect
private alias Style = Termify::Vision::Style
private alias Surface = Termify::Vision::Surface

# Occupancy of every cell, one line per row: `.` Narrow, `L` Lead, `c`
# Continuation. Asserting the whole map checks the invariant, not one cell.
private def occupancy(surface : Surface) : String
  (0...surface.height).join('\n') do |row|
    (0...surface.width).join do |column|
      cell = surface[column, row]
      cell.lead? ? 'L' : cell.continuation? ? 'c' : '.'
    end
  end
end

private def put(surface : Surface, x : Int32, char : Char, style : Style = Style::DEFAULT, clip : Rect = surface.bounds)
  surface.put_glyph(x, 0, Glyph.new(char), style, clip)
end

Spectator.describe Termify::Vision::Surface do
  let(red) { Style.new(bg: Colorize::ColorANSI::Red) }

  it "starts blank" do
    surface = Surface.new(3, 2)
    expect({surface.to_s, occupancy(surface)}).to eq({"   \n   ", "...\n..."})
  end

  it "stores a negative size as zero" do
    expect(Surface.new(-1, 4).bounds.empty?).to be_true
  end

  it "writes a narrow glyph in one cell" do
    surface = Surface.new(3, 1)
    put(surface, 1, 'a', red)
    expect({surface.to_s, surface[1, 0]}).to eq({" a ", Cell.new(Glyph.new('a'), red)})
  end

  it "writes a wide glyph as a Lead and a Continuation in the same style" do
    surface = Surface.new(3, 1)
    put(surface, 0, '漢', red)
    expect({surface.to_s, occupancy(surface), surface[1, 0].style}).to eq({"漢 ", "Lc.", red})
  end

  describe "orphan repair" do
    it "blanks the right half when the left half is overwritten" do
      surface = Surface.new(3, 1)
      put(surface, 0, '漢')
      put(surface, 0, 'a')
      expect({surface.to_s, occupancy(surface)}).to eq({"a  ", "..."})
    end

    it "blanks the left half when the right half is overwritten" do
      surface = Surface.new(3, 1)
      put(surface, 0, '漢')
      put(surface, 1, 'a')
      expect({surface.to_s, occupancy(surface)}).to eq({" a ", "..."})
    end

    it "blanks both neighbours when a wide glyph lands across two others" do
      surface = Surface.new(4, 1)
      put(surface, 0, '漢')
      put(surface, 2, '字')
      put(surface, 1, '中')
      expect({surface.to_s, occupancy(surface)}).to eq({" 中 ", ".Lc."})
    end

    it "replaces a wide glyph written over itself" do
      surface = Surface.new(3, 1)
      put(surface, 0, '漢')
      put(surface, 0, '字')
      expect({surface.to_s, occupancy(surface)}).to eq({"字 ", "Lc."})
    end

    it "keeps the style of the half it blanks" do
      surface = Surface.new(3, 1)
      put(surface, 0, '漢', red)
      put(surface, 0, 'a')
      expect(surface[1, 0]).to eq(Cell.blank(red))
    end

    it "repairs a half that lies outside the clip" do
      surface = Surface.new(3, 1)
      put(surface, 0, '漢')
      put(surface, 1, 'a', clip: Rect.new(1, 0, 2, 1))
      expect({surface.to_s, occupancy(surface)}).to eq({" a ", "..."})
    end
  end

  describe "clipping" do
    it "writes nothing outside the clip" do
      surface = Surface.new(3, 1)
      put(surface, 2, 'a', clip: Rect.new(0, 0, 2, 1))
      expect(surface.to_s).to eq("   ")
    end

    it "writes a blank for a wide glyph that straddles the clip's edge" do
      surface = Surface.new(4, 1)
      put(surface, 0, 'x')
      put(surface, 1, '漢', red, Rect.new(0, 0, 2, 1))
      expect({surface.to_s, occupancy(surface), surface[1, 0]}).to eq({"x   ", "....", Cell.blank(red)})
    end

    it "writes a blank for a wide glyph in the last column" do
      surface = Surface.new(3, 1)
      put(surface, 2, '漢')
      expect({surface.to_s, occupancy(surface)}).to eq({"   ", "..."})
    end

    it "writes a blank for a wide glyph that straddles the clip's left edge" do
      dotted = Surface.new(4, 1)
      4.times { |column| put(dotted, column, '.') }
      put(dotted, 1, '漢', clip: Rect.new(2, 0, 2, 1))
      expect(dotted.to_s).to eq(".. .")
    end

    it "writes nothing outside the surface, without raising" do
      surface = Surface.new(2, 1)
      [-1, 2].each { |column| put(surface, column, 'a') }
      surface.put_glyph(0, 1, Glyph.new('a'))
      expect(surface.to_s).to eq("  ")
    end
  end

  it "writes an icon from the private use areas" do
    surface = Surface.new(2, 1)
    surface.put_glyph(0, 0, Glyph.new('\u{E0B0}'))
    expect(surface.to_s).to eq("\u{E0B0} ")
  end

  it "writes nothing for a control character or a zero-width glyph" do
    surface = Surface.new(2, 1)
    put(surface, 0, '\e')
    put(surface, 1, '\u0301')
    expect(surface.to_s).to eq("  ")
  end

  it "blanks every cell on resize" do
    surface = Surface.new(2, 1)
    put(surface, 0, '漢')
    surface.resize(3, 2)
    expect({surface.bounds, surface.to_s}).to eq({Rect.new(0, 0, 3, 2), "   \n   "})
  end

  it "raises when reading outside the surface" do
    expect { Surface.new(2, 2)[2, 0] }.to raise_error(IndexError)
  end
end
