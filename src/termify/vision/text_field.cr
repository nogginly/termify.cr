require "./view"

module Termify::Vision
  Theme.register("text-field", Look.new(underline: true), focused: Look.new)

  # One line of text that can be edited. Text wider than the field scrolls sideways
  # to keep the cursor in view.
  #
  # ```
  # name = Termify::Vision::TextField.new("untitled")
  # name.on_change { |text| title.text = text }
  # name.on_submit { |text| save(text) }
  # ```
  #
  # The cursor moves by whole characters as they are seen, and Backspace and Delete
  # remove them whole, however many code points they are made of. Besides the usual
  # keys, Ctrl-A and Ctrl-E go to the start and end, and Ctrl-U and Ctrl-K delete
  # all that is before the cursor or after it.
  #
  # Its looks are the theme's section `text-field`, with the state `focused`.
  class TextField < View
    private enum Action
      Left
      Right
      Start
      Finish
      DeleteBefore
      DeleteAfter
      DeleteToStart
      DeleteToFinish
      Submit
    end

    private ACTIONS = {
      Key.new(Key::Name::Left)      => Action::Left,
      Key.new(Key::Name::Right)     => Action::Right,
      Key.new(Key::Name::Home)      => Action::Start,
      Key.new('a', Modifiers::Ctrl) => Action::Start,
      Key.new(Key::Name::End)       => Action::Finish,
      Key.new('e', Modifiers::Ctrl) => Action::Finish,
      Key.new(Key::Name::Backspace) => Action::DeleteBefore,
      Key.new(Key::Name::Delete)    => Action::DeleteAfter,
      Key.new('u', Modifiers::Ctrl) => Action::DeleteToStart,
      Key.new('k', Modifiers::Ctrl) => Action::DeleteToFinish,
      Key.new(Key::Name::Enter)     => Action::Submit,
    }

    getter text : String

    # Where the cursor is in `text`, counted in `Char`s. Always between two whole
    # characters, or at an end.
    @caret : Int32

    # How many columns of the text are hidden beyond the left edge.
    @scroll = 0

    @on_change : Proc(String, Nil)? = nil
    @on_submit : Proc(String, Nil)? = nil

    # Line breaks and tabs in *text* become spaces, and other control characters
    # are dropped, here and in whatever is typed or pasted.
    def initialize(text : String = "")
      @text = single_line(text)
      @caret = @text.size
    end

    # Replace the text, and put the cursor after it. Does not call `#on_change`.
    def text=(text : String) : String
      @text = single_line(text)
      @caret = @text.size
      scroll_to_caret
      text
    end

    # Call the block with the text each time the user changes it.
    def on_change(&block : String ->) : Nil
      @on_change = block
    end

    # Call the block with the text when Enter is pressed. Without a block, Enter is
    # left to the views around this one.
    def on_submit(&block : String ->) : Nil
      @on_submit = block
    end

    def focusable? : Bool
      true
    end

    def layout : Nil
      scroll_to_caret
    end

    def draw(painter : Painter) : Nil
      style = painter.style("text-field", focused: focused?)
      painter.fill(Rect.new(0, 0, bounds.width, 1), style)
      painter.text(-@scroll, 0, text, style)
    end

    def cursor : {Int32, Int32}?
      {width_of(text[0, @caret]) - @scroll, 0}
    end

    def handle(event : Event) : Bool
      case event
      when Key   then key(event)
      when Paste then insert(event.text)
      when Mouse then press(event)
      else            false
      end
    end

    private def key(key : Key) : Bool
      if action = ACTIONS[key]?
        act(action)
      elsif key.modifiers.none? && (char = key.code.as?(Char))
        insert(char.to_s)
      else
        false
      end
    end

    # Handled even when there is nothing to move over or delete, so that the key
    # does not go on to do something else.
    private def act(action : Action) : Bool
      case action
      in .left?             then move_to(stop_before)
      in .right?            then move_to(stop_after)
      in .start?            then move_to(0)
      in .finish?           then move_to(text.size)
      in .delete_before?    then delete(stop_before, @caret)
      in .delete_after?     then delete(@caret, stop_after)
      in .delete_to_start?  then delete(0, @caret)
      in .delete_to_finish? then delete(@caret, text.size)
      in .submit?           then submit
      end
    end

    private def submit : Bool
      block = @on_submit
      return false unless block
      block.call(text)
      true
    end

    # Put the cursor before the character pressed on, or after the last.
    private def press(event : Mouse) : Bool
      return false unless event.action.press? && event.button.left?

      column = event.x + @scroll
      move_to(stops.reverse.find(0) { |stop| width_of(text[0, stop]) <= column })
    end

    private def move_to(caret : Int32) : Bool
      @caret = caret
      scroll_to_caret
      true
    end

    # What is inserted can join the characters on either side, as an accent does, so
    # the cursor goes to the first place after it that is still between two.
    private def insert(string : String) : Bool
      string = single_line(string)
      after = @caret + string.size
      change("#{text[0, @caret]}#{string}#{text[@caret..]}", after)
    end

    private def delete(from : Int32, to : Int32) : Bool
      change("#{text[0, from]}#{text[to..]}", from)
    end

    private def change(text : String, caret : Int32) : Bool
      changed = text != @text
      @text = text
      move_to(stops.find(text.size) { |stop| stop >= caret })
      @on_change.try(&.call(text)) if changed
      true
    end

    # Every place the cursor can be, in order.
    private def stops : Array(Int32)
      stops = [0]
      text.each_grapheme { |grapheme| stops << stops.last + grapheme.to_s.size }
      stops
    end

    private def stop_before : Int32
      stops.reverse.find(0) { |stop| stop < @caret }
    end

    private def stop_after : Int32
      stops.find(text.size) { |stop| stop > @caret }
    end

    # Scroll as little as brings the cursor into view, and leave no more room after
    # the text than the cursor needs.
    private def scroll_to_caret : Nil
      width = bounds.width
      return if width.zero?

      column = width_of(text[0, @caret])
      longest = Math.max(width_of(text) + 1 - width, 0)
      @scroll = @scroll.clamp(column + 1 - width, column).clamp(0, longest)
    end

    private def width_of(string : String) : Int32
      width = 0
      Glyph.each(string) { |glyph| width += glyph.width }
      width
    end

    # `Char#control?` would not do: it is also true of the joiner inside a combined
    # emoji, and of the icons that some fonts add.
    private def single_line(string : String) : String
      String.build do |line|
        string.each_char do |char|
          if char.in?('\n', '\t')
            line << ' '
          elsif !char.ascii_control? && !char.in?('\u0080'..'\u009F')
            line << char
          end
        end
      end
    end
  end
end
