require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Desktop = Termify::Vision::Desktop
private alias Editing = Termify::Vision::Editing
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Paste = Termify::Vision::Paste
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias View = Termify::Vision::View
private alias Window = Termify::Vision::Window

private LEFT          = Key.new(Key::Name::Left)
private RIGHT         = Key.new(Key::Name::Right)
private HOME          = Key.new(Key::Name::Home)
private FINISH        = Key.new(Key::Name::End)
private BACKSPACE     = Key.new(Key::Name::Backspace)
private DELETE        = Key.new(Key::Name::Delete)
private ALT_BACKSPACE = Key.new(Key::Name::Backspace, Modifiers::Alt)
private ENTER         = Key.new(Key::Name::Enter)

private def ctrl(char : Char) : Key
  Key.new(char, Modifiers::Ctrl)
end

private def alt(char : Char) : Key
  Key.new(char, Modifiers::Alt)
end

# Can have the focus, and has no cursor.
private class Plain < View
  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
  end
end

Spectator.describe Termify::Vision::TextField do
  let(field) { TextField.new("abc") }

  # Send each key to the field in turn.
  def press(*keys : Key) : Nil
    keys.each { |key| field.handle(key) }
  end

  def type(string : String) : Nil
    string.each_char { |char| field.handle(Key.new(char)) }
  end

  # What a field this wide shows, and the column of its cursor.
  def show(width : Int32) : {String, Int32}
    field.bounds = Rect.new(0, 0, width, 1)
    surface = Surface.new(width, 1)
    field.draw(Painter.new(surface))
    {surface.to_s, field.cursor.try(&.first) || -1}
  end

  describe "editing" do
    it "inserts what is typed at the cursor, which starts after the text" do
      type("d")
      press(HOME)
      type("X ")
      expect({field.text, show(8)}).to eq({"X abcd", {"X abcd  ", 2}})
    end

    it "moves within the text and no further" do
      press(RIGHT, LEFT, LEFT)
      type("1")
      press(HOME, LEFT, RIGHT)
      type("2")
      press(FINISH, RIGHT)
      type("3")
      expect(field.text).to eq("a21bc3")
    end

    it "deletes before and after the cursor" do
      press(LEFT, BACKSPACE)
      expect(field.text).to eq("ac")
      press(DELETE, DELETE)
      expect(field.text).to eq("a")
      press(BACKSPACE, BACKSPACE)
      expect(field.text).to eq("")
    end

    it "has control keys for the ends, and for deleting up to them" do
      press(ctrl('a'))
      type("1")
      press(ctrl('e'))
      type("2")
      expect(field.text).to eq("1abc2")
      press(LEFT, LEFT, ctrl('k'))
      expect(field.text).to eq("1ab")
      press(LEFT, ctrl('u'))
      expect(field.text).to eq("b")
    end

    it "treats a character of several code points as one" do
      field.text = "a👨‍👩‍👧b"
      press(LEFT, LEFT, RIGHT, BACKSPACE)
      expect(field.text).to eq("ab")
    end

    it "joins an accent to the letter before it" do
      type("e\u0301")
      expect(show(6)).to eq({"abcé  ", 4})
      press(BACKSPACE)
      expect(field.text).to eq("abc")
    end

    it "keeps the cursor out of a character that an insertion completes" do
      field.text = "\u{1F468}\u{1F467}"
      press(LEFT)
      type("\u200D")
      type("x")
      expect(field.text).to eq("\u{1F468}\u200D\u{1F467}x")
    end

    it "keeps to one line, pasted or set" do
      field.handle(Paste.new("1\n2\t3\e4"))
      expect(field.text).to eq("abc1 2 34")
      field.text = "x\ny"
      expect(field.text).to eq("x y")
    end
  end

  it "has the control keys of a shell for single characters" do
    press(ctrl('b'), ctrl('b'), ctrl('d'))
    expect(field.text).to eq("ac")
    press(ctrl('f'), ctrl('h'))
    expect(field.text).to eq("a")
  end

  describe "words" do
    # The text with a bar where the cursor is, after each press of the key.
    def presses(key : Key, count : Int32) : Array(String)
      Array.new(count) do
        field.handle(key)
        caret = show(40).last
        "#{field.text[0, caret]}|#{field.text[caret..]}"
      end
    end

    it "are runs of letters and digits, to the left" do
      field.text = "cp src/main2.cr  "
      expect(presses(alt('b'), 5)).to eq([
        "cp src/main2.|cr  ", "cp src/|main2.cr  ", "cp |src/main2.cr  ",
        "|cp src/main2.cr  ", "|cp src/main2.cr  ",
      ])
    end

    it "end where they do, to the right" do
      field.text = " cp src/main2 --"
      press(HOME)
      expect(presses(alt('f'), 5)).to eq([
        " cp| src/main2 --", " cp src|/main2 --", " cp src/main2| --",
        " cp src/main2 --|", " cp src/main2 --|",
      ])
    end

    it "are deleted one at a time, or back to a space" do
      field.text = "cp src/main.cr"
      expect(presses(ALT_BACKSPACE, 2)).to eq(["cp src/main.|", "cp src/|"])
      field.text = "cp src/main.cr "
      expect(presses(ctrl('w'), 3)).to eq(["cp |", "|", "|"])
      field.text = "cp src/main.cr"
      press(HOME)
      expect(presses(alt('d'), 2)).to eq(["| src/main.cr", "|/main.cr"])
    end

    it "keep their accents, and may be in any script" do
      field.text = "x cafe\u0301 漢字"
      press(ALT_BACKSPACE)
      expect(field.text).to eq("x cafe\u0301 ")
      press(ALT_BACKSPACE)
      expect(field.text).to eq("x ")
    end

    it "have every key that terminals send for them" do
      left = [Key.new(Key::Name::Left, Modifiers::Alt), Key.new(Key::Name::Left, Modifiers::Ctrl), alt('b')]
      expect(left.map { |key| field.text = "ab cd"; presses(key, 1) }.uniq!).to eq([["ab |cd"]])
      gone = [ALT_BACKSPACE, Key.new(Key::Name::Backspace, Modifiers::Ctrl), Key.new('h', Modifiers::Alt | Modifiers::Ctrl)]
      expect(gone.map { |key| field.text = "ab cd"; presses(key, 1) }.uniq!).to eq([["ab |"]])
    end
  end

  describe "putting back" do
    it "inserts what was last deleted, and may be repeated" do
      field.text = "one two"
      press(ALT_BACKSPACE, HOME, ctrl('y'), ctrl('y'))
      expect(field.text).to eq("twotwoone ")
    end

    it "joins deletions that follow one another, in the order of the text" do
      field.text = "one two three"
      press(ALT_BACKSPACE, ALT_BACKSPACE, ctrl('y'))
      expect(field.text).to eq("one two three")
      press(alt('b'), ctrl('w'), alt('d'), ctrl('y'))
      expect(field.text).to eq("one two three")
    end

    it "starts again after anything else" do
      field.text = "one two three"
      press(ALT_BACKSPACE, LEFT, RIGHT, ALT_BACKSPACE, ctrl('k'), ctrl('y'))
      expect(field.text).to eq("one two ")
    end

    it "leaves out single characters, and deletions of nothing" do
      field.text = "one two"
      press(ALT_BACKSPACE, BACKSPACE, ctrl('k'), ctrl('y'))
      expect(field.text).to eq("onetwo")
    end

    it "works from one field to another" do
      other = TextField.new("moved")
      other.handle(ctrl('u'))
      press(ctrl('y'))
      expect({other.text, field.text}).to eq({"", "abcmoved"})
    end
  end

  describe "#keys" do
    it "can be changed for one field alone" do
      field.keys.delete(ctrl('d'))
      field.keys[ctrl('x')] = Editing::DeleteToStart
      expect({field.handle(ctrl('d')), field.handle(ctrl('x')), field.text}).to eq({false, true, ""})
      expect(TextField.new("abc").handle(ctrl('x'))).to be_false
    end
  end

  describe "keys it does not use" do
    it "are left to other views" do
      keys = {Key.new(Key::Name::Escape), Key.new(Key::Name::Tab), Key.new(Key::Name::Up),
              Key.new('x', Modifiers::Alt), ctrl('x'), ENTER}
      expect(keys.map { |key| field.handle(key) }.to_a.uniq!).to eq([false])
      expect(field.text).to eq("abc")
    end
  end

  describe "callbacks" do
    it "report every change that the user makes, and no other" do
      seen = [] of String
      field.on_change { |text| seen << text }
      field.text = "xy"
      type("z")
      press(LEFT, BACKSPACE, HOME, BACKSPACE)
      expect(seen).to eq(["xyz", "xz"])
    end

    it "take Enter once there is one for it" do
      seen = [] of String
      field.on_submit { |text| seen << text }
      expect({field.handle(ENTER), seen}).to eq({true, ["abc"]})
    end
  end

  describe "scrolling" do
    it "keeps the cursor in view, moving no more than it must" do
      field.text = "abcdefgh"
      expect(show(5)).to eq({"efgh ", 4})
      press(LEFT, LEFT, LEFT, LEFT)
      expect(show(5)).to eq({"efgh ", 0})
      press(LEFT)
      expect(show(5)).to eq({"defgh", 0})
      press(HOME)
      expect(show(5)).to eq({"abcde", 0})
    end

    it "brings text back as the end is deleted, or the field grows" do
      field.text = "abcdefgh"
      show(5)
      press(BACKSPACE, BACKSPACE)
      expect(show(5)).to eq({"cdef ", 4})
      expect(show(9)).to eq({"abcdef   ", 6})
    end

    it "counts columns and not characters" do
      field.text = "漢字漢字"
      expect(show(5)).to eq({"漢字 ", 4})
      press(LEFT)
      expect(show(5)).to eq({"漢字 ", 2})
      press(HOME)
      expect(show(5)).to eq({"漢字 ", 0})
    end
  end

  describe "a click" do
    # Where the cursor is after a press in this column.
    def click(column : Int32) : Int32?
      field.handle(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, column, 0))
      field.cursor.try(&.first)
    end

    it "puts the cursor before the character under it, or at the end" do
      field.text = "a漢b"
      show(10)
      expect({click(0), click(1), click(2), click(3), click(9)}).to eq({0, 1, 1, 3, 4})
    end

    it "allows for text that is scrolled" do
      field.text = "abcdefgh"
      show(5)
      click(1)
      type("-")
      expect(field.text).to eq("abcde-fgh")
    end
  end

  it "is underlined for its whole width, by default" do
    field.bounds = Rect.new(0, 0, 4, 1)
    surface = Surface.new(5, 1)
    field.draw(Painter.new(surface).within(field.bounds))
    expect((0...5).map { |column| surface[column, 0].style.attrs })
      .to eq([Attr::Underline, Attr::Underline, Attr::Underline, Attr::Underline, Attr::None])
  end

  describe "View#focused_cursor" do
    let(root) { Group.new }
    let(desktop) { Desktop.new }
    let(button) { Plain.new }
    let(window) { Window.new("W", Rect.new(2, 1, 8, 3), field) }

    before_each do
      root.bounds = Rect.new(0, 0, 20, 6)
      root.add(desktop, Rect.new(0, 1, 20, 4))
      root.add(button, Rect.new(0, 5, 5, 1))
      desktop.add(window)
    end

    it "is that of the focused view, wherever that is" do
      expect(root.focused_cursor).to eq({6, 3})
      window.move(3, -1)
      expect(root.focused_cursor).to eq({9, 2})
      button.focus
      expect(root.focused_cursor).to be_nil
    end

    it "goes while a dialog has the focus, and comes back" do
      dialog = Termify::Vision::Dialog(Bool).new("D", Rect.new(0, 0, 8, 3), Plain.new) { }
      desktop.add(dialog)
      during = root.focused_cursor
      dialog.cancel
      expect({during, root.focused_cursor}).to eq({nil, {6, 3}})
    end

    it "goes while the window is being arranged" do
      window.start_arranging
      expect(root.focused_cursor).to be_nil
    end

    it "is nil beyond the edge of anything around it" do
      window.move(13, 0)
      window.focus
      expect({window.bounds.x, root.focused_cursor}).to eq({15, {19, 3}})
      window.move(1, 0)
      expect(root.focused_cursor).to be_nil
      window.move(-5, 2)
      expect({window.bounds.y, root.focused_cursor}).to eq({3, nil})
    end

    it "works through the router" do
      router = EventRouter.new(root)
      "de".each_char { |char| router.route(Key.new(char)) }
      expect({field.text, root.focused_cursor}).to eq({"abcde", {8, 3}})
    end
  end
end
