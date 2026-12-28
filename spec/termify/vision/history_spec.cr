require "../../spec_helper"
require "../../../src/termify/vision"

private alias History = Termify::Vision::History
private alias Key = Termify::Vision::Key
private alias Rect = Termify::Vision::Rect
private alias TextArea = Termify::Vision::TextArea
private alias TextField = Termify::Vision::TextField

private UP   = Key.new(Key::Name::Up)
private DOWN = Key.new(Key::Name::Down)

Spectator.describe Termify::Vision::History do
  let(history) { History.new(limit: 3) }

  before_each { %w[one two].each { |text| history.add(text) } }

  it "goes back to the first entry, and forward to what was being typed" do
    texts = [history.back("dra"), history.back("two"), history.back("one"), history.forward("one"),
             history.forward("two"), history.forward("dra")]
    expect(texts).to eq(["two", "one", nil, "two", "dra", nil])
  end

  it "keeps a changed entry while browsing, and as it was sent after that" do
    history.back("")
    history.back("two!")
    expect(history.forward("one")).to eq("two!")
    history.add("two!")
    expect({history.entries, history.back(""), history.back("two!")}).to eq({["one", "two", "two!"], "two!", "two"})
  end

  it "has each text once, where it was last sent, and no more than its limit" do
    history.add("one")
    expect(history.entries).to eq(["two", "one"])
    %w[three four].each { |text| history.add(text) }
    expect(history.entries).to eq(["one", "three", "four"])
  end

  it "leaves out blank text, which still ends the browsing" do
    history.back("")
    history.add(" \n")
    expect({history.entries, history.back("")}).to eq({["one", "two"], "two"})
  end

  it "is searched in upper and lower case, newest first" do
    history.add("Two\nmore")
    expect([history.search("TWO"), history.search(""), history.search("x")]).to eq([[2, 1], [2, 1, 0], [] of Int32])
  end

  it "goes on from an entry that was gone to" do
    expect([history.go_to(0, "draft"), history.forward("one"), history.forward("two"), history.go_to(3, "")])
      .to eq(["one", "two", "draft", nil])
  end

  describe "in a file" do
    it "keeps texts of several lines, and any character" do
      history.add("a \"b\"\n\\ 漢\u{0007}")
      io = IO::Memory.new
      history.save(io)
      copy = History.new
      copy.load(io.rewind)
      expect({io.to_s.lines.size, copy.entries}).to eq({3, history.entries})
    end

    it "reads what it can, up to its limit, and in place of what it had" do
      history.load(IO::Memory.new(%("a"\nnot json\n"b"\n12\n""\n"a"\n"c"\n"d"\n\xFF\n)))
      expect({history.entries, history.back("")}).to eq({["a", "c", "d"], "d"})
    end

    it "may not exist yet, and is private once it does" do
      path = File.tempname("termify-history")
      history.load(path)
      expect(history.entries).to be_empty
      history.add("secret")
      history.save(path)
      history.load(path)
      expect({history.entries, File.info(path).permissions.value}).to eq({["secret"], 0o600})
    ensure
      File.delete?(path) if path
    end
  end

  describe "of a prompt" do
    it "is browsed from the first row and the last of a text area" do
      history.add("three\nfour")
      area = TextArea.new("dra\nft")
      area.bounds = Rect.new(0, 0, 20, 5)
      area.history = history
      changes = [] of String
      area.on_change { |text| changes << text }
      states = [UP, UP, UP, DOWN, DOWN, DOWN, DOWN].map { |key| {area.handle(key), area.text, area.cursor} }
      expect(states).to eq([
        {true, "dra\nft", {2, 0}}, {true, "three\nfour", {5, 0}}, {true, "two", {3, 0}},
        {true, "three\nfour", {4, 1}}, {true, "dra\nft", {2, 1}}, {false, "dra\nft", {2, 1}}, {false, "dra\nft", {2, 1}},
      ])
      expect(changes).to eq(["three\nfour", "two", "three\nfour", "dra\nft"])
    end

    it "is browsed from a field, and leaves the keys alone without one" do
      field = TextField.new("x")
      expect(field.handle(UP)).to be_false
      field.history = history
      states = [UP, UP, UP, DOWN].map { |key| {field.handle(key), field.text} }
      expect(states).to eq([{true, "two"}, {true, "one"}, {false, "one"}, {true, "two"}])
    end
  end
end
