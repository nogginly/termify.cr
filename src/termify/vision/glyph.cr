module Termify::Vision
  # One unit of text in a cell: a single code point and the number of columns
  # it occupies (0, 1 or 2), from `WidthTable`.
  #
  # All text enters the grid through `Glyph.each`, which decides where one glyph
  # ends and the next begins.
  struct Glyph
    getter char : Char

    def initialize(@char : Char)
    end

    SPACE = new(' ')

    def width : Int32
      Glyph.width_of(char)
    end

    # Columns occupied by *char*: 0 for marks and format characters, 2 for East
    # Asian wide and fullwidth characters, otherwise 1.
    def self.width_of(char : Char) : Int32
      code = char.ord
      return 0 if covered?(WidthTable::ZERO, code)
      return 2 if covered?(WidthTable::WIDE, code)
      1
    end

    # Yield the glyphs of *text* in order, one per user-perceived character.
    #
    # The text is normalised to NFC first, which folds a letter and its
    # combining accent into one code point where Unicode has one. Each grapheme
    # cluster then contributes its first code point only, since a cell holds one.
    # Control characters and clusters that would occupy no column are skipped,
    # so every glyph yielded has width 1 or 2.
    def self.each(text : String, & : Glyph ->) : Nil
      text.unicode_normalize.each_grapheme do |grapheme|
        char = grapheme.to_s[0]
        next if char.control?
        glyph = Glyph.new(char)
        yield glyph unless glyph.width.zero?
      end
    end

    # True when *code* falls inside one of *ranges*, which are sorted and
    # disjoint.
    private def self.covered?(ranges : Array(Range(Int32, Int32)), code : Int32) : Bool
      index = ranges.bsearch_index { |range| range.end >= code }
      index ? ranges[index].includes?(code) : false
    end
  end
end
