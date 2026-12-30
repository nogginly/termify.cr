require "./block"
require "./table"

module Termify::Vision
  class MarkdownView < View
    # :nodoc:
    # Keeps the blocks that a parser finds.
    class Document
      include Markdown::BlockSink

      # The symbol for each depth, and again from the first.
      private BULLETS = {"first", "second", "third"}

      getter flow : Flow

      # The paragraph that the next line would belong to.
      @paragraph : Paragraph? = nil

      # The last item of the list that is open, and where the text begins at each depth.
      @item : Item? = nil
      @indents = [] of Int32

      # Whether an empty line in the list comes before what is next in it.
      @gap = false

      @code : Code? = nil
      @table : Table? = nil

      def initialize(@flow : Flow = Flow.new)
      end

      def heading(level : Int32, text : String, indent : Int32) : Nil
        section = level <= 3 ? "markdown-heading-#{level}" : "markdown-heading"
        place(Paragraph.new(text, [section]), indent)
      end

      def paragraph(line : String, indent : Int32) : Nil
        if line.blank?
          @paragraph = nil
        elsif open = @paragraph
          open.add(line)
        else
          paragraph = Paragraph.new(line)
          place(paragraph, indent)
          @paragraph = paragraph
        end
      end

      def rule(line : String, indent : Int32) : Nil
        place(Rule.new, indent)
      end

      def html(line : String, indent : Int32) : Nil
        place(Verbatim.new([line], ["markdown-html"]), indent)
      end

      def item(text : String, depth : Int32, number : Int32?, indent : Int32) : Nil
        @indents = @indents.first(depth)
        marker = if number
                   Segment.new("#{number}.", ["markdown-marker"])
                 else
                   Segment.symbol("markdown-marker", BULLETS[depth % BULLETS.size])
                 end
        close = !@item.nil? && !@gap
        item = Item.new(marker, @indents.last? || 0)
        flow.add(item, close: close)
        @indents << item.indent
        @item = item
        @gap = false
        @paragraph = nil
        paragraph(text, indent)
      end

      def list_gap : Nil
        @gap = true
        @paragraph = nil
      end

      def list_end(blank : Bool) : Nil
        @item = @paragraph = nil
        @indents.clear
        @gap = false
      end

      def code_start(language : String, indent : Int32) : Nil
        code = @code = Code.new(language)
        place(code, indent)
      end

      def code_line(line : String) : Nil
        @code.try(&.source.push(line))
      end

      def code_end : Nil
        @code = nil
      end

      def table_start(indent : Int32) : Nil
        table = @table = Table.new
        place(table, indent)
      end

      def table_row(cells : Array(String), line : String) : Nil
        @table.try(&.add_row(cells, line))
      end

      def table_alignment(alignments : Array(Markdown::ColumnAlignment), line : String) : Nil
        @table.try(&.align(alignments, line))
      end

      def table_end : Nil
        @table = nil
      end

      def quote_start(indent : Int32) : Markdown::BlockSink
        quote = Quote.new
        place(quote, indent)
        Document.new(quote.body)
      end

      def quote_end : Nil
      end

      def finish : Nil
      end

      def release : Nil
      end

      # In the open item if *block* is indented for it, and otherwise by itself.
      private def place(block : Block, indent : Int32) : Nil
        @paragraph = nil
        item = @item if indent > 0
        if item
          item.body.add(block, close: !@gap)
          @gap = false
        else
          flow.add(block)
        end
      end
    end
  end
end
