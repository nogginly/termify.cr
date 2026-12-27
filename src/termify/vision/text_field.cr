require "./text_input"

module Termify::Vision
  Theme.register("text-field", Look.new(underline: true), focused: Look.new)

  # One line of text that can be edited. Text wider than the field scrolls sideways
  # to keep the cursor in view. For its keys and the mouse, see `TextInput`.
  #
  # ```
  # name = Termify::Vision::TextField.new("untitled")
  # name.on_change { |text| title.text = text }
  # name.on_submit { |text| save(text) }
  # ```
  #
  # Its looks are the theme's section `text-field`, with the state `focused`, and
  # `text-selection` for what is selected.
  class TextField < TextInput
    # How many columns of the text are hidden beyond the left edge.
    @scroll = 0

    # Line breaks and tabs in *text* become spaces, and other control characters
    # are dropped, here and in whatever is typed or pasted.
    def initialize(text : String = "")
      super(Editor.new(text))
    end

    def height_for(width : Int32) : Int32?
      1
    end

    def layout : Nil
      caret_moved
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

    # None while text is selected. The cursor would be on the character after the
    # selection, and look like part of it.
    def cursor : {Int32, Int32}?
      {caret_column - @scroll, 0} unless @editor.selection
    end

    private def uses?(action : Editing) : Bool
      !(action.up? || action.down? || action.new_line?)
    end

    private def stop_at(x : Int32, y : Int32) : Int32
      column = x + @scroll
      @editor.stops.reverse.find(0) { |place| Glyph.width_of(text[0, place]) <= column }
    end

    private def caret_column : Int32
      Glyph.width_of(text[0, @editor.caret])
    end

    # Scroll as little as brings the cursor into view, and leave no more room after
    # the text than the cursor needs.
    private def caret_moved : Nil
      width = bounds.width
      return if width.zero?

      column = caret_column
      longest = Math.max(Glyph.width_of(text) + 1 - width, 0)
      @scroll = @scroll.clamp(column + 1 - width, column).clamp(0, longest)
    end
  end
end
