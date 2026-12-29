require "./block_parser"
require "./block_writer"
require "./gather_event"
require "./style_sheet"

module Termify
  module Markdown
    # Streaming Markdown-to-ANSI renderer.
    #
    # Feed arbitrary chunks of Markdown text via #feed (or via the IO interface);
    # the renderer emits styled ANSI lines to *io* as soon as complete lines are
    # available. Call #close when the input stream is exhausted to flush any
    # remainder.
    #
    # A `BlockParser` finds the blocks, and a `BlockWriter` writes them.
    #
    # IO contract
    # -----------
    # Renderer inherits IO for composability: any IO-accepting API (puts, <<,
    # pipe, etc.) can target a Renderer directly. write(Bytes) is the required
    # implementation point; it decodes the slice as UTF-8 and delegates to feed.
    # Caller guarantees valid UTF-8; no BOM handling is performed.
    # read(Bytes) always raises -- the renderer is write-only.
    # The renderer never closes @io; the caller owns the output IO lifecycle.
    class Renderer < IO
      getter stylesheet : Stylesheet
      getter io : IO

      @parser : BlockParser

      def initialize(
        @io : IO,
        @stylesheet : Stylesheet = Stylesheet.default,
        on_gather : Proc(GatherEvent, Nil)? = nil,
      )
        @closed = false
        @parser = BlockParser.new(BlockWriter.new(@io, @stylesheet, on_gather))
      end

      # Decodes `slice` as UTF-8 Markdown and feeds it into the renderer.
      # Caller guarantees valid UTF-8.
      def write(slice : Bytes) : Nil
        feed(String.new(slice))
      end

      # Renderer is write-only; reading always raises.
      def read(slice : Bytes) : Int32
        raise IO::Error.new("Renderer is write-only")
      end

      # Accepts the next chunk of Markdown. May be any size -- a single byte
      # up to the entire document. Raises if called after #close.
      def feed(chunk : String) : Nil
        raise "Renderer is closed" if @closed
        @parser.feed(chunk)
      end

      # Resets the renderer (see `#reset`) and marks the renderer closed.
      def close : Nil
        return if @closed
        @closed = true
        reset
      end

      def closed? : Bool
        @closed
      end

      # Flushes any buffered content AND resets the renderer, closing off
      # any block/list/blockquote/table states.
      def reset
        @parser.reset
      end
    end
  end
end
