require "./block_parser"
require "./blockquote_io"
require "./code_renderer"
require "./gather_event"
require "./inline_renderer"
require "./style_sheet"
require "./table_renderer"

module Termify
  module Markdown
    # :nodoc:
    # Writes the blocks that a `BlockParser` finds to *io*, as lines styled with ANSI. It never
    # closes *io*.
    class BlockWriter
      include BlockSink

      private BULLETS = ["*", "+", "-"] # asterisk, plus, hyphen

      # True when the last line written was blank. The writer around a quote reads this once
      # the quote has ended, so margin accounting survives the handover.
      protected getter? current_line_empty : Bool = false

      def initialize(@io : IO, @stylesheet : Stylesheet, @on_gather : Proc(GatherEvent, Nil)?)
        @inline = InlineRenderer.new(@stylesheet)
        @current_block = nil.as(BlockElement?)
        @code_renderer = nil.as(CodeRenderer?)
        @quote = nil.as(BlockWriter?)
        @table_rows = [] of Array(String)
        @table_col_alignments = [] of ColumnAlignment
        @table_indent = 0

        # Non-nil while content is being held back. Drives the guarantee that
        # a Started event is always answered by a Finished one.
        @gathering = nil.as(GatherKind?)
        @gather_units = 0
      end

      def heading(level : Int32, text : String, indent : Int32) : Nil
        emit_styled(heading_element(level), text, indent)
      end

      def paragraph(line : String, indent : Int32) : Nil
        emit_styled(BlockElement::Paragraph, line, indent)
      end

      def rule(line : String, indent : Int32) : Nil
        emit_styled(BlockElement::HorizontalRule, line, indent)
      end

      def html(line : String, indent : Int32) : Nil
        emit_raw(BlockElement::BlockHtml, line, indent)
      end

      def item(text : String, depth : Int32, number : Int32?, indent : Int32) : Nil
        emit_list_item(text, list_item_prefix(depth, number))
      end

      # Items are written close together, whether or not they are in the source.
      def list_gap : Nil
      end

      # Writes the blank line deferred from inside the list, unless the output already sits on
      # one, as it does when `close_block` has written it.
      def list_end(blank : Bool) : Nil
        close_block(nil)
        return if !blank || @current_line_empty

        @current_line_empty = true
        @io << '\n'
      end

      def code_start(language : String, indent : Int32) : Nil
        @code_renderer = CodeRenderer.new(language, @stylesheet.code_block_style, @io, " " * indent)
      end

      # The gather starts after open_block, which emits the block's top margin. Starting it
      # before would put a newline between Started and Finished, under a caller's spinner. Only
      # the code renderer knows whether it holds lines back: a theme is not enough, since a
      # language with no lexer streams as plain text.
      def code_line(line : String) : Nil
        open_block(BlockElement::CodeBlock)
        gather_started(GatherKind::CodeBlock) if @code_renderer.try(&.buffering?)
        gather_progressed
        @code_renderer.try(&.feed(line))
        @current_line_empty = false
      end

      # gather_finished comes first: closing the code renderer is what writes a buffered
      # highlighted body.
      def code_end : Nil
        return unless renderer = @code_renderer

        gather_finished
        renderer.close
        @code_renderer = nil
      end

      def table_start(indent : Int32) : Nil
        @table_indent = indent
        gather_started(GatherKind::Table)
      end

      # Keeps the raw text of the cells. Inline markup is resolved by TableRenderer, which
      # needs unstyled text to lay out on and applies styling after wrapping. Rendering it here
      # would only have to be undone.
      def table_row(cells : Array(String), line : String) : Nil
        gather_progressed
        @table_rows << cells
      end

      def table_alignment(alignments : Array(ColumnAlignment), line : String) : Nil
        gather_progressed
        @table_col_alignments = alignments
      end

      # gather_finished comes first, before any byte is written: the caller needs its spinner
      # down before the table lands on top of it.
      def table_end : Nil
        gather_finished
        close_block(nil)
        unless @table_rows.empty?
          TableRenderer.render(@table_rows, @table_col_alignments, @io,
            @inline, @stylesheet[BlockElement::Table], @table_indent)
          @current_line_empty = false
        end
        @table_rows.clear
      end

      # The quote is written by a child through a `BlockquoteIO`, which puts the prefix at the
      # start of each line.
      def quote_start(indent : Int32) : BlockSink
        open_block(BlockElement::Blockquote)
        style = @stylesheet[BlockElement::Blockquote]
        ansi = style.to_ansi
        prefix = style.line_prefix || ""
        # Emit EL+RESET suffix only on the outermost BlockquoteIO.
        # Inner BIOs must use an empty suffix so the bg color stays active
        # past their \n and the outermost EL fires while bg is still set.
        # An inner RESET before the outer EL would clear the bg and cause
        # the outer EL to fill with the terminal default instead of the bg color.
        is_nested = @io.is_a?(BlockquoteIO)
        suffix = (style.bg && !ansi.empty? && !is_nested) ? ANSI::ERASE_LINE + ANSI::RESET : ""
        wrapped_io = BlockquoteIO.new(@io, " " * indent + ansi + prefix, suffix)
        @quote = BlockWriter.new(wrapped_io, @stylesheet, @on_gather)
      end

      # Takes over whether the last line was blank, so the margin of the next block is right.
      def quote_end : Nil
        return unless quote = @quote
        @quote = nil
        @current_line_empty = quote.current_line_empty?
      end

      def finish : Nil
        close_block(nil)
      end

      # What makes the Started/Finished pairing a guarantee rather than an intention: it covers
      # an exception raised mid-table.
      def release : Nil
        gather_finished
      end

      # -- private -----------------------------------------------------------
      # Marks the start of held-back content. A second call while already
      # gathering is ignored, so nesting cannot open a second pair.
      private def gather_started(kind : GatherKind) : Nil
        return if @gathering
        @gathering = kind
        @gather_units = 0
        emit_gather(GatherPhase::Started, kind)
      end

      # Reports one more unit of held-back content: a table row, a code line.
      private def gather_progressed : Nil
        kind = @gathering
        return if kind.nil?
        @gather_units += 1
        emit_gather(GatherPhase::Progressed, kind)
      end

      # Closes the pair. Safe to call when not gathering, which is what lets
      # reset call it unconditionally from an ensure.
      private def gather_finished : Nil
        kind = @gathering
        return if kind.nil?
        @gathering = nil
        emit_gather(GatherPhase::Finished, kind)
      end

      # The handler is presentation code supplied by the caller. Its failure
      # must not abort a render, and must not stop the Finished event that
      # tells the caller to take its spinner down.
      private def emit_gather(phase : GatherPhase, kind : GatherKind) : Nil
        handler = @on_gather
        return if handler.nil?
        handler.call(GatherEvent.new(phase, kind, @gather_units))
      rescue
        nil
      end

      # Called when the first line of a new semantic block arrives.
      # Closes the previous block (emitting newline_after if set), then
      # emits newline_before for the incoming block, OR-collapsed with
      # newline_after of the outgoing block so at most one blank line appears.
      private def open_block(element : BlockElement) : Nil
        return if @current_block == element
        unless @current_line_empty
          incoming = @stylesheet[element]
          outgoing_after = if prev = @current_block
                             @stylesheet[prev].newline_after?
                           else
                             false
                           end
          if outgoing_after || incoming.newline_before?
            @current_line_empty = true # sometimes we write an empty line, so remember that
            @io << '\n'
          end
        end
        @current_block = element
      end

      # Called when the current block is known to be finished (blank line,
      # close, exit_list, flush_table). Resets tracking; newline_after is
      # handled by open_block for the next block via OR-collapse, or by
      # close when the document ends.
      private def close_block(element : BlockElement?) : Nil
        if element.nil? && (prev = @current_block) && !@current_line_empty
          if @stylesheet[prev].newline_after?
            @current_line_empty = true # sometimes we write an empty line, so remember that
            @io << '\n'
          end
        end
        @current_block = element
      end

      private def emit_styled(element : BlockElement, text : String, indent : Int32) : Nil
        open_block(element)

        return if text.empty? && @current_line_empty

        style = @stylesheet[element]
        ansi = style.to_ansi
        prefix = style.line_prefix || ""
        erase = (style.bg && !ansi.empty?) ? ANSI::ERASE_LINE : ""
        reset = ansi.empty? ? "" : ANSI::RESET
        @io << ansi << " " * indent << prefix << @inline.render(text, style) << erase << reset << style.line_suffix
        @io << '\n'
        @current_line_empty = text.empty?
      end

      # Emits *text* verbatim -- no inline parsing. Used for block HTML.
      private def emit_raw(element : BlockElement, text : String, indent : Int32) : Nil
        open_block(element)
        style = @stylesheet[element]
        ansi = style.to_ansi
        prefix = style.line_prefix || ""
        erase = (style.bg && !ansi.empty?) ? ANSI::ERASE_LINE : ""
        reset = ansi.empty? ? "" : ANSI::RESET
        @io << ansi << " " * indent << prefix << text << erase << reset << '\n'
        @current_line_empty = false
      end

      private def heading_element(level : Int) : BlockElement
        case level
        when 1 then BlockElement::H1
        when 2 then BlockElement::H2
        when 3 then BlockElement::H3
        when 4 then BlockElement::H4
        when 5 then BlockElement::H5
        else        BlockElement::H6
        end
      end

      # Returns the prefix string for the depth and number of an item.
      private def list_item_prefix(depth : Int32, number : Int32?) : String
        if number
          "  " * depth + number.to_s + ". "
        else
          "  " * depth + BULLETS[depth % BULLETS.size] + " "
        end
      end

      # Emits one list item. The marker comes from depth, not from the
      # stylesheet; line_prefix is honoured ahead of it, at column zero, so it
      # reads as a gutter beside the indented marker rather than part of it.
      private def emit_list_item(content : String, list_prefix : String) : Nil
        open_block(BlockElement::ListItem)
        style = @stylesheet[BlockElement::ListItem]
        ansi = style.to_ansi
        prefix = style.line_prefix || ""
        erase = (style.bg && !ansi.empty?) ? ANSI::ERASE_LINE : ""
        reset = ansi.empty? ? "" : ANSI::RESET
        @io << ansi << prefix << list_prefix << @inline.render(content, style) << erase << reset << (style.line_suffix || "") << '\n'
        @current_line_empty = false
      end
    end
  end
end
