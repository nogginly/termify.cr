require "../../spec_helper"
require "../../../src/termify/vision"
require "file_utils"

private alias Completion = Termify::Vision::Completion
private alias Entry = Termify::Vision::Completion::Entry
private alias EventRouter = Termify::Vision::EventRouter
private alias Group = Termify::Vision::Group
private alias History = Termify::Vision::History
private alias Key = Termify::Vision::Key
private alias Mouse = Termify::Vision::Mouse
private alias Offer = Termify::Vision::Completion::Offer
private alias Painter = Termify::Vision::Painter
private alias Popup = Termify::Vision::Popup
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface
private alias TextArea = Termify::Vision::TextArea
private alias TextField = Termify::Vision::TextField

private TAB    = Key.new(Key::Name::Tab)
private ENTER  = Key.new(Key::Name::Enter)
private ESCAPE = Key.new(Key::Name::Escape)
private UP     = Key.new(Key::Name::Up)
private DOWN   = Key.new(Key::Name::Down)
private LEFT   = Key.new(Key::Name::Left)
private BACK   = Key.new(Key::Name::Backspace)

private COMMANDS = {"/help" => "Show the keys.", "/history" => "List what was sent.", "/quit" => nil}

Spectator.describe Termify::Vision::Completion do
  let(root) { Group.new }
  let(area) { TextArea.new }
  let(other) { TextField.new }
  let(router) { EventRouter.new(root) }
  let(sent) { [] of String }

  let(completion) do
    Completion.new.tap do |completion|
      completion.source(as_typed: true) do |before|
        next unless before.starts_with?('/') && !before.includes?(' ')
        found = COMMANDS.select { |name, _| name.starts_with?(before) }
        Offer.new(before.size, found.map { |name, about| Entry.new(name, about: about) })
      end
      completion.source do |before|
        next unless match = before.match(/!\S*\z/)
        names = %w[!deploy-all !deploy-one !漢字].select(&.starts_with?(match[0]))
        Offer.new(match[0].size, names.map { |name| Entry.new(name, label: name.lchop('!')) })
      end
    end
  end

  before_each do
    root.bounds = Rect.new(0, 0, 60, 12)
    root.add(area, Rect.new(2, 1, 40, 2))
    root.add(other, Rect.new(2, 5, 40, 1))
    area.completion = completion
    area.on_submit { |text| sent << text; area.text = "" }
  end

  def press(*keys : Key) : Nil
    keys.each { |key| router.route(key) }
  end

  def type(text : String) : Nil
    text.each_char { |char| press(Key.new(char)) }
  end

  # The rows of the list that is open, inside its frame, or nil.
  def listed : Array(String)?
    popup = Popup.open_in(root)
    return unless popup
    surface = Surface.new(60, 12)
    popup.draw(Painter.new(surface))
    inside = popup.bounds
    (inside.y + 1...inside.bottom - 1).map do |row|
      String.build do |line|
        (inside.x + 1...inside.right - 1).each do |column|
          line << surface[column, row].glyph.char unless surface[column, row].occupancy.continuation?
        end
      end.rstrip
    end
  end

  describe "a source that is asked as the user types" do
    it "opens its list, which typing narrows, and closes when it has nothing left" do
      type("/")
      expect(listed).to eq(["/help     Show the keys.", "/history", "/quit"])
      type("hi")
      expect(listed).to eq(["/history  List what was sent."])
      type("x")
      expect(listed).to be_nil
      press(BACK)
      expect(listed).to eq(["/history  List what was sent."])
    end

    it "gives the selected entry with Enter, and submits when that is there already" do
      type("/h")
      press(DOWN, ENTER)
      expect({area.text, listed, sent.empty?}).to eq({"/history", nil, true})
      press(ENTER)
      type("/quit")
      press(ENTER)
      expect({area.text, sent}).to eq({"", ["/history", "/quit"]})
    end

    it "is closed by Escape, by moving the cursor, and by leaving" do
      closed = [ESCAPE, LEFT].map do |key|
        area.text = ""
        type("/")
        press(key)
        {listed, area.text}
      end
      expect(closed).to eq([{nil, "/"}, {nil, "/"}])
      area.text = ""
      type("/")
      other.focus
      type("x")
      area.focus
      expect({listed, area.text}).to eq({nil, "/"})
    end

    it "says nothing about what comes from a history, or from the program" do
      area.history = History.new.tap(&.add("/h"))
      press(UP)
      expect({area.text, listed}).to eq({"/h", nil})
      area.text = "/"
      expect(listed).to be_nil
    end
  end

  describe "Tab" do
    it "asks every source, and inserts what the entries have in common" do
      type("run !")
      expect(listed).to be_nil
      press(TAB)
      expect({area.text, listed}).to eq({"run !", ["deploy-all", "deploy-one", "漢字"]})
      type("d")
      press(TAB)
      expect({area.text, listed}).to eq({"run !deploy-", ["deploy-all", "deploy-one"]})
      press(DOWN, TAB)
      expect({area.text, listed}).to eq({"run !deploy-one", nil})
    end

    it "takes the only entry at once" do
      type("!漢")
      press(TAB)
      expect({area.text, listed, area.focused?}).to eq({"!漢字", nil, true})
      press(TAB)
      expect({area.text, area.focused?}).to eq({"!漢字", true})
    end

    it "replaces only what is before the cursor" do
      area.text = "!dep now"
      press(LEFT, LEFT, LEFT, LEFT, TAB, TAB)
      expect({area.text, area.cursor}).to eq({"!deploy-all now", {11, 0}})
    end

    it "goes to the next view when there is nothing to offer, or no completion" do
      type("run")
      press(TAB)
      expect(other.focused?).to be_true
      press(TAB)
      expect(area.focused?).to be_true
    end
  end

  it "shows the list beneath what it would replace, and takes a click" do
    type("run !d")
    press(TAB)
    popup = Popup.open_in(root)
    expect(popup.try(&.bounds)).to eq(Rect.new(5, 2, 13, 4))
    {Mouse::Action::Press, Mouse::Action::Release}.each do |action|
      router.route(Mouse.new(action, Mouse::Button::Left, 8, 4))
    end
    expect({area.text, listed}).to eq({"run !deploy-one", nil})
  end

  it "tells of each change once" do
    changes = [] of String
    area.on_change { |text| changes << text }
    type("/q")
    press(ENTER)
    expect(changes).to eq(["/", "/q", "/quit"])
  end

  describe ".files" do
    let(folder) { File.tempname("termify-completion") }
    let(files) { Completion.files(folder) }

    before_each do
      FileUtils.mkdir_p(File.join(folder, "src", "vision"))
      %w[README.md src/app.cr src/Ansi.cr .hidden].each { |name| File.write(File.join(folder, name), "") }
    end

    after_each { FileUtils.rm_rf(folder) }

    def offered(before : String) : {Int32, Array(String), Array(String)}?
      files.call(before).try { |offer| {offer.replaces, offer.entries.map(&.text), offer.entries.select(&.more?).map(&.label)} }
    end

    it "offers what is in a folder, and which of it are folders" do
      expect(offered("see ./")).to eq({2, ["./README.md", "./src/"], ["src/"]})
      expect(offered("see ./src/")).to eq({6, ["./src/Ansi.cr", "./src/app.cr", "./src/vision/"], ["vision/"]})
      expect(offered("./src/a")).to eq({7, ["./src/app.cr"], [] of String})
    end

    it "keeps the path as it was typed, from anywhere" do
      expect(offered("../#{File.basename(folder)}/s").try(&.[1])).to eq(["../#{File.basename(folder)}/src/"])
      expect(offered("#{folder}/R").try(&.[1])).to eq(["#{folder}/README.md"])
      expect(offered("~/")).not_to be_nil
    end

    it "offers hidden names once their dot is typed" do
      expect(offered("./.")).to eq({3, ["./.hidden"], [] of String})
    end

    it "has no business with anything else" do
      expect(["", "src", "and/or", "./src ", "./no/such/"].map { |text| offered(text) }).to eq([nil] * 5)
    end

    it "goes on into a folder" do
      area.completion = Completion.new.tap(&.source(&files))
      type("./s")
      press(TAB)
      expect({area.text, listed}).to eq({"./src/", ["Ansi.cr", "app.cr", "vision/"]})
      press(DOWN, DOWN, TAB)
      expect({area.text, listed}).to eq({"./src/vision/", nil})
    end
  end
end
