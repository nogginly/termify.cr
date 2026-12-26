require "./editor"
require "./view"

module Termify::Vision
  Theme.register("text-field", Look.new(underline: true), focused: Look.new)
  Theme.register("text-selection", Look.new(reverse: true))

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
  # Shift with a key that moves the cursor selects text, and so does dragging, which
  # copies it when the button is released, unless `Editor.copy_on_release?` is false.
  # The selection ends when the field loses the focus.
  #
  # Its looks are the theme's section `text-field`, with the state `focused`, and
  # `text-selection` for what is selected.
  class TextField < View
    # What each key does here. A key that is not in it, and is not a plain character,
    # is left to the views around this one.
    getter keys : Hash(Key, Editing) = Editor::KEYS.dup

    @editor : Editor

    # How many columns of the text are hidden beyond the left edge.
    @scroll = 0

    # The place before the character that the mouse was pressed on.
    @pressed = 0

    # The column the mouse was last at while its button was down.
    @pointer = 0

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
      draw_selection(painter)
    end

    private def draw_selection(painter : Painter) : Nil
      range = @editor.selection
      return unless range
      left = Glyph.width_of(text[0, range.begin]) - @scroll
      painter.text(left, 0, text[range], painter.style("text-selection"))
    end

    def focus_changed(focused : Bool) : Nil
      @editor.deselect unless focused
    end

    # None while text is selected. The cursor would be on the character after the
    # selection, and look like part of it.
    def cursor : {Int32, Int32}?
      {caret_column - @scroll, 0} unless @editor.selection
    end

    def handle(event : Event) : Bool
      case event
      when Key   then key(event)
      when Paste then edit(&.insert(event.text))
      when Mouse then mouse(event)
      else            false
      end
    end

    private def key(key : Key) : Bool
      if action = keys[key]?
        act(action)
      elsif action = selecting(key)
        edit(&.select(action))
      elsif key.modifiers.none? && (char = key.code.as?(Char))
        edit(&.insert(char.to_s))
      else
        false
      end
    end

    private def act(action : Editing) : Bool
      case action
      when .submit? then submit
      when .copy?   then copy_selection
      when .cut?    then copy_selection && edit(&.act(action))
      else               edit(&.act(action))
      end
    end

    # The movement by which *key*, which has Shift, selects.
    private def selecting(key : Key) : Editing?
      return unless key.modifiers.shift?
      action = keys[Key.new(key.code, key.modifiers & ~Modifiers::Shift)]?
      action if action.try(&.moves?)
    end

    # False when nothing is selected, so that the key is left to the views around.
    private def copy_selection : Bool
      selected = @editor.selected_text
      return false unless selected
      copy(selected)
      true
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

    # A press puts the cursor, and dragging from there selects.
    private def mouse(event : Mouse) : Bool
      return false unless event.button.left?

      case event.action
      when .press?   then press(event.x)
      when .drag?    then drag(event.x)
      when .release? then release(event.x)
      else                false
      end
    end

    private def press(column : Int32) : Bool
      @pointer = column
      @pressed = stop_at(column)
      edit(&.caret=(@pressed))
    end

    # Select from the character pressed on to the one the pointer is on, both included:
    # a terminal says which character that is, and not between which two. Nothing is
    # selected until the pointer has left the first.
    private def drag(column : Int32) : Bool
      @pointer = column
      stop = stop_at(column)
      return true if stop == @pressed && @editor.selection.nil?

      if stop < @pressed
        edit(&.select_between(stop_after(@pressed), stop))
      else
        edit(&.select_between(@pressed, stop_after(stop)))
      end
    end

    private def stop_after(stop : Int32) : Int32
      @editor.stops.find(text.size) { |place| place > stop }
    end

    # The button can be released on a character that no drag was reported for. Where one
    # was, dragging again could go further, as the text may have scrolled since.
    private def release(column : Int32) : Bool
      drag(column) unless column == @pointer
      copy_selection if Editor.copy_on_release?
      true
    end

    # The place before the character in this column, or after the last.
    private def stop_at(column : Int32) : Int32
      column += @scroll
      @editor.stops.reverse.find(0) { |place| Glyph.width_of(text[0, place]) <= column }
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
