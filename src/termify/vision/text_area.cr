require "./text_input"

module Termify::Vision
  Theme.register("text-area", Look.new(underline: true), focused: Look.new)

  # Several lines of text that can be edited. A line that is too long goes on in the next
  # row. For its keys and the mouse, see `TextInput`.
  #
  # Enter submits, and Shift-Enter, Alt-Enter and Ctrl-J start a new line. Not every
  # terminal tells Shift-Enter from Enter. For notes rather than a prompt, change that:
  #
  # ```
  # notes.keys[Termify::Vision::Key.new(Termify::Vision::Key::Name::Enter)] = Termify::Vision::Editing::NewLine
  # ```
  #
  # Up and Down go by the rows seen. Up in the first row and Down in the last are left to
  # the views around this one, which can put another text in, as from a history.
  #
  # It is as high as its text needs, and does not scroll. Put it in a `ScrollView`, which
  # keeps the row with the cursor in sight:
  #
  # ```
  # prompt = Termify::Vision::TextArea.new
  # prompt.on_submit { |text| send(text) }
  # view = Termify::Vision::ScrollView.new(prompt, max_height: 6)
  # ```
  #
  # Its looks are the theme's section `text-area`, with the state `focused`, and
  # `text-selection` for what is selected.
  class TextArea < TextInput
    # Where each row starts.
    @starts = Memo({String, Int32}, Array(Int32)).new

    # The column that Up and Down keep to, past rows that are too short for it.
    @column : Int32? = nil

    # Tabs in *text* become four spaces, and other control characters but line breaks are
    # dropped, here and in whatever is typed or pasted.
    def initialize(text : String = "")
      super(Editor.new(text, multiline: true))
    end

    def height_for(width : Int32) : Int32?
      starts(width).size
    end

    # The text may wrap differently now.
    def layout : Nil
      caret_moved
    end

    # Also while text is selected, when there is no cursor.
    def focus_row : Int32?
      row_of(@editor.caret)
    end

    # None while text is selected, as in `TextField#cursor`.
    #
    # Spaces at the end of a row can go beyond the edge, and the cursor then stays there.
    def cursor : {Int32, Int32}?
      return if @editor.selection
      {Math.min(caret_column, Math.max(bounds.width - 1, 0)), row_of(@editor.caret)}
    end

    def draw(painter : Painter) : Nil
      style = painter.style("text-area", focused: focused?)
      selected = painter.style("text-selection")
      painter.fill(style: style)
      visible = painter.visible
      (visible.y...Math.min(visible.y + visible.height, starts.size)).each do |row|
        painter.text(0, row, text[starts[row]...finish(row)], style)
        draw_selection(painter, row, selected)
      end
    end

    # A line break that is selected shows as a space, or an empty line would not show.
    private def draw_selection(painter : Painter, row : Int32, style : Style) : Nil
      range = @editor.selection
      return unless range

      first = Math.max(range.begin, starts[row])
      last = Math.min(range.end, starts[row + 1]? || text.size)
      return unless first < last

      left = Glyph.width_of(text[starts[row]...first])
      painter.text(left, row, text[first...last].sub('\n', ' '), style)
    end

    private def uses?(action : Editing) : Bool
      row = row_of(@editor.caret)
      case action
      when .up?   then row > 0
      when .down? then row < starts.size - 1
      else             true
      end
    end

    private def move(action : Editing, selecting : Bool) : Bool
      column = @column || caret_column
      stop = destination(action, column)
      return super unless stop

      selecting ? edit(&.select_to(stop)) : edit(&.caret=(stop))
      @column = column if action.up? || action.down?
      true
    end

    # Where *action* goes, for those that depend on the rows. From the first row up is the
    # start of the text, and from the last down is its end.
    private def destination(action : Editing, column : Int32) : Int32?
      row = row_of(@editor.caret)
      case action
      when .up?         then row.zero? ? 0 : stop_in(row - 1, column)
      when .down?       then row == starts.size - 1 ? text.size : stop_in(row + 1, column)
      when .row_start?  then starts[row]
      when .row_finish? then last_stop(row)
      end
    end

    # Also tells the groups around this view, so that a `ScrollView` brings the cursor into
    # sight. The router does that for keys, but not when the text is replaced, or when the
    # pointer is dragged past the edge.
    private def caret_moved : Nil
      @column = nil
      return unless focused?

      group = parent
      while group
        group.input_used
        group = group.parent
      end
    end

    private def stop_at(x : Int32, y : Int32) : Int32
      stop_in(y.clamp(0, starts.size - 1), x)
    end

    # The last place in *row* that is at *column* or before it.
    private def stop_in(row : Int32, column : Int32) : Int32
      start = starts[row]
      stop = start
      width = 0
      text[start...last_stop(row)].each_grapheme do |grapheme|
        width += Glyph.width_of(grapheme.to_s)
        break if width > column
        stop += grapheme.to_s.size
      end
      stop
    end

    # The last place in *row*: the end of its line, or before the last character when the
    # line goes on, as the place after that is the start of the next row.
    private def last_stop(row : Int32) : Int32
      following = starts[row + 1]?
      following ? @editor.stop_before(following) : text.size
    end

    # The end of what is drawn in *row*, without the line break.
    private def finish(row : Int32) : Int32
      following = starts[row + 1]?
      return text.size unless following
      text[following - 1] == '\n' ? following - 1 : following
    end

    private def row_of(place : Int32) : Int32
      following = starts.bsearch_index { |start| start > place }
      (following || starts.size) - 1
    end

    private def caret_column : Int32
      caret = @editor.caret
      Glyph.width_of(text[starts[row_of(caret)]...caret])
    end

    # One column is kept for the cursor after a full row.
    private def starts(width : Int32 = bounds.width) : Array(Int32)
      @starts.get({text, width}) { Wrap.starts(text, Math.max(width - 1, 1)) }
    end
  end
end
