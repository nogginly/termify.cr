require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Color = Colorize::ColorANSI
private alias Look = Termify::Vision::Look

Spectator.describe Termify::Vision::Look do
  it "sets nothing unless told to" do
    look = Look.new
    expect({look.fg, look.bg, look.bold, look.dim, look.italic, look.underline,
            look.reverse, look.strikethrough, look.border})
      .to eq({nil, nil, nil, nil, nil, nil, nil, nil, nil})
  end

  it "takes colours as symbols, strings or values" do
    named = Look.new(fg: :light_blue, bg: "#ff8000")
    expect({named.fg, named.bg}).to eq({Color::LightBlue, Colorize::ColorRGB.new(255, 128, 0)})
    expect(Look.new(fg: :blue)).to eq(Look.new(fg: Color::Blue))
    expect(Look.new(fg: "DeepSkyBlue1").fg).to eq(Termify::ANSI::Color256::DeepSkyBlue1)
  end

  it "refuses a name that is no colour" do
    expect { Look.new(bg: :gren) }.to raise_error(ArgumentError, "Unknown color: gren")
  end

  describe "#merge" do
    it "takes what the other sets, on or off, and keeps the rest" do
      merged = Look.new(fg: Color::Red, bold: true, dim: true).merge(Look.new(bg: Color::Blue, bold: false))
      expect(merged).to eq(Look.new(fg: Color::Red, bg: Color::Blue, bold: false, dim: true))
    end

    it "covers every property" do
      full = Look.new(fg: Color::Red, bg: Color::Blue, bold: true, dim: false, italic: true, underline: false,
        reverse: true, strikethrough: false, border: Termify::Vision::Painter::Border::Heavy)
      expect({Look.new.merge(full), full.merge(Look.new)}).to eq({full, full})
    end
  end

  describe "#apply" do
    it "turns on what is on, turns off what is off, and leaves the rest" do
      look = Look.new(bold: true, italic: false)
      expect(look.apply(Attr::Italic | Attr::Underline)).to eq(Attr::Bold | Attr::Underline)
    end

    it "knows every attribute except reverse" do
      all = Look.new(bold: true, dim: true, italic: true, underline: true, reverse: true, strikethrough: true)
      none = Look.new(bold: false, dim: false, italic: false, underline: false, reverse: false, strikethrough: false)
      expect({all.apply(Attr::None), none.apply(Attr::All)}).to eq({Attr::All & ~Attr::Reverse, Attr::Reverse})
    end
  end
end
