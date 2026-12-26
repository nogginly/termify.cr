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
    Start
    Finish
    DeleteBefore
    DeleteAfter
    DeleteWordBefore
    DeleteWordAfter
    DeleteToSpace
    DeleteToStart
    DeleteToFinish
    # Insert what was last deleted by anything larger than a character.
    PutBack
    # Put the selected text on the clipboard.
    Copy
    # Likewise, and delete it.
    Cut
    Submit

    # True for what only moves the cursor. With Shift, it selects.
    def moves? : Bool
      left? || right? || word_left? || word_right? || start? || finish?
    end
  end

  # A line of text and the cursor in it, and what editing does to them. It draws
  # nothing and knows no keys: a control such as `TextField` has one, and turns keys
  # into `Editing`.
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
      Key.new(Key::Name::Home)                         => Editing::Start,
      Key.new('a', Modifiers::Ctrl)                    => Editing::Start,
      Key.new(Key::Name::End)                          => Editing::Finish,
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
      Key.new(Key::Name::Enter)                        => Editing::Submit,
    }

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

    # Line breaks and tabs in *text* become spaces, and other control characters
    # are dropped, here and in whatever is inserted.
    def initialize(text : String = "")
      @text = single_line(text)
      @caret = @text.size
    end

    # Replace the text, and put the cursor after it.
    def text=(text : String) : String
      stop_collecting
      @anchor = nil
      @text = single_line(text)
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
      string = single_line(string)
      after = @caret + string.size
      @text = "#{text[0, @caret]}#{string}#{text[@caret..]}"
      place(after)
    end

    # Do what *action* says. `Submit` and `Copy` are for the control, and do nothing
    # here. `Cut` only deletes.
    def act(action : Editing) : Nil
      if action.moves?
        move(action)
      elsif action.submit? || action.copy?
        nil
      elsif action.put_back?
        insert(@@deleted)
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
      stops = [0]
      text.each_grapheme { |grapheme| stops << stops.last + grapheme.to_s.size }
      stops
    end

    # Where *action* moves the cursor to. For one that deletes, that is the other end
    # of what it deletes.
    private def target(action : Editing) : Int32
      case action
      when .left?, .delete_before?           then stops.reverse.find(0) { |stop| stop < caret }
      when .right?, .delete_after?           then stops.find(text.size) { |stop| stop > caret }
      when .word_left?, .delete_word_before? then before { |char| word?(char) }
      when .word_right?, .delete_word_after? then after { |char| word?(char) }
      when .delete_to_space?                 then before { |char| !char.whitespace? }
      when .start?, .delete_to_start?        then 0
      when .finish?, .delete_to_finish?      then text.size
      else                                        caret
      end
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
      @caret = stops.find(text.size) { |stop| stop >= caret }
    end

    private def single_line(string : String) : String
      String.build do |line|
        string.each_char do |char|
          if char.in?('\n', '\t')
            line << ' '
          elsif !Glyph.control?(char)
            line << char
          end
        end
      end
    end
  end
end
