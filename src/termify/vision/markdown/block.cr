require "./highlighter"
require "./inline"
require "./line"

module Termify::Vision
  class MarkdownView < View
    Theme.register("markdown-heading", Look.new(bold: true))
    Theme.register("markdown-heading-1", Look.new(underline: true), like: "markdown-heading")
    Theme.register("markdown-heading-2", like: "markdown-heading")
    Theme.register("markdown-heading-3", like: "markdown-heading")
    Theme.register("markdown-rule", Look.new(dim: true), symbols: {line: "─"})
    Theme.register("markdown-marker", symbols: {first: "*", second: "+", third: "-"})
    Theme.register("markdown-quote")
    Theme.register("markdown-quote-bar", Look.new(dim: true), symbols: {bar: "│"})
    Theme.register("markdown-code")
    Theme.register("markdown-code-language", Look.new(dim: true))
    Theme.register("markdown-button", pointed: Look.new(bold: true), copied: Look.new(bold: true),
      focused: Look.new(reverse: true))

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

      # Whether there is something to press in this: a button, or with *links* a link.
      def targets?(links : Bool) : Bool
        false
      end

      # What the button copies.
      def copied : String
        ""
      end

      # The row above a block that can be copied: *title*, and the button at the right end of
      # *width* columns.
      protected def title(title : Array(Segment), width : Int32, rows : Int32) : Line
        left = Line.new(title).first(Math.max(width - Copy::WIDTH - 1, 0))
        space = Segment.new(" " * Math.max(width - Copy::WIDTH - left.width, 0))
        Line.new(left.segments + [space, Copy.new(self, rows).segment])
      end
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

      def targets?(links : Bool) : Bool
        entries.any?(&.block.targets?(links))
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

      # Its markup, which is looked at once all of its lines have come.
      private getter segments : Array(Segment) do
        Inline.segments(@source.rstrip.gsub('\t', TAB), @looks)
      end

      def initialize(line : String, @looks : Array(String) = [] of String)
        @source = line.lstrip
      end

      def targets?(links : Bool) : Bool
        links && segments.any?(&.target)
      end

      def add(line : String) : Nil
        broken = HARD_BREAK.matches?(@source)
        @source = @source.sub(HARD_BREAK, "").rstrip + (broken ? '\n' : ' ') + line.lstrip
      end

      protected def lay_out(width : Int32) : Array(Line)
        Line.wrap(segments, width)
      end
    end

    # :nodoc:
    # Text that is shown as it was written, such as a tag.
    class Verbatim < Block
      def initialize(@source : Array(String), @looks : Array(String) = [] of String)
      end

      protected def lay_out(width : Int32) : Array(Line)
        @source.flat_map { |line| Line.wrap([Segment.new(line.gsub('\t', TAB), @looks)], width) }
      end
    end

    # :nodoc:
    class Rule < Block
      protected def lay_out(width : Int32) : Array(Line)
        [Line.new([Segment.symbol("markdown-rule", "line", width)])]
      end
    end

    # :nodoc:
    # An item of a list, *left* columns in, with everything that belongs to it.
    class Item < Block
      getter body = Flow.new

      # The *marker* is its number or bullet.
      def initialize(@marker : Segment, @left : Int32)
      end

      def targets?(links : Bool) : Bool
        body.targets?(links)
      end

      # Where the text begins.
      def indent : Int32
        @left + @marker.text.size + 1
      end

      protected def lay_out(width : Int32) : Array(Line)
        lines = body.lines(width - indent)
        lines = [Line::BLANK] if lines.empty?
        lines.map_with_index do |line, index|
          next line.after(Segment.new(" " * indent)) if index > 0
          line.after(Segment.new(" " * @left), @marker, Segment.new(" "))
        end
      end
    end

    # :nodoc:
    class Quote < Block
      # The bar, and a space.
      private MARGIN = 2

      getter body = Flow.new

      def targets?(links : Bool) : Bool
        body.targets?(links)
      end

      protected def lay_out(width : Int32) : Array(Line)
        body.lines(width - MARGIN).map do |line|
          line = Line.new(line.segments.map { |segment| segment.copy_with(looks: ["markdown-quote"] + segment.looks) })
          line.after(Segment.symbol("markdown-quote-bar", "bar"), Segment.new(" "))
        end
      end
    end

    # :nodoc:
    # Source code, below its language. A line that is too long goes on in the next row.
    class Code < Block
      private MARGIN = 1

      # What to call code that does not say what it is.
      private UNNAMED = "text"

      # As written, without the fences.
      getter source = [] of String

      def initialize(@language : String)
      end

      def targets?(links : Bool) : Bool
        true
      end

      def copied : String
        source.join('\n')
      end

      protected def lay_out(width : Int32) : Array(Line)
        room = Math.max(width - 2 * MARGIN, 1)
        lines = Highlighter.highlight(source.map(&.gsub('\t', TAB)), @language).flat_map { |line| Line.wrap(line, room) }
        name = Segment.new(@language.presence || UNNAMED, ["markdown-code-language"])
        lines.unshift(title([name], room, lines.size + 1))
        lines.map { |line| line.after(Segment.new("", ["markdown-code"], fills: true), Segment.new(" " * MARGIN)) }
      end
    end
  end
end
