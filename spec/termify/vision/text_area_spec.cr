require "../../spec_helper"
require "../../../src/termify/vision"

private alias Clipboard = Termify::Vision::Clipboard
private alias Editing = Termify::Vision::Editing
private alias Event = Termify::Vision::Event
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Paste = Termify::Vision::Paste
private alias Rect = Termify::Vision::Rect
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias TextArea = Termify::Vision::TextArea
private alias TextField = Termify::Vision::TextField

private UP    = Key.new(Key::Name::Up)
private DOWN  = Key.new(Key::Name::Down)
private LEFT  = Key.new(Key::Name::Left)
private RIGHT = Key.new(Key::Name::Right)
private HOME  = Key.new(Key::Name::Home)
private FINAL = Key.new(Key::Name::End)
private ENTER = Key.new(Key::Name::Enter)

private def ctrl(char : Char) : Key
  Key.new(char, Modifiers::Ctrl)
end

private def held(name : Key::Name, modifiers : Modifiers) : Key
  Key.new(name, modifiers)
end

# Records the keys that nothing inside it used.
private class Around < Group
  getter unused = [] of Event

  def handle(event : Event) : Bool
    @unused << event
    false
  end
end

Spectator.describe Termify::Vision::TextArea do
  let(area) { TextArea.new }

  # Eleven columns of text, as one is kept for the cursor.
  before_each { area.bounds = Rect.new(0, 0, 12, 6) }

  def press(*keys : Key) : Nil
    keys.each { |key| area.handle(key) }
  end

  # The text with a bar where the cursor is, or brackets around what is selected. The
  # keys have no use for either character.
  def state : String
    copied = nil
    area.root.copier = ->(text : String) { copied = text; Clipboard::Route::Command }
    if area.handle(Key.new('w', Modifiers::Alt))
      "[#{copied}]"
    else
      before = area.text
      area.insert("|")
      marked = area.text
      area.handle(Key.new(Key::Name::Backspace))
      expect(area.text).to eq(before)
      marked
    end
  end

  # What is drawn, with the selected cells in brackets.
  def drawn : Array(String)
    surface = Surface.new(area.bounds.width, area.bounds.height)
    area.draw(Painter.new(surface))
    Array.new(area.bounds.height) do |row|
      inside = false
      line = String.build do |io|
        area.bounds.width.times do |column|
          cell = surface[column, row]
          next if cell.occupancy.continuation?
          reversed = cell.style.attrs.reverse?
          io << (reversed ? '[' : ']') if reversed != inside
          inside = reversed
          io << cell.glyph.char
        end
      end
      line.rstrip
    end
  end

  describe "its rows" do
    it "are wrapped, and as many as its height" do
      area.text = "the quick brown fox\n\njumps"
      expect(drawn).to eq(["the quick", "brown fox", "", "jumps", "", ""])
      expect({area.height_for(12), area.height_for(40)}).to eq({4, 3})
    end

    it "include one to type in, for no text and after a line break" do
      heights = ["", "a", "a\n"].map do |text|
        area.text = text
        {area.height_for(12), area.cursor}
      end
      expect(heights).to eq([{1, {0, 0}}, {1, {1, 0}}, {2, {0, 1}}])
    end

    it "keep a column for the cursor, also after spaces that go beyond the edge" do
      area.text = "12345678901"
      expect({area.height_for(12), area.cursor}).to eq({1, {11, 0}})
      area.text = "12345678901   "
      expect({area.height_for(12), area.cursor}).to eq({1, {11, 0}})
    end
  end

  describe "new lines" do
    it "come from Shift-Enter, Alt-Enter and Ctrl-J, and Enter submits" do
      sent = [] of String
      area.on_submit { |text| sent << text }
      area.text = "a"
      press(held(Key::Name::Enter, Modifiers::Shift), Key.new('b'), held(Key::Name::Enter, Modifiers::Alt))
      press(ctrl('j'), ENTER)
      expect({area.text, sent}).to eq({"a\nb\n\n", ["a\nb\n\n"]})
    end

    it "can come from Enter instead, which is otherwise left alone when nothing is submitted" do
      expect(area.handle(ENTER)).to be_false
      area.keys[ENTER] = Editing::NewLine
      press(ENTER)
      expect(area.text).to eq("\n")
    end

    it "are kept in what is pasted, however they are written" do
      area.handle(Paste.new("a\nb\tc\e"))
      area.insert("\r\nd\re")
      expect(area.text).to eq("a\nb    c\nd\ne")
    end

    it "become spaces in a field of one line" do
      expect(TextField.new("a\r\nb\rc").text).to eq("a b c")
    end
  end

  describe "Up and Down" do
    it "go by the rows seen, and keep to their column past short ones" do
      area.text = "the quick brown fox\n\njumps over"
      cursors = [UP, UP, UP, DOWN, DOWN, DOWN].map { |key| press(key); area.cursor }
      expect(cursors).to eq([{0, 2}, {9, 1}, {9, 0}, {9, 1}, {0, 2}, {10, 3}])
    end

    it "are left alone in the first row and the last" do
      area.text = "one\ntwo"
      handled = [DOWN, UP, UP, ctrl('p'), ctrl('n'), ctrl('n')].map { |key| area.handle(key) }
      expect(handled).to eq([false, true, false, false, true, false])
    end

    it "select with Shift, to the ends of the text from the first row and the last" do
      area.text = "one\ntwo"
      press(LEFT, held(Key::Name::Up, Modifiers::Shift))
      expect(state).to eq("[e\ntw]")
      press(held(Key::Name::Up, Modifiers::Shift))
      expect(state).to eq("[one\ntw]")
      press(RIGHT, held(Key::Name::Down, Modifiers::Shift))
      expect(state).to eq("[o]")
    end
  end

  describe "Home and End" do
    it "go to the ends of the row seen, and Ctrl-A and Ctrl-E to those of the line" do
      area.text = "x\nthe quick brown fox\ny"
      press(UP, LEFT)
      states = [HOME, FINAL, ctrl('a'), FINAL, ctrl('e')].map { |key| press(key); area.cursor }
      expect(states).to eq([{0, 2}, {9, 2}, {0, 1}, {9, 1}, {9, 2}])
    end

    it "go to the ends of the text with Ctrl" do
      area.text = "one\ntwo\nthree"
      press(UP, held(Key::Name::Home, Modifiers::Ctrl))
      expect(state).to eq("|one\ntwo\nthree")
      press(held(Key::Name::End, Modifiers::Ctrl))
      expect(state).to eq("one\ntwo\nthree|")
    end
  end

  it "deletes to the ends of the line, then the line break" do
    area.text = "one\ntwo\nthree"
    press(UP, LEFT)
    states = [ctrl('u'), ctrl('u'), ctrl('k'), ctrl('k')].map { |key| press(key); area.text }
    expect(states).to eq(["one\no\nthree", "oneo\nthree", "one\nthree", "onethree"])
  end

  describe "selecting" do
    it "shows, line breaks too" do
      area.text = "one\n\ntwo"
      press(LEFT, held(Key::Name::Home, Modifiers::Ctrl | Modifiers::Shift))
      expect(drawn).to eq(["[one ]", "[ ]", "[tw]o", "", "", ""])
      expect({area.cursor, area.focus_row}).to eq({nil, 0})
    end

    it "goes with the mouse, over several rows, and leaves out the last line break" do
      area.text = "the quick brown fox\n\nend"
      {Mouse::Action::Press => {4, 0}, Mouse::Action::Drag => {4, 1}, Mouse::Action::Release => {11, 1}}.each do |action, at|
        area.handle(Mouse.new(action, Mouse::Button::Left, *at))
      end
      expect(state).to eq("[quick brown fox]")
    end
  end

  it "puts the cursor where it is pressed, or at the end of the row" do
    area.text = "漢字 quick brown\nx"
    cursors = [{3, 0}, {11, 1}, {5, 5}].map do |x, y|
      area.handle(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, x, y))
      area.cursor
    end
    expect(cursors).to eq([{2, 0}, {5, 1}, {1, 2}])
  end

  describe "in a ScrollView" do
    let(view) { ScrollView.new(area, max_height: 3) }
    let(around) { Around.new }
    let(router) { EventRouter.new(around) }

    before_each do
      around.bounds = Rect.new(0, 0, 13, 3)
      around.add(view, Rect.new(0, 0, 13, 3))
    end

    # The first row that shows, after each key.
    def scrolls(*keys : Key) : Array(Int32)
      keys.map do |key|
        router.route(key)
        around.update_layout
        view.scroll
      end.to_a
    end

    it "grows to the limit, and keeps the row with the cursor in sight" do
      heights = [1, 3, 5].map { |lines| area.text = (1..lines).join('\n'); view.height_for(13) }
      expect(heights).to eq([1, 3, 3])
      expect(scrolls(FINAL, UP, UP, UP, UP, DOWN)).to eq([2, 2, 2, 1, 0, 0])
    end

    it "shows the cursor after the text is replaced" do
      area.text = "1"
      around.update_layout
      area.text = "1\n2\n3\n4\n5"
      around.update_layout
      expect(view.scroll).to eq(2)
    end

    it "shows the cursor after the text wraps differently" do
      area.text = "the quick brown fox jumps over the lazy dog"
      view.bounds = Rect.new(0, 0, 60, 3)
      around.update_layout
      view.bounds = Rect.new(0, 0, 13, 3)
      around.update_layout
      expect({area.bounds.height, view.scroll}).to eq({5, 2})
    end

    it "leaves Up in the first row to the views around both" do
      area.text = "1\n2"
      scrolls(UP, UP)
      expect(around.unused).to eq([UP])
    end

    it "scrolls when text is selected past its edge" do
      area.text = "1\n2\n3\n4\n5"
      scrolls(held(Key::Name::Home, Modifiers::Ctrl))
      router.route(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, 0, 0))
      tops = [3, 3, 3].map do |y|
        router.route(Mouse.new(Mouse::Action::Drag, Mouse::Button::Left, 0, y))
        around.update_layout
        view.scroll
      end
      router.route(Mouse.new(Mouse::Action::Release, Mouse::Button::Left, 0, 3))
      expect({tops, state}).to eq({[1, 2, 2], "[1\n2\n3\n4\n5]"})
    end
  end
end
