require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Look = Termify::Vision::Look

Spectator.describe Termify::Vision::Look do
  it "sets nothing unless told to" do
    look = Look.new
    expect({look.fg, look.bg, look.bold, look.dim, look.italic, look.underline,
            look.reverse, look.strikethrough, look.border})
      .to eq({nil, nil, nil, nil, nil, nil, nil, nil, nil})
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
