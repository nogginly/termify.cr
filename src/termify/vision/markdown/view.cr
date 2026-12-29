require "./document"

module Termify::Vision
  Theme.register("markdown")

  # Shows Markdown, wrapped to its width. Text can go on arriving:
  #
  # ```
  # require "termify/vision/markdown"
  #
  # answer = Termify::Vision::MarkdownView.new
  # conversation = Termify::Vision::ScrollView.new(answer, follow: true)
  # answer.append("Here is **the fix**:\n")
  # ```
  #
  # What has come shows at once, also a block that is not finished. Only that block is looked
  # at again when more comes. Code is highlighted in the languages that tartrazine knows.
  #
  # Its looks are the theme's section `markdown`, for the background and plain text, and those
  # that begin with `markdown-`, which are laid over it.
  #
  # It has a `require` of its own because it needs a highlighter, which is large.
  class MarkdownView < View
    # All that was written, as it came.
    @written = IO::Memory.new

    # The blocks that nothing can change any more, and those after them.
    @done = Flow.new
    @open = Flow.new

    # The source of the blocks after `@done`, and whether they are out of date.
    @rest = ""
    @stale = false

    @done_lines = Memo({Int32, Int32}, Array(Line)).new
    @lines = Memo({Int32, Int32}, Array(Line)).new
    @version = 0

    def initialize(source : String = "")
      append(source)
    end

    # The Markdown, as it was given.
    def source : String
      @written.to_s
    end

    # Show *source* instead.
    def source=(source : String) : String
      @written.clear
      @done = Flow.new
      @open = Flow.new
      @rest = ""
      @version += 1
      append(source)
      source
    end

    # Add *text* at the end. It can stop anywhere, also within a word or a mark.
    def append(text : String) : Nil
      return if text.empty?

      @written << text
      @rest += text
      @stale = true
    end

    def height_for(width : Int32) : Int32?
      lines(width).size
    end

    def draw(painter : Painter) : Nil
      painter = painter.on("markdown")
      visible = painter.visible
      lines = lines(bounds.width)
      (visible.y...Math.min(visible.bottom, lines.size)).each { |row| lines[row].draw(painter, row) }
    end

    private def lines(width : Int32) : Array(Line)
      parse if @stale
      @lines.get({@version, width}) do
        done = @done_lines.get({@done.entries.size, width}) { @done.lines(width) }
        open = @open.lines(width)
        close = @open.entries.first?.try(&.close)
        gap = done.empty? || open.empty? || close ? [] of Line : [Line::BLANK]
        done + gap + open
      end
    end

    # Reads what comes after the blocks that are done. After an empty line with no block open,
    # what follows cannot change what came before, so those blocks are done too.
    private def parse : Nil
      document = Document.new
      parser = Markdown::BlockParser.new(document)
      done = read = past = 0
      @rest.each_line(chomp: false) do |line|
        parser.feed(line)
        read += line.bytesize
        next unless line.ends_with?('\n') && line.blank? && parser.between_blocks?

        done = document.flow.entries.size
        past = read
      end
      parser.reset

      @done.entries.concat(document.flow.entries.first(done))
      document.flow.entries.shift(done)
      @open = document.flow
      @rest = @rest.byte_slice(past)
      @stale = false
      @version += 1
    end
  end
end
