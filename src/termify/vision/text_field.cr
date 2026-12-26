require "./editor"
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
  # remove them whole, however many code points they are made of. The keys are those
  # of `Editor::KEYS`, and can be changed for one field:
  #
  # ```
  # name.keys.delete(Termify::Vision::Key.new('d', :ctrl))
  # ```
  #
  # Its looks are the theme's section `text-field`, with the state `focused`.
  class TextField < View
    # What each key does here. A key that is not in it, and is not a plain character,
    # is left to the views around this one.
    getter keys : Hash(Key, Editing) = Editor::KEYS.dup

    @editor : Editor

    # How many columns of the text are hidden beyond the left edge.
    @scroll = 0

    @on_change : Proc(String, Nil)? = nil
    @on_submit : Proc(String, Nil)? = nil

    # Line breaks and tabs in *text* become spaces, and other control characters
    # are dropped, here and in whatever is typed or pasted.
    def initialize(text : String = "")
      @editor = Editor.new(text)
    end

    def text : String
      @editor.text
    end

    # Replace the text, and put the cursor after it. Does not call `#on_change`.
    def text=(text : String) : String
      @editor.text = text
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

    def height_for(width : Int32) : Int32?
      1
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
      {caret_column - @scroll, 0}
    end

    def handle(event : Event) : Bool
      case event
      when Key   then key(event)
      when Paste then edit(&.insert(event.text))
      when Mouse then press(event)
      else            false
      end
    end

    private def key(key : Key) : Bool
      if action = keys[key]?
        action.submit? ? submit : edit(&.act(action))
      elsif key.modifiers.none? && (char = key.code.as?(Char))
        edit(&.insert(char.to_s))
      else
        false
      end
    end

    # Handled even when there is nothing to move over or delete, so that the key
    # does not go on to do something else.
    private def edit(& : Editor ->) : Bool
      before = text
      yield @editor
      scroll_to_caret
      @on_change.try(&.call(text)) unless text == before
      true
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
      stop = @editor.stops.reverse.find(0) { |place| Glyph.width_of(text[0, place]) <= column }
      edit(&.caret=(stop))
    end

    private def caret_column : Int32
      Glyph.width_of(text[0, @editor.caret])
    end

    # Scroll as little as brings the cursor into view, and leave no more room after
    # the text than the cursor needs.
    private def scroll_to_caret : Nil
      width = bounds.width
      return if width.zero?

      column = caret_column
      longest = Math.max(Glyph.width_of(text) + 1 - width, 0)
      @scroll = @scroll.clamp(column + 1 - width, column).clamp(0, longest)
    end
  end
end
