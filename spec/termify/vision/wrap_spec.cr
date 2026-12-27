require "../../spec_helper"
require "../../../src/termify/vision"

private alias Glyph = Termify::Vision::Glyph
private alias Wrap = Termify::Vision::Wrap

Spectator.describe Termify::Vision::Wrap do
  it "breaks after a space, and drops the spaces there" do
    expect(Wrap.rows("the quick  brown fox", 10)).to eq(["the quick", "brown fox"])
  end

  it "lets a word end exactly at the edge" do
    expect(Wrap.rows("abc def ghi", 7)).to eq(["abc def", "ghi"])
    expect(Wrap.rows("abc def ", 7)).to eq(["abc def"])
  end

  it "breaks a word that is longer than a row" do
    expect(Wrap.rows("a abcdefgh b", 3)).to eq(["a", "abc", "def", "gh", "b"])
  end

  it "keeps lines, empty ones, and spaces at the start of a line" do
    expect(Wrap.rows("one\n\n  two three", 6)).to eq(["one", "", "  two", "three"])
    expect(Wrap.rows("   abcdef", 5)).to eq(["   ab", "cdef"])
  end

  it "has no rows for no text" do
    expect(Wrap.rows("", 5)).to eq([] of String)
  end

  it "breaks on either side of a wide character, never through it" do
    expect(Wrap.rows("漢字漢字", 5)).to eq(["漢字", "漢字"])
    expect(Wrap.rows("ab漢cd", 4)).to eq(["ab漢", "cd"])
    expect(Wrap.rows("abc漢", 4)).to eq(["abc", "漢"])
  end

  it "keeps accents and combined emoji whole" do
    expect(Wrap.rows("e\u0301e\u0301e\u0301", 2)).to eq(["e\u0301e\u0301", "e\u0301"])
    expect(Wrap.rows("a👨‍👩‍👧b", 3)).to eq(["a👨‍👩‍👧", "b"])
  end

  it "puts one character on a row when none fits" do
    expect(Wrap.rows("a漢", 1)).to eq(["a", "漢"])
    expect(Wrap.rows("ab", 0)).to eq(["a", "b"])
  end

  describe ".starts" do
    it "has a place for every character, and a row wherever a cursor can be" do
      expect(Wrap.starts("the quick  brown fox", 10)).to eq([0, 11])
      expect(Wrap.starts("one\n\ntwo\n", 10)).to eq([0, 4, 5, 9])
      expect(Wrap.starts("", 10)).to eq([0])
    end

    it "counts code points, and breaks where the rows do" do
      expect(Wrap.starts("e\u0301e\u0301e\u0301", 2)).to eq([0, 4])
      expect(Wrap.starts("ab漢cd\nx", 4)).to eq([0, 3, 6])
    end
  end

  # Compares the two ways of measuring, and checks what must hold for any text.
  it "fits every row, loses nothing but spaces, and treats plain text like any other" do
    text = "Lorem ipsum  dolor sit amet, consectetur adipiscing\n   elit  sed do eiusmod incididunt"
    (1..40).each do |width|
      plain = Wrap.rows(text, width)
      expect(plain.max_of { |row| Glyph.width_of(row) }).to be <= width
      expect(plain.join.delete(' ')).to eq(text.delete(" \n"))
      # A mark that takes no column makes a line go through the clusters.
      marked = text.each_line.join('\n') { |line| "#{line}\u200B" }
      expect(Wrap.rows(marked, width).map(&.delete('\u200B'))).to eq(plain)
    end
  end
end
