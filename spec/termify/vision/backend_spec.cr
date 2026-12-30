require "../../spec_helper"
require "../../../src/termify/vision"

private alias Backend = Termify::Vision::Backend
private alias Painter = Termify::Vision::Painter
private alias Span = Termify::Vision::Span
private alias Style = Termify::Vision::Style
private alias Surface = Termify::Vision::Surface

# An IO that records each write and counts flushes.
private class RecordingIO < IO
  getter writes = [] of String
  getter flushes = 0

  def read(slice : Bytes) : Int32
    0
  end

  def write(slice : Bytes) : Nil
    @writes << String.new(slice)
  end

  def flush : Nil
    @flushes += 1
  end
end

# The bytes of one frame drawing *spans* of *surface*.
private def frame(surface : Surface, *spans : Span, synchronized : Bool = false) : String
  io = IO::Memory.new
  backend = Backend.new(io, synchronized)
  backend.begin_frame
  spans.each { |span| backend.draw(surface, span) }
  backend.end_frame
  io.to_s
end

Spectator.describe Termify::Vision::Backend do
  let(surface) do
    Surface.new(8, 2).tap { |grid| Painter.new(grid).text(0, 0, "ab漢cd") }
  end

  it "moves to the span, sets the style and writes its glyphs" do
    expect(frame(surface, Span.new(0, 0, 2))).to eq("\e[H\e[0mab")
  end

  it "uses 1-based coordinates for the cursor" do
    expect(frame(surface, Span.new(4, 0, 1))).to eq("\e[1;5H\e[0mc")
  end

  it "does not move the cursor when a span starts where the last one ended" do
    expect(frame(surface, Span.new(0, 0, 1), Span.new(1, 0, 1))).to eq("\e[H\e[0mab")
  end

  it "moves the cursor across a gap" do
    expect(frame(surface, Span.new(0, 0, 1), Span.new(5, 0, 1))).to eq("\e[H\e[0ma\e[1;6Hd")
  end

  it "ends a link with the frame, and gives the parts of one on two rows the same id" do
    link = Style.new(link: "http://a")
    grid = Surface.new(2, 2)
    Painter.new(grid).text(1, 0, "x", link)
    Painter.new(grid).text(0, 1, "y", link)
    sent = frame(grid, Span.new(1, 0, 1), Span.new(0, 1, 1))
    id = sent[/id=\w+/]
    expect(sent).to eq("\e[1;2H\e]8;#{id};http://a\e\\\e[0mx\e[2;1Hy\e]8;;\e\\")
  end

  it "writes a wide glyph once and moves past both of its columns" do
    expect(frame(surface, Span.new(2, 0, 2), Span.new(4, 0, 1))).to eq("\e[1;3H\e[0m漢c")
  end

  it "changes style only where it changes" do
    Painter.new(surface).text(1, 1, "xy", Style.new(attrs: Style::Attr::Bold))
    expect(frame(surface, Span.new(0, 1, 4))).to eq("\e[2;1H\e[0m \e[1mxy\e[22m ")
  end

  it "wraps the frame in synchronized output when asked" do
    expect(frame(surface, Span.new(0, 0, 1), synchronized: true)).to eq("\e[?2026h\e[H\e[0ma\e[?2026l")
  end

  it "reduces RGB to the palette when told the terminal lacks truecolor" do
    Painter.new(surface).text(0, 1, "z", Style.new(fg: Colorize::ColorRGB.new(255, 0, 0)))
    io = IO::Memory.new
    backend = Backend.new(io, truecolor: false)
    backend.begin_frame
    backend.draw(surface, Span.new(0, 1, 1))
    backend.end_frame
    expect(io.to_s).to eq("\e[2;1H\e[0;38;5;196mz")
  end

  it "writes and flushes once per frame" do
    io = RecordingIO.new
    backend = Backend.new(io)
    backend.begin_frame
    [0, 2, 5].each { |column| backend.draw(surface, Span.new(column, 0, 1)) }
    backend.end_frame
    expect({io.writes.size, io.flushes, backend.last_frame_size}).to eq({1, 1, io.writes.first.bytesize})
  end

  it "forgets cursor and style between frames" do
    io = IO::Memory.new
    backend = Backend.new(io)
    2.times do
      backend.begin_frame
      backend.draw(surface, Span.new(0, 0, 1))
      backend.end_frame
    end
    expect(io.to_s).to eq("\e[H\e[0ma" * 2)
  end
end
