require "../../spec_helper"
require "../../../src/termify/vision"

private alias Glyph = Termify::Vision::Glyph

private def glyphs(text : String) : Array(Char)
  chars = [] of Char
  Glyph.each(text) { |glyph| chars << glyph.char }
  chars
end

Spectator.describe Termify::Vision::Glyph do
  describe ".width_of" do
    it "is 1 for ASCII, Latin letters and spacing marks" do
      expect(['a', 'é', '\u0903', '\u00AD'].map { |char| Glyph.width_of(char) }).to eq([1, 1, 1, 1])
    end

    it "is 2 for wide and fullwidth characters, including unassigned CJK" do
      expect(['漢', '😀', 'Ａ', '\u3000', '\u3400'].map { |char| Glyph.width_of(char) }).to eq([2, 2, 2, 2, 2])
    end

    it "is 0 for combining and format characters" do
      expect(['\u0301', '\u20DD', '\u200D'].map { |char| Glyph.width_of(char) }).to eq([0, 0, 0])
    end

    it "is right at the first and last code point of a range" do
      expect([Glyph.width_of('\u10FF'), Glyph.width_of('\u1100'), Glyph.width_of('\u115F'), Glyph.width_of('\u1160')])
        .to eq([1, 2, 2, 1])
    end
  end

  describe ".each" do
    it "yields one glyph per character" do
      expect(glyphs("a漢b")).to eq(['a', '漢', 'b'])
    end

    it "folds a letter and its combining accent into one glyph" do
      expect(glyphs("e\u0301x")).to eq(['é', 'x'])
    end

    it "keeps the first code point of a cluster with no composed form" do
      expect(glyphs("q\u0301x")).to eq(['q', 'x'])
    end

    it "keeps the first emoji of a ZWJ sequence" do
      expect(glyphs("\u{1F468}\u200D\u{1F469}!")).to eq(['\u{1F468}', '!'])
    end

    it "skips control characters" do
      expect(glyphs("a\e\tb\u007F\u009Bc")).to eq(['a', 'b', 'c'])
    end

    it "keeps icons, soft hyphens and code points that are not assigned yet" do
      expect(glyphs("\u{E0B0}\u{F0001}\u00AD\u0378")).to eq(['\u{E0B0}', '\u{F0001}', '\u00AD', '\u0378'])
    end

    it "skips marks that change the direction of text" do
      expect(glyphs("a\u202Eb")).to eq(['a', 'b'])
    end

    it "skips a cluster that would occupy no column" do
      expect(glyphs("\u0301ab")).to eq(['a', 'b'])
    end

    it "yields nothing for empty text" do
      expect(glyphs("")).to be_empty
    end
  end
end
