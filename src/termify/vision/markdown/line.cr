require "./target"

module Termify::Vision
  class MarkdownView < View
    # Text with the theme's sections that say how it looks, each laid over the one before. When
    # it fills, it has no text: the rest of its row then has that look, up to the edge. With
    # a *target* it can be pressed. With a *symbol* its text is that symbol, once or more, as it is by
    # default: what is drawn is that of the theme, from the last of the sections.
    record Segment, text : String, looks : Array(String) = [] of String, fills : Bool = false,
      target : Target? = nil, symbol : String? = nil do
      # Symbol *name* of *section*, *times* over.
      def self.symbol(section : String, name : String, times : Int32 = 1) : Segment
        new(Theme::DEFAULT.symbol(section, name) * times, [section], symbol: name)
      end

      def text(theme : Theme) : String
        return text unless name = symbol

        drawn = theme.symbol(looks.last, name)
        drawn * (Glyph.width_of(text) // Glyph.width_of(drawn))
      end

      # Returns the column after it. The *state* is that of its target.
      def draw(painter : Painter, x : Int32, y : Int32, style : Style, state : TargetState?) : Int32
        theme = painter.theme
        case target = self.target
        in Copy
          state ||= TargetState.new
          style = theme.over("markdown-button", style, pointed: state.pointed, copied: state.copied, focused: state.focused)
          painter.text(x, y, (state.copied ? "[ Copied ]" : "[ Copy ]").rjust(Copy::WIDTH), style)
        in Link
          state ||= TargetState.new
          style = theme.over("markdown-link", style, pointed: state.pointed, focused: state.focused)
          painter.text(x, y, text, style.copy_with(link: target.for_terminal))
        in Target, Nil
          painter.text(x, y, text(theme), style)
        end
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

      # Yield each part of this line that has a target, with its column and width.
      def each_target(& : Target, Int32, Int32 ->) : Nil
        x = 0
        segments.each do |segment|
          width = Glyph.width_of(segment.text)
          segment.target.try { |target| yield target, x, width }
          x += width
        end
      end

      # The block says how a target looks.
      def draw(painter : Painter, y : Int32, & : Target -> TargetState) : Nil
        ground = painter.base
        x = 0
        segments.each do |segment|
          state = segment.target.try { |target| yield target }
          style = segment.looks.reduce(ground) { |under, look| painter.theme.over(look, under) }
          if segment.fills
            ground = style
            painter.fill(Rect.new(x, y, painter.bounds.width - x, 1), ground)
          else
            x = segment.draw(painter, x, y, style, state)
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
          segment.copy_with(text: segment.text[from...to]) if from < to
        end
      end
    end
  end
end
