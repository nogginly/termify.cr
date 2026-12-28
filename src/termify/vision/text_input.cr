require "./completion_menu"
require "./editor"
require "./history"
require "./view"

module Termify::Vision
  Theme.register("text-selection", Look.new(reverse: true))

  # What controls that edit text have in common: `TextField` for one line, and
  # `TextArea` for several.
  #
  # The cursor moves by whole characters as they are seen, and Backspace and Delete
  # remove them whole, however many code points they are made of. The keys are those
  # of `Editor::KEYS`, and can be changed for one control:
  #
  # ```
  # name.keys.delete(Termify::Vision::Key.new('d', :ctrl))
  # ```
  #
  # Shift with a key that moves the cursor selects text, and so does dragging, which
  # copies it when the button is released, unless `Editor.copy_on_release?` is false.
  # The selection ends when the control loses the focus. It has the look of the theme's
  # section `text-selection`.
  #
  # Parts of the text can have a look of their own, from a section of the theme that the
  # application registers. See `#highlight`.
  abstract class TextInput < View
    # What each key does here. A key that is not in it, and is not a plain character,
    # is left to the views around this one, and so is one with no use here.
    getter keys : Hash(Key, Editing) = Editor::KEYS.dup

    # Where Up and Down go when there is no row for them to move to, and what Ctrl-R searches,
    # or nil for neither.
    property history : History? = nil

    # What Tab offers, or nil to leave Tab to go to the next view.
    property completion : Completion? = nil

    @editor : Editor

    private getter menu : CompletionMenu { CompletionMenu.new { take } }

    # What the key for `Editing::SearchHistory` opens, Ctrl-R.
    getter history_search : HistorySearch { HistorySearch.new { |index| recall(index) } }

    # Each says which parts of the text it is given have a look, and the section it is in.
    @highlighters = [] of Proc(String, Array({Range(Int32, Int32), String}))

    # The parts of the text that have a look, for the text and number of highlighters they
    # were last worked out for.
    @parts = Memo({String, Int32}, Array({Range(Int32, Int32), String})).new

    # The place before the character that the mouse was pressed on.
    @pressed = 0

    # Where on the screen the mouse last was while its button was down.
    @pointer : {Int32, Int32} = {0, 0}

    @on_change : Proc(String, Nil)? = nil
    @on_submit : Proc(String, Nil)? = nil

    def initialize(@editor : Editor)
    end

    # The place before the character at this position, or after the last in its row.
    private abstract def stop_at(x : Int32, y : Int32) : Int32

    # Where the place *stop* is in this view.
    private abstract def position_of(stop : Int32) : {Int32, Int32}

    # Whether *action* can do something here. When it cannot, its key is left alone.
    private abstract def uses?(action : Editing) : Bool

    def text : String
      @editor.text
    end

    # Replace the text, and put the cursor after it. Does not call `#on_change`.
    def text=(text : String) : String
      @editor.text = text
      close_popups
      caret_moved
      text
    end

    # Insert *text* at the cursor, or in place of what is selected, as if pasted.
    def insert(text : String) : Nil
      edit(&.insert(text))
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

    # Give what matches *pattern* the look of *section*, which must be registered. Only the
    # way it is drawn changes, and not the text.
    #
    # ```
    # Termify::Vision::Theme.register("prompt-path", Termify::Vision::Look.new(fg: :cyan))
    # prompt.highlight(/(?<!\S)\.\/\S+/, "prompt-path")
    # ```
    #
    # A colour that the section leaves unset is that of the control. Where two parts overlap,
    # the one from the later call shows.
    def highlight(pattern : Regex, section : String) : Nil
      highlight(pattern) { section }
    end

    # Likewise, with a block that says which section, or nil for none. It is given what matched.
    #
    # ```
    # prompt.highlight(/\A\/\w+/) { |name| commands.has_key?(name) ? "prompt-command" : "prompt-mistake" }
    # ```
    #
    # The block is called when the text has changed, before the next frame, so it must be fast.
    def highlight(pattern : Regex, &block : String -> String?) : Nil
      highlight do |text|
        text.scan(pattern).compact_map do |match|
          block.call(match[0]).try { |section| {match.begin(0)...match.end(0), section} }
        end
      end
    end

    # Likewise, with a block that is given the whole text, and returns the parts, as ranges of
    # `Char`s, with the section for each.
    def highlight(&block : String -> Array({Range(Int32, Int32), String})) : Nil
      @highlighters << block
    end

    def focusable? : Bool
      true
    end

    def focus_changed(focused : Bool) : Nil
      return if focused
      @editor.deselect
      close_popups
    end

    private def close_popups : Nil
      @menu.try(&.close)
      @history_search.try(&.close)
    end

    private def searching? : Bool
      @history_search.try(&.open?) || false
    end

    # The search of the history, or the list of a completion. That is beneath the start of what
    # it would replace.
    def popup : Popup?
      row = position_of(@editor.caret).last
      return history_search.popup(row, bounds.width) if searching?
      return unless offer = menu.offer

      column, start_row = position_of(@editor.caret - offer.replaces)
      column = start_row == row ? Math.max(column, 0) : 0
      Popup.new(menu, x: column, y: row, width: menu.width, height: menu.height, section: "completion") { menu.close }
    end

    def handle(event : Event) : Bool
      case event
      when Key   then key(event)
      when Paste then searching? ? history_search.handle(event) : edit(&.insert(event.text))
      when Mouse then mouse(event)
      else            false
      end
    end

    # Draw the text from *first* to *past* on *row*, beginning in column *x*, with its
    # highlights and then what is selected over it. A line break shows as a space, or an empty
    # line that is selected would not show.
    private def draw_text(painter : Painter, x : Int32, row : Int32, first : Int32, past : Int32, style : Style) : Nil
      draw_part(painter, x, row, first, first...past, style)
      parts.each do |range, section|
        next unless range.begin < past && range.end > first
        part = Math.max(range.begin, first)...Math.min(range.end, past)
        draw_part(painter, x, row, first, part, over(style, section, painter.theme))
      end
      return unless selected = @editor.selection

      part = Math.max(selected.begin, first)...Math.min(selected.end, past)
      draw_part(painter, x, row, first, part, painter.style("text-selection"))
    end

    private def draw_part(painter : Painter, x : Int32, row : Int32, first : Int32, part : Range(Int32, Int32), style : Style) : Nil
      return unless part.begin < part.end
      x += Glyph.width_of(text[first...part.begin])
      painter.text(x, row, text[part].sub('\n', ' '), style)
    end

    # The look of *section* over *style*. It keeps the attributes of *style*, or the line under
    # a control would have gaps.
    private def over(style : Style, section : String, theme : Theme) : Style
      part = theme.style(section, style)
      part.copy_with(attrs: part.attrs | (style.attrs & ~Style::Attr::Reverse))
    end

    # The parts that have a look, each of whole characters.
    private def parts : Array({Range(Int32, Int32), String})
      @parts.get({text, @highlighters.size}) do
        @highlighters.flat_map(&.call(text)).compact_map do |range, section|
          past = range.excludes_end? ? range.end : range.end + 1
          next unless 0 <= range.begin < past
          {@editor.stop_before(range.begin + 1)...@editor.stop_after(past - 1), section}
        end
      end
    end

    # Called after the text or the place of the cursor in it may have changed.
    private def caret_moved : Nil
    end

    # Move the cursor as *action* says, and with *selecting* select what it moves over.
    private def move(action : Editing, selecting : Bool) : Bool
      selecting ? edit(&.select(action)) : edit(&.act(action))
    end

    # While the search is open this only gets what that has no use for.
    private def key(key : Key) : Bool
      action = keys[key]?
      return !!action.try(&.search_history?) && search_history if searching?

      if action
        uses?(action) ? act(action) : browse(action)
      elsif action = shifted(key)
        move(action, selecting: true)
      elsif key.modifiers.none? && (char = key.code.as?(Char))
        edit(&.insert(char.to_s))
      else
        false
      end
    end

    private def act(action : Editing) : Bool
      case action
      when .submit?         then submit
      when .search_history? then search_history
      when .complete?       then complete
      when .copy?           then copy_selection
      when .cut?            then copy_selection && edit(&.act(action))
      when .moves?          then move(action, selecting: false)
      else                       edit(&.act(action))
      end
    end

    # Put another entry in, with the cursor in the row that the same key goes on from: the
    # first for Up, and the last for Down. False at either end of the history.
    private def browse(action : Editing) : Bool
      entry = case action
              when .up?   then history.try(&.back(text))
              when .down? then history.try(&.forward(text))
              end
      return false unless entry
      edit(&.text=(entry))
      menu.close
      return true unless action.up?

      move(Editing::TextStart, selecting: false)
      move(Editing::RowFinish, selecting: false)
    end

    # Open the search, or go on to the next match when it is open. False without a history.
    private def search_history : Bool
      return false unless history = @history
      if searching?
        history_search.older
      else
        menu.close
        history_search.open(history)
      end
      true
    end

    # Put entry *index* in, with the cursor after it, so that Down goes on from there.
    private def recall(index : Int32) : Nil
      history_search.close
      return unless entry = history.try(&.go_to(index, text))
      edit(&.text=(entry))
      menu.close
    end

    # The movement by which *key*, which has Shift, selects.
    private def shifted(key : Key) : Editing?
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
      caret_moved
      if text == before
        menu.close
      else
        suggest
        @on_change.try(&.call(text))
      end
      true
    end

    # Open the list for what has just been typed, or change what is in it.
    private def suggest : Nil
      offer_from(typing: true) || menu.close
    end

    private def offer_from(typing : Bool) : Bool
      typed = text[0, @editor.caret]
      offer, source = completion.try(&.ask(typed, typing, menu.source)) || return false
      replaces = offer.replaces.clamp(0, typed.size)
      menu.open(offer.copy_with(replaces: replaces), source, typed[typed.size - replaces..])
      true
    end

    # Open the list, or go on with the one that is open. False when there is nothing to offer,
    # so that Tab goes to the next view.
    private def complete : Bool
      open = menu.open?
      return false unless open || offer_from(typing: false)

      if menu.offer.try(&.entries.one?)
        take
      elsif longer?(menu.common)
        put_in(menu.common)
      elsif open
        take
      end
      true
    end

    # Whether *common* goes on from what is typed.
    private def longer?(common : String) : Bool
      common.size > menu.typed.size && common.starts_with?(menu.typed)
    end

    # Put the selected entry in, and close the list, unless the entry leads to another.
    private def take : Nil
      return unless entry = menu.selected

      leads_on = entry.more? && entry.text != menu.typed
      put_in(entry.text) unless entry.text == menu.typed
      menu.close unless leads_on
    end

    # Replace what the offer is for with *string*. The list stays with the same source.
    private def put_in(string : String) : Nil
      return unless offer = menu.offer
      caret = @editor.caret
      edit do |editor|
        editor.select_between(caret - offer.replaces, caret)
        editor.insert(string)
      end
    end

    private def submit : Bool
      block = @on_submit
      return false unless block
      menu.close
      block.call(text)
      true
    end

    # A press puts the cursor, and dragging from there selects.
    private def mouse(event : Mouse) : Bool
      return false unless event.button.left?

      case event.action
      when .press?   then press(event)
      when .drag?    then drag(event)
      when .release? then release(event)
      else                false
      end
    end

    private def press(event : Mouse) : Bool
      close_popups
      @pointer = on_screen(event)
      @pressed = stop_at(event.x, event.y)
      edit(&.caret=(@pressed))
    end

    # Select from the character pressed on to the one the pointer is on, both included:
    # a terminal says which character that is, and not between which two. Nothing is
    # selected until the pointer has left the first.
    private def drag(event : Mouse) : Bool
      @pointer = on_screen(event)
      stop = stop_at(event.x, event.y)
      return true if stop == @pressed && @editor.selection.nil?

      if stop < @pressed
        edit(&.select_between(past(@pressed), stop))
      else
        edit(&.select_between(@pressed, past(stop)))
      end
    end

    # The place after the character at *stop*. At the end of a line there is none under the
    # pointer, and the line break is not taken for one.
    private def past(stop : Int32) : Int32
      text[stop]? == '\n' ? stop : @editor.stop_after(stop)
    end

    # The button can be released on a character that no drag was reported for. Where one
    # was, dragging again could go further, as the text may have scrolled since.
    private def release(event : Mouse) : Bool
      drag(event) unless on_screen(event) == @pointer
      copy_selection if Editor.copy_on_release?
      true
    end

    private def on_screen(event : Mouse) : {Int32, Int32}
      x, y = origin
      {event.x + x, event.y + y}
    end
  end
end
