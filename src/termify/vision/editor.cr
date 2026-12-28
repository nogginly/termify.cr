module Termify::Vision
  # What a key can do in a control that edits text. See `Editor::KEYS`.
  #
  # A *word* is a run of letters and digits, so `src/main.cr` is three. Only
  # `DeleteToSpace` goes by spaces, and takes all of that at once.
  enum Editing
    Left
    Right
    WordLeft
    WordRight
    # To the ends of the line.
    Start
    Finish
    # To the ends of the row seen, where a long line takes several.
    RowStart
    RowFinish
    # To the ends of the whole text.
    TextStart
    TextFinish
    # By the rows seen.
    Up
    Down
    DeleteBefore
    DeleteAfter
    DeleteWordBefore
    DeleteWordAfter
    DeleteToSpace
    # To the ends of the line. At one already, they delete the line break there.
    DeleteToStart
    DeleteToFinish
    # Insert what was last deleted by anything larger than a character.
    PutBack
    # Put the selected text on the clipboard.
    Copy
    # Likewise, and delete it.
    Cut
    NewLine
    Submit
    # Offer what the text could go on with. See `Completion`.
    Complete
    # Search what was sent. See `History`.
    SearchHistory

    # True for what only moves the cursor. With Shift, it selects.
    def moves? : Bool
      self < DeleteBefore
    end
  end

  # A text and the cursor in it, and what editing does to them. It draws nothing, and
  # knows neither keys nor rows: a `TextInput` has one, and turns keys into `Editing`.
  #
  # The cursor moves over, and deletes, whole characters as they are seen, however
  # many code points they are made of.
  #
  # Text can be selected, from where selecting began to the cursor. Inserting replaces
  # it, any deletion deletes just that, and moving the cursor ends the selection.
  class Editor
    # What each key does in a control that edits text, unless the control is told
    # otherwise. They are the usual ones of shells, and of the terminals of macOS,
    # which send Alt-B and Alt-F for Option with an arrow.
    #
    # A key with Shift that is not here selects, if it would move the cursor without.
    #
    # Ctrl-C is left out, since it ends a program. Many terminals also send it for
    # Ctrl-Shift-C, or keep Cmd-C to themselves, and there Alt-W copies.
    #
    # Each control starts with a copy, so a change here is for the controls made
    # after it.
    KEYS = {
      Key.new(Key::Name::Left)                         => Editing::Left,
      Key.new('b', Modifiers::Ctrl)                    => Editing::Left,
      Key.new(Key::Name::Right)                        => Editing::Right,
      Key.new('f', Modifiers::Ctrl)                    => Editing::Right,
      Key.new(Key::Name::Left, Modifiers::Alt)         => Editing::WordLeft,
      Key.new(Key::Name::Left, Modifiers::Ctrl)        => Editing::WordLeft,
      Key.new('b', Modifiers::Alt)                     => Editing::WordLeft,
      Key.new(Key::Name::Right, Modifiers::Alt)        => Editing::WordRight,
      Key.new(Key::Name::Right, Modifiers::Ctrl)       => Editing::WordRight,
      Key.new('f', Modifiers::Alt)                     => Editing::WordRight,
      Key.new(Key::Name::Up)                           => Editing::Up,
      Key.new('p', Modifiers::Ctrl)                    => Editing::Up,
      Key.new(Key::Name::Down)                         => Editing::Down,
      Key.new('n', Modifiers::Ctrl)                    => Editing::Down,
      Key.new(Key::Name::Home)                         => Editing::RowStart,
      Key.new(Key::Name::End)                          => Editing::RowFinish,
      Key.new(Key::Name::Home, Modifiers::Ctrl)        => Editing::TextStart,
      Key.new(Key::Name::End, Modifiers::Ctrl)         => Editing::TextFinish,
      Key.new('a', Modifiers::Ctrl)                    => Editing::Start,
      Key.new('e', Modifiers::Ctrl)                    => Editing::Finish,
      Key.new(Key::Name::Backspace)                    => Editing::DeleteBefore,
      Key.new('h', Modifiers::Ctrl)                    => Editing::DeleteBefore,
      Key.new(Key::Name::Delete)                       => Editing::DeleteAfter,
      Key.new('d', Modifiers::Ctrl)                    => Editing::DeleteAfter,
      Key.new(Key::Name::Backspace, Modifiers::Alt)    => Editing::DeleteWordBefore,
      Key.new(Key::Name::Backspace, Modifiers::Ctrl)   => Editing::DeleteWordBefore,
      Key.new('h', Modifiers::Alt | Modifiers::Ctrl)   => Editing::DeleteWordBefore,
      Key.new(Key::Name::Delete, Modifiers::Alt)       => Editing::DeleteWordAfter,
      Key.new(Key::Name::Delete, Modifiers::Ctrl)      => Editing::DeleteWordAfter,
      Key.new('d', Modifiers::Alt)                     => Editing::DeleteWordAfter,
      Key.new('w', Modifiers::Ctrl)                    => Editing::DeleteToSpace,
      Key.new('u', Modifiers::Ctrl)                    => Editing::DeleteToStart,
      Key.new('k', Modifiers::Ctrl)                    => Editing::DeleteToFinish,
      Key.new('y', Modifiers::Ctrl)                    => Editing::PutBack,
      Key.new('c', Modifiers::Super)                   => Editing::Copy,
      Key.new('c', Modifiers::Shift | Modifiers::Ctrl) => Editing::Copy,
      Key.new('w', Modifiers::Alt)                     => Editing::Copy,
      Key.new('x', Modifiers::Super)                   => Editing::Cut,
      Key.new('x', Modifiers::Ctrl)                    => Editing::Cut,
      Key.new(Key::Name::Tab)                          => Editing::Complete,
      Key.new('r', Modifiers::Ctrl)                    => Editing::SearchHistory,
      Key.new(Key::Name::Enter)                        => Editing::Submit,
      Key.new(Key::Name::Enter, Modifiers::Shift)      => Editing::NewLine,
      Key.new(Key::Name::Enter, Modifiers::Alt)        => Editing::NewLine,
      Key.new('j', Modifiers::Ctrl)                    => Editing::NewLine,
      Key.new('j', Modifiers::Alt | Modifiers::Ctrl)   => Editing::NewLine,
    }

    # The other ways of writing a line break.
    private LINE_BREAK = /\r\n?/

    private TAB = "    "

    # Whether text selected with the mouse is copied when the button is released, in
    # every control that edits text.
    class_property? copy_on_release : Bool = true

    # What `Editing::PutBack` inserts. Shared, so that text deleted in one control
    # can be put back in another.
    @@deleted = ""

    # The editor that `@@deleted` is still being collected from.
    @@collecting : Editor? = nil

    getter text : String

    # Where the cursor is in `text`, counted in `Char`s. Always between two whole
    # characters, or at an end.
    getter caret : Int32

    # Where selecting began, or nil when nothing is being selected.
    @anchor : Int32? = nil

    # Every place the cursor can be, for the text it was last asked about.
    @stops = Memo(String, Array(Int32)).new

    # With *multiline* a line break stays one, and a tab becomes four spaces. Otherwise
    # each becomes a space. Other control characters are dropped, here and in whatever is
    # inserted.
    def initialize(text : String = "", *, @multiline : Bool = false)
      @text = clean(text)
      @caret = @text.size
    end

    # Replace the text, and put the cursor after it.
    def text=(text : String) : String
      stop_collecting
      @anchor = nil
      @text = clean(text)
      @caret = @text.size
      text
    end

    # Put the cursor at *caret*, or at the first place after it that is between two
    # whole characters. Nothing is selected then.
    def caret=(caret : Int32) : Int32
      stop_collecting
      @anchor = nil
      place(caret)
    end

    # Put the cursor likewise, and select what is between there and where selecting
    # began. That is where the cursor was, unless something is selected already.
    def select_to(caret : Int32) : Nil
      stop_collecting
      @anchor ||= @caret
      place(caret)
    end

    # Select what is between *from* and *to*, and put the cursor at *to*. Each is moved
    # to the first place after it that is between two whole characters.
    def select_between(from : Int32, to : Int32) : Nil
      stop_collecting
      @anchor = place(from)
      place(to)
    end

    # Select nothing, and leave the cursor where it is.
    def deselect : Nil
      @anchor = nil
    end

    # What is selected, as offsets into `text`, or nil for nothing.
    def selection : Range(Int32, Int32)?
      anchor = @anchor
      return if anchor.nil? || anchor == caret
      first, last = {anchor, caret}.minmax
      first...last
    end

    # The selected text, or nil for none.
    def selected_text : String?
      selection.try { |range| text[range] }
    end

    # Insert *string* at the cursor, or in place of what is selected, and put the
    # cursor after it.
    #
    # What is inserted can join the characters on either side, as an accent does.
    # The cursor then goes after what they have become.
    def insert(string : String) : Nil
      stop_collecting
      delete_selection
      string = clean(string)
      after = @caret + string.size
      @text = "#{text[0, @caret]}#{string}#{text[@caret..]}"
      place(after)
    end

    # Do what *action* says. `Submit`, `Copy`, `Complete`, `SearchHistory`, `Up` and `Down` are
    # for the control, and do nothing here. `Cut` only deletes, and the ends of a row are those of the line.
    def act(action : Editing) : Nil
      if action.moves?
        move(action)
      elsif action.submit? || action.copy? || action.complete?
        nil
      elsif action.put_back?
        insert(@@deleted)
      elsif action.new_line?
        insert("\n")
      elsif anchor = selection && @anchor
        collect_to(anchor)
      else
        delete(action)
      end
    end

    # Move the cursor as *action* says, and select what it moves over.
    def select(action : Editing) : Nil
      select_to(target(action))
    end

    # Left and Right go to that end of what is selected, if anything is.
    private def move(action : Editing) : Nil
      range = selection
      self.caret = if range && action.left?
                     range.begin
                   elsif range && action.right?
                     range.end
                   else
                     target(action)
                   end
    end

    private def delete(action : Editing) : Nil
      case action
      when .cut?                           then nil
      when .delete_before?, .delete_after? then delete_to(target(action))
      else                                      collect_to(target(action))
      end
    end

    # Every place the cursor can be, in order.
    def stops : Array(Int32)
      @stops.get(text) do
        stops = [0]
        text.each_grapheme { |grapheme| stops << stops.last + grapheme.to_s.size }
        stops
      end
    end

    # The nearest place before *caret* that the cursor can be, or the start.
    def stop_before(caret : Int32) : Int32
      following = stops.bsearch_index { |stop| stop >= caret } || stops.size
      stops[Math.max(following - 1, 0)]
    end

    # The nearest place after *caret* that the cursor can be, or the end.
    def stop_after(caret : Int32) : Int32
      stops.bsearch { |stop| stop > caret } || text.size
    end

    # Where *action* moves the cursor to. For one that deletes, that is the other end
    # of what it deletes.
    private def target(action : Editing) : Int32
      case action
      when .left?, .delete_before?           then stop_before(caret)
      when .right?, .delete_after?           then stop_after(caret)
      when .word_left?, .delete_word_before? then before { |char| word?(char) }
      when .word_right?, .delete_word_after? then after { |char| word?(char) }
      when .delete_to_space?                 then before { |char| !char.whitespace? }
      when .delete_to_start?                 then line_start == caret ? stop_before(caret) : line_start
      when .delete_to_finish?                then line_finish == caret ? stop_after(caret) : line_finish
      else                                        far_target(action)
      end
    end

    private def far_target(action : Editing) : Int32
      case action
      when .start?, .row_start?   then line_start
      when .finish?, .row_finish? then line_finish
      when .text_start?           then 0
      when .text_finish?          then text.size
      else                             caret
      end
    end

    private def line_start : Int32
      return 0 if caret.zero?
      text.rindex('\n', caret - 1).try(&.succ) || 0
    end

    private def line_finish : Int32
      text.index('\n', caret) || text.size
    end

    private def word?(char : Char) : Bool
      char.letter? || char.number?
    end

    # The start of the nearest run before the cursor of characters that the block
    # accepts, or the start of the text. A character is judged by its first code point.
    private def before(& : Char -> Bool) : Int32
      chars = text.chars
      start = 0
      inside = false
      stops.reverse_each do |stop|
        next if stop >= caret
        accepted = yield chars[stop]
        break if inside && !accepted
        inside = accepted
        start = stop
      end
      inside ? start : 0
    end

    # The end of the nearest run after the cursor of characters that the block
    # accepts, or the end of the text.
    private def after(& : Char -> Bool) : Int32
      chars = text.chars
      inside = false
      stops.each do |stop|
        next if stop < caret || stop == text.size
        accepted = yield chars[stop]
        return stop if inside && !accepted
        inside = accepted
      end
      text.size
    end

    private def delete_selection : Nil
      anchor = @anchor
      delete_to(anchor) if anchor
    end

    # Delete what is between the cursor and *stop*, and return it.
    private def delete_to(stop : Int32) : String
      stop_collecting
      @anchor = nil
      from, to = {caret, stop}.minmax
      gone = text[from...to]
      @text = "#{text[0, from]}#{text[to..]}"
      place(from)
      gone
    end

    # Delete likewise, and keep it to be put back. Deletions that follow one another
    # are put back together, in the order they had in the text.
    private def collect_to(stop : Int32) : Nil
      return if stop == caret

      kept = collecting? ? @@deleted : ""
      backwards = stop < caret
      gone = delete_to(stop)
      @@deleted = backwards ? "#{gone}#{kept}" : "#{kept}#{gone}"
      @@collecting = self
    end

    private def collecting? : Bool
      same?(@@collecting)
    end

    private def stop_collecting : Nil
      @@collecting = nil if collecting?
    end

    private def place(caret : Int32) : Int32
      @caret = stops.bsearch { |stop| stop >= caret } || text.size
    end

    private def clean(string : String) : String
      string = string.gsub(LINE_BREAK, '\n')
      String.build do |line|
        string.each_char do |char|
          case char
          when '\n' then line << (@multiline ? '\n' : ' ')
          when '\t' then line << (@multiline ? TAB : " ")
          else           line << char unless Glyph.control?(char)
          end
        end
      end
    end
  end
end
