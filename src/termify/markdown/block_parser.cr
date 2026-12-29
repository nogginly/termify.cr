module Termify
  module Markdown
    # :nodoc:
    enum BlockMode
      Normal
      CodeFence
      Table
    end

    # How the cells of a column in a table are aligned.
    enum ColumnAlignment
      Left
      Right
      Middle
    end

    # :nodoc:
    # Is told of the blocks that a `BlockParser` finds, in order, each as soon as it is known.
    #
    # Text is as in the source, with its inline markup, but without what makes it a block:
    # the marks of a heading or an item, the `>` of a quote, the indent within a list. The
    # *indent* is the column at which the text of the enclosing list item begins, and 0
    # outside a list.
    module BlockSink
      abstract def heading(level : Int32, text : String, indent : Int32) : Nil

      # One line of a paragraph, or a blank line, which is empty.
      abstract def paragraph(line : String, indent : Int32) : Nil

      abstract def rule(line : String, indent : Int32) : Nil

      # A line that is one HTML tag.
      abstract def html(line : String, indent : Int32) : Nil

      # The first line of a list item. The *depth* of an outermost list is 0. The *number* is
      # nil for an unordered list. What follows in the same item has its *indent*.
      abstract def item(text : String, depth : Int32, number : Int32?, indent : Int32) : Nil

      # There are blank lines in the list here, before what comes next in it.
      abstract def list_gap : Nil

      # The whole list has ended, with blank lines at the end of it if *blank*.
      abstract def list_end(blank : Bool) : Nil

      # The *language* is all that follows the opening fence, and may be empty.
      abstract def code_start(language : String, indent : Int32) : Nil
      abstract def code_line(line : String) : Nil
      abstract def code_end : Nil

      # The first row is the header, and the alignments follow it. The *line* is the row as it
      # is in the source.
      abstract def table_start(indent : Int32) : Nil
      abstract def table_row(cells : Array(String), line : String) : Nil
      abstract def table_alignment(alignments : Array(ColumnAlignment), line : String) : Nil
      abstract def table_end : Nil

      # Returns the sink for what is in the quote.
      abstract def quote_start(indent : Int32) : BlockSink
      abstract def quote_end : Nil

      # Nothing more is open.
      abstract def finish : Nil

      # Called last, even when something before it has raised.
      abstract def release : Nil
    end

    # :nodoc:
    # Finds the blocks in Markdown that arrives in chunks of any size, and tells a `BlockSink`.
    # It looks at whole lines, and holds back only one that may be the header of a table.
    #
    #   feed(chunk) -> @buf << chunk -> flush_complete_lines
    #                                     process_line(each complete line)
    #                                     keep remainder in @buf
    #   reset       -> process_line(remainder), then end what is open
    #
    # A quote is parsed by a parser of its own, which is fed the lines without the `>`.
    class BlockParser
      private HEADING         = /^([#]{1,6}) (.*)/
      private UNORDERED_LIST  = /^\s*[-*+] (.*)/
      private ORDERED_LIST    = /^\s*(\d+)[.)] (.*)/
      private HORIZONTAL_RULE = /^\s*(-{3,}|\*{3,}|_{3,})\s*$/
      private BLOCK_HTML      = /^\s*<[^>]+>\s*$/

      # A candidate table row -- any line carrying at least one pipe. Two kinds
      # of row syntax are accepted:
      #     | value | value ... |
      #       value | value | ...
      # This test is deliberately lax. A candidate is not treated as a table
      # until the following line is confirmed to be a delimiter row, so prose
      # containing a pipe (e.g. "if x || y") is released as a paragraph.
      private TABLE_ROW = /\|/

      # A table delimiter row: pipe-separated cells of dashes with optional
      # alignment colons and nothing else. Anchored at both ends so prose
      # cannot match.
      #     | ----- | -----: | ... |
      #       ----- | :----: | ...
      # A bare "---" matches this shape but is a horizontal rule, so callers
      # must use `table_separator?`, which also requires a pipe.
      private TABLE_SEPARATOR = /\A\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*\z/

      def initialize(@sink : BlockSink)
        @buf = String::Builder.new
        @block_mode = BlockMode::Normal
        @fence_marker = ""
        @fence_indent = 0

        # A row that looks like a table header, held back for one line while
        # we wait to see whether a delimiter row follows. See
        # `#resolve_table_candidate`.
        @table_candidate = nil.as(String?)
        @quote = nil.as(BlockParser?)
        @list_stack = [] of NamedTuple(indent: Int32, ordered: Bool, counter: Int32, content_indent: Int32)
        @list_pending_blank = false
      end

      # Accepts the next chunk, from a single byte up to the entire document.
      def feed(chunk : String) : Nil
        @buf << chunk
        flush_complete_lines if chunk.includes?('\n')
      end

      # Whether no block is open and nothing is held back, so that what comes next depends on
      # nothing before it. An unfinished line that was fed does not count.
      def between_blocks? : Bool
        @block_mode.normal? && @table_candidate.nil? && @list_stack.empty? && @quote.nil?
      end

      # Takes what is left as a line, and ends every block that is open.
      def reset : Nil
        flush_complete_lines
        remainder = @buf.to_s
        @buf = String::Builder.new
        process_line(remainder) unless remainder.empty?
        end_quote
        release_table_candidate
        end_code if @block_mode.code_fence?
        end_table if @block_mode.table?
        @list_stack.clear
        @list_pending_blank = false
        @sink.finish
      ensure
        @sink.release
      end

      # Drains every complete (newline-terminated) line from @buf, passing each
      # to process_line. Leaves the trailing partial line (possibly empty) in @buf.
      private def flush_complete_lines : Nil
        content = @buf.to_s
        @buf = String::Builder.new
        content.each_line(chomp: false) do |line|
          if line.ends_with?('\n')
            process_line(line.chomp)
          else
            @buf << line
          end
        end
      end

      # Dispatches one logical line to the appropriate block handler.
      private def process_line(line : String) : Nil
        return if process_fence_line(line)
        # A held candidate must be resolved before any other handler sees the
        # line, since only the immediately following line can confirm it.
        return if @table_candidate && resolve_table_candidate(line)
        unless @list_stack.empty?
          return if handle_list_line(line)
        end
        # An open table must also see the line before quote routing. Only the
        # row check can consume it; anything else flushes the table and falls
        # through, so a quote following a table is still routed correctly.
        return if @block_mode.table? && process_table_line(line)
        return if process_quote_line(line)
        return if process_table_line(line)
        dispatch_block(line)
      end

      # Handles a line while in CodeFence mode. Returns true if consumed.
      # When inside a list, strips the item's content indent before checking
      # the fence marker so indented fences work correctly.
      private def process_fence_line(line : String) : Bool
        return false unless @block_mode.code_fence?
        # Only strip @fence_indent spaces if the line actually starts with them.
        # Body lines in a top-level fence have no indent; this avoids slicing
        # into content when a fence opens with leading spaces.
        stripped = (@fence_indent > 0 && line.starts_with?(" " * @fence_indent)) ? line[@fence_indent..] : line
        if stripped.starts_with?(@fence_marker)
          end_code
        else
          @sink.code_line(stripped)
        end
        true
      end

      private def end_code : Nil
        @block_mode = BlockMode::Normal
        @sink.code_end
      end

      # Handles a line while in Table mode, or detects a new table. Returns
      # true if the line was consumed, false to fall through to dispatch_block.
      private def process_table_line(line : String) : Bool
        if @block_mode.table?
          if table_row?(line)
            parse_table_row(line)
            return true
          else
            end_table
            return false
          end
        elsif table_row?(line)
          # Hold the row back rather than committing to a table. Only a
          # delimiter row on the next line confirms it.
          @table_candidate = line
          return true
        end
        false
      end

      private def end_table : Nil
        @block_mode = BlockMode::Normal
        @sink.table_end
      end

      # True if *line* could be a table row -- it carries at least one pipe
      # acting as a delimiter. Pipes inside a code span or escaped as "\|" are
      # content, so they do not raise a candidate. Uses the same rules as
      # `#split_cells`, so detection and splitting cannot disagree.
      private def table_row?(line : String) : Bool
        return false unless TABLE_ROW.matches?(line)
        split_cells(line).size > 1
      end

      # True if *line* is a table delimiter row. Requires a pipe as well as
      # the dashes-and-colons shape, so a bare "---" stays a horizontal rule.
      private def table_separator?(line : String) : Bool
        line.includes?('|') && TABLE_SEPARATOR.matches?(line)
      end

      # Decides the fate of the held candidate row now that the next line is
      # known. Returns true if *line* was consumed.
      #
      #   delimiter row  -> promote both to a table, consume the line
      #   anything else  -> release the candidate as a normal block; the line
      #                     itself becomes a fresh candidate if it too carries
      #                     a pipe, otherwise it falls through for dispatch
      private def resolve_table_candidate(line : String) : Bool
        candidate = @table_candidate
        return false if candidate.nil?
        @table_candidate = nil

        if table_separator?(line)
          @block_mode = BlockMode::Table
          @sink.table_start(list_indent)
          parse_table_row(candidate)
          parse_table_row(line)
          return true
        end

        dispatch_block(candidate)
        if table_row?(line)
          @table_candidate = line
          true
        else
          false
        end
      end

      # Emits a held candidate as a normal block. Called when the input ends
      # before a delimiter row could confirm it.
      private def release_table_candidate : Nil
        if candidate = @table_candidate
          @table_candidate = nil
          dispatch_block(candidate)
        end
      end

      # Splits a table row into cells on pipes that act as delimiters. A pipe
      # inside a code span, or escaped as "\|", is cell content rather than a
      # separator; the escape is consumed so the cell holds a literal pipe.
      #
      # Backticks only protect a pipe when they pair up. An odd count means an
      # unmatched backtick, which Markdown treats as a literal, so protection
      # is skipped rather than swallowing the rest of the row into one cell.
      private def split_cells(line : String) : Array(String)
        protect_code = line.count('`').even?
        cells = [] of String
        cell = String::Builder.new
        in_code = false
        chars = line.chars
        i = 0
        while i < chars.size
          ch = chars[i]
          if ch == '\\' && chars[i + 1]? == '|'
            cell << '|'
            i += 2
            next
          end
          in_code = !in_code if ch == '`' && protect_code
          if ch == '|' && !in_code
            cells << cell.to_s
            cell = String::Builder.new
          else
            cell << ch
          end
          i += 1
        end
        cells << cell.to_s
        cells
      end

      # Drops the empty cells produced by leading and trailing separators.
      private def trim_edge_cells(cells : Array(String), line : String) : Array(String)
        cells = cells[1..] if cells.size > 1 && line.starts_with?('|')
        if cells.size > 1 && line.ends_with?('|') && !line.ends_with?("\\|")
          cells = cells[0..-2]
        end
        cells
      end

      private def parse_table_row(line : String) : Nil
        cells = trim_edge_cells(split_cells(line), line).map(&.strip)

        if table_separator?(line)
          alignments = cells.map { |cell| alignment(cell) }
          @sink.table_alignment(alignments, line)
        else
          @sink.table_row(cells, line)
        end
      end

      # Where the colons of a delimiter cell are says how its column is aligned.
      private def alignment(cell : String) : ColumnAlignment
        return ColumnAlignment::Left unless cell.ends_with?(':')
        cell.starts_with?(':') ? ColumnAlignment::Middle : ColumnAlignment::Right
      end

      # The column where the text of the current list item begins, or 0.
      private def list_indent : Int32
        @list_stack.empty? ? 0 : @list_stack.last[:content_indent]
      end

      private def fence_start?(line : String) : Bool
        stripped = line.lstrip
        return false if line.size - stripped.size > 3
        stripped.starts_with?("```") || stripped.starts_with?("~~~")
      end

      # Handles a line that may belong to a blockquote. Returns true if consumed.
      # A > prefix routes to the child parser; a blank line is forwarded to
      # the child if one is active; any other line closes the child and returns
      # false so normal dispatch can proceed.
      private def process_quote_line(line : String) : Bool
        if line.starts_with?("> ")
          open_quote.feed(line[2..] + "\n")
          true
        elsif line.starts_with?(">")
          open_quote.feed(line[1..] + "\n")
          true
        else
          # Blank lines and non-quote lines both close any deeper nesting and
          # fall through. This ensures blank lines get prefix decoration at the
          # correct depth rather than being forwarded one level too deep.
          end_quote
          false
        end
      end

      # The parser of the quote that is open, or of a new one.
      private def open_quote : BlockParser
        @quote ||= BlockParser.new(@sink.quote_start(list_indent))
      end

      private def end_quote : Nil
        return unless quote = @quote
        quote.reset
        @quote = nil
        @sink.quote_end
      end

      private def dispatch_block(line : String) : Nil
        if m = line.match(HEADING)
          @sink.heading(m[1].size, m[2], list_indent)
        elsif fence_start?(line)
          fenced = line.lstrip
          @fence_marker = fenced[0, 3]
          @fence_indent = line.size - fenced.size
          @block_mode = BlockMode::CodeFence
          @sink.code_start(fenced[3..].strip, list_indent)
        elsif horizontal_rule?(line)
          @sink.rule(line, list_indent)
        elsif list_line?(line)
          process_list_item(line)
        elsif BLOCK_HTML.matches?(line)
          @sink.html(line.strip, list_indent)
        else
          @sink.paragraph(line, list_indent)
        end
      end

      private def horizontal_rule?(line : String) : Bool
        !!(line =~ HORIZONTAL_RULE)
      end

      # Returns true if *line* is an unordered or ordered list item.
      private def list_line?(line : String) : Bool
        UNORDERED_LIST.matches?(line) || ORDERED_LIST.matches?(line)
      end

      # Handles a line while a list is active. Returns true if consumed; false
      # if the list was exited and the line needs normal dispatch.
      private def handle_list_line(line : String) : Bool
        if line.empty?
          @list_pending_blank = true
          return true
        end

        pending = @list_pending_blank
        @list_pending_blank = false

        if list_line?(line)
          end_table if @block_mode.table?
          @sink.list_gap if pending
          process_list_item(line)
          true
        elsif list_continuation?(line)
          @sink.list_gap if pending
          indent = line.size - line.lstrip.size
          dispatch_continuation(line.lstrip)
          # If the continuation opened a code fence, the line was already
          # lstripped before dispatch so @fence_indent was set to 0. Patch it
          # with the actual indent so process_fence_line can match the closing
          # marker correctly.
          @fence_indent = indent if @block_mode.code_fence?
          true
        else
          end_table if @block_mode.table?
          @list_stack.clear
          @sink.list_end(pending)
          false
        end
      end

      # Returns true if *line* has any positive indentation, making it a
      # continuation block of the current list item. list_line? is checked
      # first so actual list items are never misidentified as continuations.
      private def list_continuation?(line : String) : Bool
        line.size - line.lstrip.size > 0
      end

      # Dispatches a continuation line (already de-indented) through the normal
      # table and block pipeline, bypassing the list check.
      private def dispatch_continuation(line : String) : Nil
        return if process_quote_line(line)
        return if process_table_line(line)
        dispatch_block(line)
      end

      # Emits one item: parses the line, updates nesting, reports it.
      private def process_list_item(line : String) : Nil
        indent, ordered, content, content_indent, number = parse_list_line(line)
        update_list_stack(indent, ordered, content_indent, number)
        counter = @list_stack.last[:counter]
        @sink.item(content, @list_stack.size - 1, ordered ? counter : nil, content_indent)
      end

      # Parses indent, type, content text, content column, and the item's own
      # number from a list line. The number is 1 for unordered items, where it
      # is unused. It seeds the counter only when a new level is pushed; within
      # a level the counter increments and the written number is ignored.
      private def parse_list_line(line : String) : {Int32, Bool, String, Int32, Int32}
        indent = line.size - line.lstrip.size
        if match = ORDERED_LIST.match(line)
          number = match[1].to_i? || 1
          content = match[2]
          {indent, true, content, line.size - content.size, number}
        else
          content = line.match!(UNORDERED_LIST)[1]
          {indent, false, content, line.size - content.size, 1}
        end
      end

      # Updates the list nesting stack for a new item at *indent*.
      private def update_list_stack(indent : Int32, ordered : Bool, content_indent : Int32, number : Int32) : Nil
        while @list_stack.size > 1 && @list_stack.last[:indent] > indent
          @list_stack.pop
        end

        if @list_stack.empty? || indent > @list_stack.last[:indent]
          push_list_level(indent, ordered, content_indent, number)
        elsif ordered != @list_stack.last[:ordered]
          @list_stack.pop
          push_list_level(indent, ordered, content_indent, number)
        elsif ordered
          increment_counter(content_indent)
        end
      end

      # Pushes a new level onto the list stack, seeding an ordered level with
      # the number written on its first item.
      private def push_list_level(indent : Int32, ordered : Bool, content_indent : Int32, number : Int32) : Nil
        @list_stack << {indent: indent, ordered: ordered, counter: ordered ? number : 0, content_indent: content_indent}
      end

      # Increments the counter on the top stack entry, preserving all other fields.
      private def increment_counter(content_indent : Int32) : Nil
        last = @list_stack.pop
        @list_stack << {indent: last[:indent], ordered: last[:ordered], counter: last[:counter] + 1, content_indent: content_indent}
      end
    end
  end
end
