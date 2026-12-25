require "../../spec_helper"
require "../../../src/termify/vision"

private alias Backend = Termify::Vision::Backend
private alias Painter = Termify::Vision::Painter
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

# The bytes of the next frame of *surface*.
private def present(surface : Surface) : String
  io = IO::Memory.new
  surface.present(Backend.new(io))
  io.to_s
end

Spectator.describe "Termify::Vision::Surface#present" do
  let(surface) { Surface.new(6, 2) }
  let(painter) { Painter.new(surface) }

  it "sends every cell in the first frame" do
    expect(present(surface)).to eq("\e[H\e[0m      \e[2;1H      ")
  end

  it "writes nothing at all, not even a flush, when nothing changed" do
    present(surface)
    io = RecordingIO.new
    expect({surface.present(Backend.new(io)), io.writes, io.flushes}).to eq({false, [] of String, 0})
  end

  it "sends only the cell that changed" do
    present(surface)
    painter.text(2, 1, "x")
    expect(present(surface)).to eq("\e[2;3H\e[0mx")
  end

  it "sends adjacent changes as one span" do
    present(surface)
    painter.text(1, 0, "xyz")
    expect(present(surface)).to eq("\e[1;2H\e[0mxyz")
  end

  it "ends a span at an unchanged cell, even between two identical changes" do
    present(surface)
    painter.text(1, 0, "x")
    painter.text(3, 0, "x")
    expect(present(surface)).to eq("\e[1;2H\e[0mx\e[1;4Hx")
  end

  it "sends a wide glyph whole" do
    present(surface)
    painter.text(2, 0, "漢")
    expect(present(surface)).to eq("\e[1;3H\e[0m漢")
  end

  it "sends the blank left behind when half of a wide glyph is overwritten" do
    painter.text(2, 0, "漢")
    present(surface)
    painter.text(3, 0, "x")
    expect(present(surface)).to eq("\e[1;3H\e[0m x")
  end

  it "sends every cell again after #full_repaint!" do
    first = present(surface)
    surface.full_repaint!
    expect(present(surface)).to eq(first)
  end

  it "sends every cell again after #resize" do
    present(surface)
    surface.resize(3, 1)
    expect(present(surface)).to eq("\e[H\e[0m   ")
  end

  describe "the cursor" do
    let(io) { IO::Memory.new }
    let(backend) { Backend.new(io) }

    # The bytes of the next frame, on a terminal that remembers the last.
    def frame : String
      io.clear
      surface.present(backend)
      io.to_s
    end

    it "is hidden while cells are drawn, and shown where it belongs after them" do
      frame
      surface.cursor = {3, 1}
      painter.text(0, 0, "a")
      expect(frame).to eq("\e[H\e[0ma\e[2;4H\e[?25h")
      painter.text(0, 0, "b")
      expect(frame).to eq("\e[?25l\e[H\e[0mb\e[2;4H\e[?25h")
    end

    it "is moved or hidden with nothing else sent, and left alone when nothing changed" do
      frame
      surface.cursor = {3, 1}
      expect(frame).to eq("\e[2;4H\e[?25h")
      surface.cursor = {4, 1}
      expect({frame, frame}).to eq({"\e[2;5H", ""})
      surface.cursor = nil
      expect({frame, frame}).to eq({"\e[?25l", ""})
    end

    it "is hidden outside the surface" do
      frame
      surface.cursor = {6, 0}
      expect(frame).to eq("")
    end
  end
end
