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
  # Each block of code and each table has a button that copies it as it was written, but without
  # what is around it: the fences, the marks of a quote or the indent of a list. A click presses
  # it. Tab stops at the view as a whole, and then Up and Down go from one button to the next,
  # among those that show. Where there is no next one they are left alone, so that a
  # `ScrollView` scrolls on to it. Enter or Space presses.
  #
  # The button of the block under the pointer lights up when `App.run` is given
  # `mouse: Termify::Vision::MouseTracking::Motion`.
  #
  # Its looks are the theme's section `markdown`, for the background and plain text, and those
  # that begin with `markdown-`, which are laid over it.
  #
  # It has a `require` of its own because it needs a highlighter, which is large.
  class MarkdownView < View
    # How long a button says that it has copied.
    private CONFIRMED = 2.seconds

    # A button in the view: where it is, how many rows its block has from there on, and the
    # block itself.
    private record Button, x : Int32, row : Int32, copy : Copy do
      def at?(column : Int32, line : Int32) : Bool
        line == row && x <= column < x + Copy::WIDTH
      end

      def beside?(line : Int32) : Bool
        row <= line < row + copy.rows
      end
    end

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

    # Buttons are known by their place among the others, since blocks are made anew as text
    # arrives. None is taken away by that.
    @buttons = Memo({Int32, Int32}, Array(Button)).new
    @copies = Memo(Int32, Bool).new
    @selected : Int32? = nil

    # Whether to show which button is selected. Not after a click, since only the keyboard needs
    # to know, though it goes on from there.
    @marked = false

    @pointed : Int32? = nil
    @pressed : Int32? = nil
    @copied : Int32? = nil

    # How many times something was copied, so that only the last wait ends the confirmation.
    @times = 0

    # The rows that showed in the last frame.
    @shown : Range(Int32, Int32) = 0...0

    @on_copy : (String, Clipboard::Route ->)? = nil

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
      @selected = @pointed = @pressed = @copied = nil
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

    # Call the block with what a button has copied, and how it was sent: see `App#copy`.
    def on_copy(&block : String, Clipboard::Route ->) : Nil
      @on_copy = block
    end

    # When there is something to copy.
    def focusable? : Bool
      parse if @stale
      @copies.get(@version) { @done.copies? || @open.copies? }
    end

    def focus_changed(focused : Bool) : Nil
      @pressed = nil unless focused
      @marked = focused && @pressed.nil?
      @selected = buttons.index { |button| shows?(button) } if @marked && selected.nil?
    end

    def focus_row : Int32?
      selected.try { |index| buttons[index].row }
    end

    def pointer_left : Nil
      @pointed = nil
    end

    def handle(event : Event) : Bool
      case event
      when Key   then key(event)
      when Mouse then mouse(event)
      else            false
      end
    end

    private def key(key : Key) : Bool
      return false unless key.modifiers.none?

      case key.code
      when Key::Name::Up         then select_next(buttons.size - 1, -1)
      when Key::Name::Down       then select_next(0, 1)
      when Key::Name::Enter, ' ' then copy_selected
      else                            false
      end
    end

    # Selects the next button that shows, in the direction *step*. If none is selected, or that
    # has been scrolled out of sight, the search begins at *first*.
    private def select_next(first : Int32, step : Int32) : Bool
      index = selected.try(&.+(step)) || first
      while button = (buttons[index]? if index >= 0)
        if shows?(button)
          @selected = index
          @marked = true
          return true
        end
        index += step
      end
      false
    end

    private def copy_selected : Bool
      index = selected
      press(index) if index
      !index.nil?
    end

    private def mouse(event : Mouse) : Bool
      case event.action
      when .move?
        @pointed = buttons.index(&.beside?(event.y))
        true
      when .press?
        return false unless event.button.left?
        @marked = false
        @pressed = button_at(event)
        @selected = @pressed || @selected
        !@pressed.nil?
      when .release?
        pressed = @pressed
        @pressed = nil
        press(pressed) if pressed && pressed == button_at(event)
        true
      else
        false
      end
    end

    private def button_at(event : Mouse) : Int32?
      buttons.index(&.at?(event.x, event.y))
    end

    # Copies what there is of the block at the moment.
    private def press(index : Int32) : Nil
      text = buttons[index].copy.block.copied
      route = copy(text)
      @on_copy.try(&.call(text, route))
      return if route.none?

      @copied = index
      time = @times += 1
      after(CONFIRMED) { @copied = nil if time == @times }
    end

    # The button that has been selected, while it shows.
    private def selected : Int32?
      index = @selected
      return unless index && (button = buttons[index]?)
      index if shows?(button)
    end

    private def shows?(button : Button) : Bool
      @shown.includes?(button.row)
    end

    private def buttons : Array(Button)
      width = bounds.width
      lines = lines(width)
      @buttons.get({@version, width}) do
        found = [] of Button
        lines.each_with_index do |line, row|
          line.button.try { |x, copy| found << Button.new(x, row, copy) }
        end
        found
      end
    end

    private def state(index : Int32) : ButtonState
      ButtonState.new(focused: @marked && focused? && index == selected, pointed: index == @pointed, copied: index == @copied)
    end

    def height_for(width : Int32) : Int32?
      lines(width).size
    end

    def draw(painter : Painter) : Nil
      painter = painter.on("markdown")
      visible = painter.visible
      lines = lines(bounds.width)
      @shown = visible.y...Math.min(visible.bottom, lines.size)
      @shown.each { |row| lines[row].draw(painter, row) }
      buttons.each_with_index do |button, index|
        lines[button.row].draw(painter, button.row, state(index)) if shows?(button)
      end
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
