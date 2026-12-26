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
    Submit
  end

  # A line of text and the cursor in it, and what editing does to them. It draws
  # nothing and knows no keys: a control such as `TextField` has one, and turns keys
  # into `Editing`.
  #
  # The cursor moves over, and deletes, whole characters as they are seen, however
  # many code points they are made of.
  class Editor
    # What each key does in a control that edits text, unless the control is told
    # otherwise. They are the usual ones of shells, and of the terminals of macOS,
    # which send Alt-B and Alt-F for Option with an arrow.
    #
    # Each control starts with a copy, so a change here is for the controls made
    # after it.
    KEYS = {
      Key.new(Key::Name::Left)                       => Editing::Left,
      Key.new('b', Modifiers::Ctrl)                  => Editing::Left,
      Key.new(Key::Name::Right)                      => Editing::Right,
      Key.new('f', Modifiers::Ctrl)                  => Editing::Right,
      Key.new(Key::Name::Left, Modifiers::Alt)       => Editing::WordLeft,
      Key.new(Key::Name::Left, Modifiers::Ctrl)      => Editing::WordLeft,
      Key.new('b', Modifiers::Alt)                   => Editing::WordLeft,
      Key.new(Key::Name::Right, Modifiers::Alt)      => Editing::WordRight,
      Key.new(Key::Name::Right, Modifiers::Ctrl)     => Editing::WordRight,
      Key.new('f', Modifiers::Alt)                   => Editing::WordRight,
      Key.new(Key::Name::Home)                       => Editing::Start,
      Key.new('a', Modifiers::Ctrl)                  => Editing::Start,
      Key.new(Key::Name::End)                        => Editing::Finish,
      Key.new('e', Modifiers::Ctrl)                  => Editing::Finish,
      Key.new(Key::Name::Backspace)                  => Editing::DeleteBefore,
      Key.new('h', Modifiers::Ctrl)                  => Editing::DeleteBefore,
      Key.new(Key::Name::Delete)                     => Editing::DeleteAfter,
      Key.new('d', Modifiers::Ctrl)                  => Editing::DeleteAfter,
      Key.new(Key::Name::Backspace, Modifiers::Alt)  => Editing::DeleteWordBefore,
      Key.new(Key::Name::Backspace, Modifiers::Ctrl) => Editing::DeleteWordBefore,
      Key.new('h', Modifiers::Alt | Modifiers::Ctrl) => Editing::DeleteWordBefore,
      Key.new(Key::Name::Delete, Modifiers::Alt)     => Editing::DeleteWordAfter,
      Key.new(Key::Name::Delete, Modifiers::Ctrl)    => Editing::DeleteWordAfter,
      Key.new('d', Modifiers::Alt)                   => Editing::DeleteWordAfter,
      Key.new('w', Modifiers::Ctrl)                  => Editing::DeleteToSpace,
      Key.new('u', Modifiers::Ctrl)                  => Editing::DeleteToStart,
      Key.new('k', Modifiers::Ctrl)                  => Editing::DeleteToFinish,
      Key.new('y', Modifiers::Ctrl)                  => Editing::PutBack,
      Key.new(Key::Name::Enter)                      => Editing::Submit,
    }

    # What `Editing::PutBack` inserts. Shared, so that text deleted in one control
    # can be put back in another.
    @@deleted = ""

    # The editor that `@@deleted` is still being collected from.
    @@collecting : Editor? = nil

    getter text : String

    # Where the cursor is in `text`, counted in `Char`s. Always between two whole
    # characters, or at an end.
    getter caret : Int32

    # Line breaks and tabs in *text* become spaces, and other control characters
    # are dropped, here and in whatever is inserted.
    def initialize(text : String = "")
      @text = single_line(text)
      @caret = @text.size
    end

    # Replace the text, and put the cursor after it.
    def text=(text : String) : String
      stop_collecting
      @text = single_line(text)
      @caret = @text.size
      text
    end

    # Put the cursor at *caret*, or at the first place after it that is between two
    # whole characters.
    def caret=(caret : Int32) : Int32
      stop_collecting
      place(caret)
    end

    # Insert *string* at the cursor, and put the cursor after it.
    #
    # What is inserted can join the characters on either side, as an accent does.
    # The cursor then goes after what they have become.
    def insert(string : String) : Nil
      stop_collecting
      string = single_line(string)
      after = @caret + string.size
      @text = "#{text[0, @caret]}#{string}#{text[@caret..]}"
      place(after)
    end

    # Do what *action* says. `Submit` is for the control, and does nothing here.
    def act(action : Editing) : Nil
      case action
      when .submit?                        then nil
      when .put_back?                      then insert(@@deleted)
      when .delete_before?, .delete_after? then delete_to(target(action))
      when .delete_word_before?, .delete_word_after?, .delete_to_space?,
           .delete_to_start?, .delete_to_finish?
        collect_to(target(action))
      else
        self.caret = target(action)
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

    # Delete what is between the cursor and *stop*, and return it.
    private def delete_to(stop : Int32) : String
      stop_collecting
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
