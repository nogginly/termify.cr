module Termify::Vision
  class MarkdownView < View
    # Text with the theme's sections that say how it looks, each laid over the one before. When
    # it fills, it has no text: the rest of its row then has that look, up to the edge. With
    # a *copy* it is a button. With a *symbol* its text is that symbol, once or more, as it is by
    # default: what is drawn is that of the theme, from the last of the sections.
    record Segment, text : String, looks : Array(String) = [] of String, fills : Bool = false,
      copy : Copy? = nil, symbol : String? = nil do
      # Symbol *name* of *section*, *times* over.
      def self.symbol(section : String, name : String, times : Int32 = 1) : Segment
        new(Theme::DEFAULT.symbol(section, name) * times, [section], symbol: name)
      end

      def text(theme : Theme) : String
        return text unless name = symbol

        drawn = theme.symbol(looks.last, name)
        drawn * (Glyph.width_of(text) // Glyph.width_of(drawn))
      end
    end

    # :nodoc:
    # A button that copies *block*, which takes up *rows* from the one with the button on.
    record Copy, block : Block, rows : Int32 do
      # As wide as the longer of what it says, so that nothing moves.
      WIDTH = 10

      def segment : Segment
        Segment.new(" " * WIDTH, copy: self)
      end
    end

    # :nodoc:
    # How a button looks at the moment.
    record ButtonState, focused : Bool = false, pointed : Bool = false, copied : Bool = false do
      def text : String
        (copied ? "[ Copied ]" : "[ Copy ]").rjust(Copy::WIDTH)
      end
    end

    # :nodoc:
    # One row of a block.
    record Line, segments : Array(Segment) = [] of Segment do
      BLANK = new

      def text : String
        segments.join(&.text)
      end

      def width : Int32
        segments.sum { |segment| Glyph.width_of(segment.text) }
      end

      # As much of this line as there is room for in *columns*.
      def first(columns : Int32) : Line
        shown = segments.map do |segment|
          text = String.build do |io|
            segment.text.each_grapheme do |grapheme|
              cluster = grapheme.to_s
              columns -= Glyph.width_of(cluster)
              io << cluster if columns >= 0
            end
          end
          segment.copy_with(text: text)
        end
        Line.new(shown)
      end

      # This line with *segments* before it.
      def after(*segments : Segment) : Line
        Line.new(segments.to_a + self.segments)
      end

      # The button on this line, and its column.
      def button : {Int32, Copy}?
        x = 0
        segments.each do |segment|
          return {x, segment.copy.as(Copy)} if segment.copy
          x += Glyph.width_of(segment.text)
        end
      end

      # The *button* says how one on this line looks.
      def draw(painter : Painter, y : Int32, button : ButtonState = ButtonState.new) : Nil
        ground = painter.base
        x = 0
        segments.each do |segment|
          style = segment.looks.reduce(ground) { |under, look| painter.theme.over(look, under) }
          if segment.fills
            ground = style
            painter.fill(Rect.new(x, y, painter.bounds.width - x, 1), ground)
          elsif segment.copy
            x = painter.text(x, y, button.text, painter.theme.over("markdown-button", style, pointed: button.pointed, copied: button.copied, focused: button.focused))
          else
            x = painter.text(x, y, segment.text(painter.theme), style)
          end
        end
      end

      # Breaks *segments* into rows of at most *width* columns, as `Wrap` breaks their text.
      def self.wrap(segments : Array(Segment), width : Int32) : Array(Line)
        chars = segments.flat_map(&.text.chars)
        starts = Wrap.starts(chars.join, width)
        starts.map_with_index do |start, index|
          past = starts[index + 1]? || chars.size
          while past > start && chars[past - 1].in?(' ', '\n')
            past -= 1
          end
          new(slice(segments, start, past))
        end
      end

      # The part of *segments* from the character *first* up to *past*.
      private def self.slice(segments : Array(Segment), first : Int32, past : Int32) : Array(Segment)
        offset = 0
        segments.compact_map do |segment|
          from = Math.max(first - offset, 0)
          to = Math.min(past - offset, segment.text.size)
          offset += segment.text.size
          Segment.new(segment.text[from...to], segment.looks) if from < to
        end
      end
    end
  end
end
