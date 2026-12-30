require "./block"

module Termify::Vision
  class MarkdownView < View
    Theme.register("markdown-table-header", Look.new(bold: true))
    Theme.register("markdown-table-rule", Look.new(dim: true), symbols: {line: "─", cut: ">"})

    # :nodoc:
    # A table, below a row with only its button. It has a line beneath its header and none between its columns.
    #
    # Each column is as wide as its text if there is room for that. If not, the text of the
    # wider columns wraps, down to the longest word in each. A table that is still too wide is
    # cut off at the right, with a mark in the last column to say so.
    class Table < Block
      private GAP = 2

      # A longer word is broken, or one URL could take all the room.
      private LONGEST_WORD = 16

      private LINE_BREAK = /\A<br\s*\/?>\z/i

      # The rows as they were written, with the one that says how to align, but without the
      # indent of a list.
      getter source = [] of String

      @rows = [] of Array(Array(Segment))
      @alignments = [] of Markdown::ColumnAlignment

      def targets?(links : Bool) : Bool
        !@rows.empty?
      end

      def copied : String
        source.join('\n')
      end

      # The first row is the header.
      def add_row(cells : Array(String), line : String) : Nil
        source << line.strip
        looks = @rows.empty? ? ["markdown-table-header"] : [] of String
        @rows << cells.map { |cell| segments(cell, looks) }
      end

      def align(@alignments : Array(Markdown::ColumnAlignment), line : String) : Nil
        source << line.strip
      end

      # A cell has only one line in the source, so a tag is how it is broken.
      private def segments(cell : String, looks : Array(String)) : Array(Segment)
        Inline.segments(cell.gsub('\t', TAB), looks).map do |segment|
          LINE_BREAK.matches?(segment.text) ? Segment.new("\n") : segment
        end
      end

      protected def lay_out(width : Int32) : Array(Line)
        # Two delimiter rows after one another are a table with no rows. Show what was written.
        return source.flat_map { |line| Line.wrap([Segment.new(line)], width) } if @rows.empty?

        widths = widths(width)
        total = widths.sum + GAP * (widths.size - 1)
        rows = @rows.map { |row| lay_out(row, widths) }
        # Where a cell takes several rows of the screen, a gap shows where the next one begins.
        apart = rows.skip(1).any? { |row| row.size > 1 }

        lines = [] of Line
        rows.each_with_index do |row, index|
          lines << Line::BLANK if apart && index > 1
          lines.concat(row)
          lines << Line.new([Segment.symbol("markdown-table-rule", "line", total)]) if index.zero?
        end
        lines.map! { |line| cut(line, width) } if total > width
        lines.unshift(title([] of Segment, total.clamp(Copy::WIDTH, Math.max(width, Copy::WIDTH)), lines.size + 1))
      end

      private def lay_out(row : Array(Array(Segment)), widths : Array(Int32)) : Array(Line)
        cells = widths.map_with_index { |width, column| Line.wrap(row[column]? || [] of Segment, width) }
        Array.new(cells.max_of(&.size)) do |index|
          segments = [] of Segment
          cells.each_with_index do |lines, column|
            segments << Segment.new(" " * GAP) if column > 0
            segments.concat(aligned(lines[index]? || Line::BLANK, column, widths[column]))
          end
          Line.new(segments)
        end
      end

      private def aligned(line : Line, column : Int32, width : Int32) : Array(Segment)
        free = Math.max(width - line.width, 0)
        left = case @alignments[column]?
               when .nil?, .left? then 0
               when .right?       then free
               else                    free // 2
               end
        [Segment.new(" " * left)] + line.segments + [Segment.new(" " * (free - left))]
      end

      # The widths of the columns in *room*, or the least there can be if that is more. Those
      # with a wider text share the room that the others leave: `level` is the most that any
      # of them may have.
      private def widths(room : Int32) : Array(Int32)
        # A row may be only a mark so far, with no cell in it.
        count = Math.max(@rows.max_of(&.size), 1)
        columns = Array.new(count) { |column| @rows.map { |row| Line.new(row[column]? || [] of Segment).text } }
        whole = columns.map { |texts| Math.max(texts.max_of { |text| widest(text.split('\n')) }, 1) }
        least = columns.map_with_index do |texts, column|
          Math.min(texts.max_of { |text| widest(text.split) }.clamp(1, LONGEST_WORD), whole[column])
        end
        room -= GAP * (columns.size - 1)
        above = (1..whole.max).bsearch { |level| at(level, least, whole).sum > room } || whole.max + 1
        widths = at(above - 1, least, whole)
        spread(widths, whole, room - widths.sum)
      end

      private def at(level : Int32, least : Array(Int32), whole : Array(Int32)) : Array(Int32)
        whole.zip(least).map { |most, few| level.clamp(few, most) }
      end

      # Gives *left* cells, which are too few for all, to the first columns that want more.
      private def spread(widths : Array(Int32), whole : Array(Int32), left : Int32) : Array(Int32)
        widths.map_with_index do |width, column|
          next width unless left > 0 && width < whole[column]
          left -= 1
          width + 1
        end
      end

      private def widest(texts : Array(String)) : Int32
        texts.max_of? { |text| Glyph.width_of(text) } || 0
      end

      private def cut(line : Line, width : Int32) : Line
        shown = line.first(width - 1)
        rest = " " * (width - 1 - shown.width)
        Line.new(shown.segments + [Segment.new(rest), Segment.symbol("markdown-table-rule", "cut")])
      end
    end
  end
end
