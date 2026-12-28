require "../../spec_helper"
require "../../../src/termify/vision"

private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias History = Termify::Vision::History
private alias Key = Termify::Vision::Key
private alias Look = Termify::Vision::Look
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Paste = Termify::Vision::Paste
private alias Popup = Termify::Vision::Popup
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface
private alias TextArea = Termify::Vision::TextArea
private alias TextField = Termify::Vision::TextField
private alias Theme = Termify::Vision::Theme

private SEARCH = Key.new('r', :ctrl)
private ENTER  = Key.new(Key::Name::Enter)
private ESCAPE = Key.new(Key::Name::Escape)
private UP     = Key.new(Key::Name::Up)
private DOWN   = Key.new(Key::Name::Down)
private TAB    = Key.new(Key::Name::Tab)

Spectator.describe "Searching the history of a prompt" do
  let(root) { Group.new }
  let(area) { TextArea.new("dra\nft") }
  let(other) { TextField.new }
  let(router) { EventRouter.new(root) }

  let(history) do
    History.new.tap do |history|
      ["one", "commit the git changes", "three", "first\nGit log\nlast", "five"].each { |text| history.add(text) }
    end
  end

  before_each do
    root.bounds = Rect.new(0, 0, 60, 14)
    root.add(area, Rect.new(0, 1, 50, 3))
    root.add(other, Rect.new(0, 13, 50, 1))
    area.history = history
  end

  def press(*keys : Key) : Nil
    keys.each { |key| router.route(key) }
  end

  def type(text : String) : Nil
    text.each_char { |char| press(Key.new(char)) }
  end

  def surface(theme : Theme) : Surface
    surface = Surface.new(60, 14)
    Popup.open_in(root).try(&.draw(Painter.new(surface, theme: theme)))
    surface
  end

  # The rows of the search, inside its frame, or nil.
  def shown : Array(String)?
    popup = Popup.open_in(root)
    return unless popup
    surface = Surface.new(60, 14)
    popup.draw(Painter.new(surface))
    inside = popup.bounds
    (inside.y + 1...inside.bottom - 1).map do |row|
      String.build do |line|
        (inside.x + 1...inside.right - 1).each { |column| line << surface[column, row].glyph.char }
      end.rstrip
    end
  end

  it "lists what was sent, newest first, with the whole of the selected one beside it" do
    press(SEARCH)
    expect(shown).to eq(["Search:", "five#{" " * 20}│ five", "first#{" " * 19}│", "three#{" " * 19}│",
                         "commit the git changes  │", "one#{" " * 21}│"])
  end

  it "narrows as the user types, and shows the line that matches" do
    press(SEARCH)
    type("gi")
    router.route(Paste.new("t"))
    expect(shown).to eq([
      "Search: git", "Git log#{" " * 17}│ first", "commit the git changes  │ Git log", "#{" " * 24}│ last",
      "#{" " * 24}│", "#{" " * 24}│",
    ])
    type("x")
    expect(shown.try(&.first(2))).to eq(["Search: gitx", "#{" " * 24}│ Nothing found"])
    press(ENTER)
    expect({area.text, shown.nil?}).to eq({"dra\nft", false})
  end

  it "gives the list as much of the width as it is told" do
    area.history_search.list_percent = 25
    press(SEARCH)
    expect(shown.try(&.[1])).to eq("five        │ five")
    area.history_search.list_percent = 100
    expect(shown.try(&.[1])).to eq("five")
    area.history_search.list_percent = 0
    expect(area.history_search.list_percent).to eq(10)
  end

  it "has looks of its own, which start from those of its parts" do
    theme = Theme.new
    theme.set("popup", Look.new(bg: :blue))
    theme.set("list-row", selected: Look.new(fg: :yellow))
    theme.set("history-search", Look.new(bg: :red))
    theme.set("history-search-about", Look.new(fg: :cyan))
    press(SEARCH)
    styles = {1, 25, 48}.map { |column| surface(theme)[column, 5].style }
    red = Colorize::ColorANSI::Red
    expect(styles.map(&.bg)).to eq({Colorize::ColorANSI::Yellow, red, red})
    expect(surface(theme)[27, 5].style.fg).to eq(Colorize::ColorANSI::Cyan)
  end

  it "has the cursor in its field" do
    press(SEARCH)
    type("gi")
    content = Popup.open_in(root).try(&.content)
    expect(content.try(&.focused_cursor)).to eq({11, 4})
  end

  it "puts in what is taken, as many entries back as it is" do
    press(SEARCH)
    type("git")
    press(SEARCH, ENTER)
    expect({area.text, shown}).to eq({"commit the git changes", nil})
    texts = Array.new(6) { press(DOWN); area.text }
    expect(texts).to eq(["three", "first\nGit log\nlast", "five", "dra\nft", "dra\nft", "dra\nft"])
  end

  it "takes a click" do
    press(SEARCH)
    row = Popup.open_in(root).try(&.bounds.y) || 0
    {Mouse::Action::Press, Mouse::Action::Release}.each do |action|
      router.route(Mouse.new(action, Mouse::Button::Left, 3, row + 4))
    end
    expect({area.text, shown}).to eq({"three", nil})
  end

  it "changes nothing with Escape, a press in the prompt, or when the focus leaves" do
    press(SEARCH)
    type("one")
    press(ESCAPE)
    expect({area.text, shown}).to eq({"dra\nft", nil})
    press(SEARCH)
    router.route(Mouse.new(Mouse::Action::Press, Mouse::Button::Left, 0, 1))
    expect({area.text, area.cursor, shown}).to eq({"dra\nft", {0, 0}, nil})
    press(SEARCH, TAB)
    expect({area.text, other.focused?, shown}).to eq({"dra\nft", true, nil})
  end

  it "starts afresh each time" do
    press(SEARCH)
    type("one")
    press(ESCAPE, SEARCH)
    expect(shown.try(&.first)).to eq("Search:")
  end

  it "leaves the key alone without a history" do
    expect(TextArea.new.handle(SEARCH)).to be_false
  end
end
