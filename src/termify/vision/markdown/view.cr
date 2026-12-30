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
  # The terminal can open a link to the web or a mail address by itself, mostly by a click with
  # Cmd or Ctrl. With `#on_link` the application opens links, of any kind, and they can be
  # clicked and chosen with the arrows as well. Where the text of a link names another address
  # than it goes to, that is shown after it. `#on_point_link` tells where any goes before it is
  # opened.
  #
  # The link under the pointer lights up, and the button of the block under it, when `App.run`
  # is given `mouse: Termify::Vision::MouseTracking::Motion`.
  #
  # Its looks are the theme's section `markdown`, for the background and plain text, and those
  # that begin with `markdown-`, which are laid over it.
  #
  # It has a `require` of its own because it needs a highlighter, which is large.
  class MarkdownView < View
    # How long a button says that it has copied.
    private CONFIRMED = 2.seconds

    # A target in the view, and the parts it has there: a link can go on over several rows.
    private record Spot, target : Target, parts : Array(Rect) do
      def row : Int32
        parts.first.y
      end

      def at?(x : Int32, y : Int32) : Bool
        parts.any?(&.contains?(x, y))
      end

      # Whether row *y* is in the block that this copies.
      def beside?(y : Int32) : Bool
        copy = target.as?(Copy)
        !copy.nil? && row <= y < row + copy.rows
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

    # Targets are known by their place among the others, since blocks are made anew as text
    # arrives. None is taken away by that.
    @spots = Memo({Int32, Int32}, Array(Spot)).new
    @targets = Memo({Int32, Bool}, Bool).new
    @selected : Int32? = nil

    # Whether to show which target is selected. Not after a click, since only the keyboard needs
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
    @on_link : (String ->)? = nil
    @on_point_link : (String? ->)? = nil

    # What was last given to `@on_point_link`.
    @told : String? = nil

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

    # Call the block with the address of a link when the user presses it, by a click or Enter.
    # Without this, only the terminal can open links.
    #
    # ```
    # answer.on_link { |url| Process.new("open", {url}) }
    # ```
    #
    # The text may come from somebody else: look at what *url* is before you open it.
    def on_link(&block : String ->) : Nil
      @on_link = block
    end

    # Call the block with the address of the link that the pointer is on or the keyboard has
    # selected, and with nil once it is on none. A status line can show it, as browsers do.
    def on_point_link(&block : String? ->) : Nil
      @on_point_link = block
    end

    # When there is something to press.
    def focusable? : Bool
      parse if @stale
      links = !@on_link.nil?
      @targets.get({@version, links}) { @done.targets?(links) || @open.targets?(links) }
    end

    def focus_changed(focused : Bool) : Nil
      @pressed = nil unless focused
      @marked = focused && @pressed.nil?
      @selected = spots.index { |spot| choosable?(spot) } if @marked && selected.nil?
      tell_link
    end

    def focus_row : Int32?
      selected.try { |index| spots[index].row }
    end

    def pointer_left : Nil
      @pointed = nil
      tell_link
    end

    def handle(event : Event) : Bool
      used = case event
             when Key   then key(event)
             when Mouse then mouse(event)
             else            false
             end
      tell_link
      used
    end

    private def key(key : Key) : Bool
      return false unless key.modifiers.none?

      case key.code
      when Key::Name::Up         then select_next(spots.size - 1, -1)
      when Key::Name::Down       then select_next(0, 1)
      when Key::Name::Enter, ' ' then press_selected
      else                            false
      end
    end

    # Selects the next target that shows, in the direction *step*. If none is selected, or that
    # has been scrolled out of sight, the search begins at *first*.
    private def select_next(first : Int32, step : Int32) : Bool
      index = selected.try(&.+(step)) || first
      while spot = (spots[index]? if index >= 0)
        if choosable?(spot)
          @selected = index
          @marked = true
          return true
        end
        index += step
      end
      false
    end

    private def press_selected : Bool
      index = selected
      press(index) if index
      !index.nil?
    end

    private def mouse(event : Mouse) : Bool
      case event.action
      when .move?
        @pointed = spots.index(&.at?(event.x, event.y)) || spots.index(&.beside?(event.y))
        true
      when .press?
        return false unless event.button.left?
        @marked = false
        @pressed = pressable_at(event)
        @selected = @pressed || @selected
        !@pressed.nil?
      when .release?
        pressed = @pressed
        @pressed = nil
        press(pressed) if pressed && pressed == pressable_at(event)
        true
      else
        false
      end
    end

    private def pressable_at(event : Mouse) : Int32?
      spots.index { |spot| pressable?(spot) && spot.at?(event.x, event.y) }
    end

    private def press(index : Int32) : Nil
      case target = spots[index].target
      when Copy then copy(target, index)
      when Link then @on_link.try(&.call(target.url))
      end
    end

    # Copies what there is of the block at the moment.
    private def copy(target : Copy, index : Int32) : Nil
      text = target.block.copied
      route = copy(text)
      @on_copy.try(&.call(text, route))
      return if route.none?

      @copied = index
      time = @times += 1
      after(CONFIRMED) { @copied = nil if time == @times }
    end

    private def tell_link : Nil
      index = @pointed || (selected if @marked)
      url = index.try { |place| spots[place]?.try(&.target.as?(Link)).try(&.url) }
      return if url == @told

      @told = url
      @on_point_link.try(&.call(url))
    end

    # The target that has been selected, while it shows.
    private def selected : Int32?
      index = @selected
      return unless index && (spot = spots[index]?)
      index if choosable?(spot)
    end

    # With the arrows: one that shows and can be pressed.
    private def choosable?(spot : Spot) : Bool
      @shown.includes?(spot.row) && pressable?(spot)
    end

    private def pressable?(spot : Spot) : Bool
      !@on_link.nil? || spot.target.is_a?(Copy)
    end

    # In the order of the text.
    private def spots : Array(Spot)
      width = bounds.width
      lines = lines(width)
      @spots.get({@version, width}) do
        parts = {} of Target => Array(Rect)
        parts.compare_by_identity
        lines.each_with_index do |line, row|
          line.each_target { |target, x, columns| (parts[target] ||= [] of Rect) << Rect.new(x, row, columns, 1) }
        end
        parts.map { |target, rects| Spot.new(target, rects) }
      end
    end

    # The states of the few targets that are not as usual.
    private def states : Hash(Target, TargetState)
      states = {} of Target => TargetState
      states.compare_by_identity
      chosen = @marked && focused? ? selected : nil
      {@pointed, chosen, @copied}.each do |index|
        next unless index && (spot = spots[index]?)
        states[spot.target] = TargetState.new(pointed: index == @pointed, focused: index == chosen, copied: index == @copied)
      end
      states
    end

    def height_for(width : Int32) : Int32?
      lines(width).size
    end

    def draw(painter : Painter) : Nil
      painter = painter.on("markdown")
      visible = painter.visible
      lines = lines(bounds.width)
      @shown = visible.y...Math.min(visible.bottom, lines.size)
      states = self.states
      @shown.each { |row| lines[row].draw(painter, row) { |target| states[target]? || TargetState.new } }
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
