require "./inline_parser"
require "./style_sheet"

module Termify
  module Markdown
    # :nodoc:
    # Renders Markdown inline markup into ANSI-styled text. An `InlineParser` finds the markup.
    class InlineRenderer
      def initialize(@stylesheet : Stylesheet)
      end

      # Renders *text* as ANSI-styled output, restoring *block_style* whenever
      # an inline span closes. Tags are written as they are, and the URL of a link is left out.
      def render(text : String, block_style : Style) : String
        writer = Writer.new(@stylesheet, block_style)
        InlineParser.new(writer).parse(text)
        writer.finish
      end

      # Open spans live on a stack of {element, sequence} pairs. Closing a span does not emit a
      # terminating code, because ANSI has no composable "un-bold": instead `replay` emits RESET,
      # the block style, and every sequence still open. The state is rebuilt from scratch each
      # time a span closes.
      private class Writer
        include InlineSink

        @buf = String::Builder.new
        @stack = [] of {InlineElement, String}

        def initialize(@stylesheet : Stylesheet, @block_style : Style)
        end

        def text(text : Char | String) : Nil
          @buf << text
        end

        def open(element : InlineElement) : Nil
          sequence = @stylesheet[element].to_ansi
          @stack << {element, sequence}
          @buf << sequence
        end

        def close(element : InlineElement) : Nil
          @stack.reject! { |entry| entry[0] == element }
          replay
        end

        def code(text : String) : Nil
          @buf << @stylesheet[InlineElement::CodeInline].to_ansi << text
          replay
        end

        def html(tag : String) : Nil
          @buf << @stylesheet[InlineElement::HtmlTag].to_ansi << tag
          replay
        end

        def link(text : String, url : String) : Nil
          style = @stylesheet[InlineElement::Link]
          @buf << style.to_ansi << InlineRenderer.new(@stylesheet).render(text, style)
          replay
        end

        def finish : String
          replay unless @stack.empty?
          @buf.to_s
        end

        private def replay : Nil
          @buf << ANSI::RESET << @block_style.to_ansi
          @stack.each { |_, sequence| @buf << sequence }
        end
      end

      # A stretch of text and the ANSI sequence active across it. `ansi` is the
      # full active sequence, not a delta, so a run can be emitted on its own.
      record Run, text : String, ansi : String do
        def styled : String
          ansi.empty? ? text : "#{ansi}#{text}#{ANSI::RESET}"
        end
      end

      # SGR sequences, used to split rendered output back into runs.
      private SGR_RE = /\e\[[0-9;]*m/

      # Renders *text* as a sequence of runs: plain text paired with the ANSI
      # active across it. Escapes never appear in `Run#text`, so callers can
      # measure width, wrap, or lay out on the text and re-apply styling
      # afterwards -- which is what table cells need, since tablo sizes columns
      # on what it is given.
      #
      # Derived from `#render` rather than scanned separately, so the two can
      # never disagree about what the markup means.
      def runs(text : String, block_style : Style) : Array(Run)
        rendered = render(text, block_style)
        runs = [] of Run
        # `render` does not emit the block style itself -- callers write it
        # before calling in, and `Writer#replay` re-emits it only after a
        # span closes. Seed it here so every run is standalone.
        active = block_style.to_ansi
        pos = 0

        rendered.scan(SGR_RE) do |match|
          seq = match[0]
          chunk = rendered[pos...match.begin(0)]
          runs << Run.new(chunk, active) unless chunk.empty?
          # RESET clears the active sequence; anything else layers onto it,
          # mirroring how `Writer#replay` rebuilds state at a span boundary.
          active = seq == ANSI::RESET ? "" : active + seq
          pos = match.begin(0) + seq.size
        end

        tail = rendered[pos..]
        runs << Run.new(tail, active) unless tail.empty?
        runs
      end

      # The visible text of *text* with all markup consumed and no escapes.
      # Equivalent to joining `#runs`, but stated separately because callers
      # laying out a table want the plain string on its own.
      def plain(text : String, block_style : Style) : String
        runs(text, block_style).map(&.text).join
      end
    end
  end
end
