require "./highlighter"
require "./inline"
require "./line"

module Termify::Vision
  class MarkdownView < View
    Theme.register("markdown-heading", Look.new(bold: true))
    Theme.register("markdown-heading-1", Look.new(underline: true), like: "markdown-heading")
    Theme.register("markdown-heading-2", like: "markdown-heading")
    Theme.register("markdown-heading-3", like: "markdown-heading")
    Theme.register("markdown-rule", Look.new(dim: true))
    Theme.register("markdown-marker")
    Theme.register("markdown-quote")
    Theme.register("markdown-quote-bar", Look.new(dim: true))
    Theme.register("markdown-code")
    Theme.register("markdown-code-language", Look.new(dim: true))

    # :nodoc:
    # A part of the text that is laid out by itself. It is not a view: the `MarkdownView` places
    # and draws the rows that it gives.
    abstract class Block
      # What a tab in the source becomes, since the terminal's tab stops are not where the
      # block begins.
      TAB = "    "

      @lines = Memo(Int32, Array(Line)).new

      # The rows in *width* columns.
      def lines(width : Int32) : Array(Line)
        @lines.get(width) { lay_out(Math.max(width, 1)) }
      end

      protected abstract def lay_out(width : Int32) : Array(Line)
    end

    # :nodoc:
    # Blocks one beneath another.
    class Flow
      # A *close* block follows the one before with no empty row between them.
      record Entry, block : Block, close : Bool

      getter entries = [] of Entry

      def add(block : Block, *, close : Bool = false) : Nil
        entries << Entry.new(block, close)
      end

      def last? : Block?
        entries.last?.try(&.block)
      end

      def lines(width : Int32) : Array(Line)
        lines = [] of Line
        entries.each do |entry|
          lines << Line::BLANK unless entry.close || lines.empty?
          lines.concat(entry.block.lines(width))
        end
        lines
      end
    end

    # :nodoc:
    # The lines of a paragraph are joined, and broken again where the row is full.
    class Paragraph < Block
      # Two spaces or a backslash at the end of a line keep the break after it.
      private HARD_BREAK = /(?: {2,}|\\)\z/

      @source : String

      def initialize(line : String, @looks : Array(String) = [] of String)
        @source = line.lstrip
      end

      def add(line : String) : Nil
        broken = HARD_BREAK.matches?(@source)
        @source = @source.sub(HARD_BREAK, "").rstrip + (broken ? '\n' : ' ') + line.lstrip
      end

      protected def lay_out(width : Int32) : Array(Line)
        text = @source.rstrip.gsub('\t', TAB)
        Line.wrap(Inline.segments(text, @looks), width)
      end
    end

    # :nodoc:
    # Text that is shown as it was written, such as a tag.
    class Verbatim < Block
      def initialize(@source : Array(String), @looks : Array(String) = [] of String)
      end

      def <<(line : String) : Nil
        @source << line
      end

      protected def lay_out(width : Int32) : Array(Line)
        @source.flat_map { |line| Line.wrap([Segment.new(line.gsub('\t', TAB), @looks)], width) }
      end
    end

    # :nodoc:
    class Rule < Block
      protected def lay_out(width : Int32) : Array(Line)
        [Line.new([Segment.new("─" * width, ["markdown-rule"])])]
      end
    end

    # :nodoc:
    # An item of a list, *left* columns in, with everything that belongs to it.
    class Item < Block
      getter body = Flow.new

      def initialize(@marker : String, @left : Int32)
      end

      # Where the text begins.
      def indent : Int32
        @left + @marker.size
      end

      protected def lay_out(width : Int32) : Array(Line)
        lines = body.lines(width - indent)
        lines = [Line::BLANK] if lines.empty?
        lines.map_with_index do |line, index|
          next line.after(Segment.new(" " * indent)) if index > 0
          line.after(Segment.new(" " * @left), Segment.new(@marker, ["markdown-marker"]))
        end
      end
    end

    # :nodoc:
    class Quote < Block
      private BAR = "│ "

      getter body = Flow.new

      protected def lay_out(width : Int32) : Array(Line)
        body.lines(width - BAR.size).map do |line|
          line = Line.new(line.segments.map { |segment| segment.copy_with(looks: ["markdown-quote"] + segment.looks) })
          line.after(Segment.new(BAR, ["markdown-quote-bar"]))
        end
      end
    end

    # :nodoc:
    # Source code. A line that is too long goes on in the next row.
    class Code < Block
      private MARGIN = 1

      # As written, without the fences.
      getter source = [] of String

      def initialize(@language : String)
      end

      protected def lay_out(width : Int32) : Array(Line)
        lines = Highlighter.highlight(source.map(&.gsub('\t', TAB)), @language)
        lines.unshift([Segment.new(@language, ["markdown-code-language"])]) unless @language.empty?
        lines.flat_map do |line|
          Line.wrap(line, Math.max(width - 2 * MARGIN, 1)).map do |row|
            row.after(Segment.new("", ["markdown-code"], fills: true), Segment.new(" " * MARGIN))
          end
        end
      end
    end
  end
end
