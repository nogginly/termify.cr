require "./style_sheet"
require "./style/code_block_style"
require "../ansi"
require "tartrazine"

module Termify
  module Markdown
    # Streaming renderer for code fence bodies.
    #
    # Instantiated by Renderer when a fence opens; each body line is passed to
    # #feed as it arrives. #close is called when the closing fence marker is
    # detected.
    #
    # With a highlight_theme and a language that tartrazine knows, the lines are held back,
    # and close highlights all of them at once. A lexer may need the whole block: some match a
    # comment or a string over several lines, and JavaScript's takes everything with a single
    # regex. Without those two, each line is written as it arrives.
    private class CodeRenderer
      getter language : String

      def initialize(
        @language : String,
        @style : CodeBlockStyle,
        @io : IO,
        @indent : String,
      )
        @line_number = 0
        @formatter = nil.as(Tartrazine::Ansi?)
        @hl_lexer = nil.as(Tartrazine::BaseLexer?)
        @lines = [] of String
        setup_highlighter
      end

      # True when lines are held back until close rather than emitted as they
      # arrive. Requires a theme, a language, and a lexer tartrazine can supply
      # -- a fenced language it does not know streams as plain text.
      def buffering? : Bool
        !!(@formatter && @hl_lexer)
      end

      # Accumulates a line for highlighted rendering (flushed in close),
      # or emits immediately when highlighting is not active.
      def feed(line : String) : Nil
        if @formatter && @hl_lexer
          @lines << line
        else
          @line_number += 1
          emit_plain_line(line, @line_number)
        end
      end

      # Writes the lines held back, highlighted.
      def close : Nil
        if (fmt = @formatter) && (lex = @hl_lexer)
          emit_highlighted_buffer(fmt, lex)
        end
        @lines.clear
      end

      private def emit_plain_line(line : String, number : Int32) : Nil
        ansi = @style.to_ansi
        prefix = @style.line_prefix || ""
        erase = (@style.bg && !ansi.empty?) ? ANSI::ERASE_LINE : ""
        reset = ansi.empty? ? "" : ANSI::RESET
        @io << ansi << @indent << gutter_for(number, ansi) << prefix << line << erase << reset << '\n'
      end

      private def gutter_for(number : Int32, ansi : String) : String
        fmt = @style.line_number_format
        return "" unless fmt
        text = sprintf(fmt, number)
        if gs = @style.gutter_style
          gs_ansi = gs.to_ansi
          gs_ansi.empty? ? text : "#{gs_ansi}#{text}#{ANSI::RESET}#{ansi}"
        else
          text
        end
      end

      private def emit_highlighted_buffer(fmt : Tartrazine::Ansi,
                                          lex : Tartrazine::BaseLexer) : Nil
        return if @lines.empty?
        buf = IO::Memory.new
        fmt.format(@lines.join('\n'), lex, buf)
        prefix = @style.line_prefix || ""
        buf.to_s.split('\n').each_with_index do |hl_line, idx|
          number = idx + 1
          @io << @indent << gutter_for(number, "") << prefix << hl_line << '\n'
        end
      end

      private def setup_highlighter : Nil
        theme = @style.highlight_theme
        return if theme.nil? || @language.empty?
        @formatter = Tartrazine::Ansi.new(theme: Tartrazine.theme(theme))
        @hl_lexer = Tartrazine.lexer(name: @language)
      rescue
        # Unknown language or theme -- fall back to plain output silently.
        @formatter = nil
        @hl_lexer = nil
      end
    end
  end
end
