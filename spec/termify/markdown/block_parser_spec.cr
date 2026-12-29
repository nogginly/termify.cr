require "../../spec_helper"

# Writes down what it is told, one line for each call. What is in a quote is indented.
private class Recorder
  include Termify::Markdown::BlockSink

  getter calls : Array(String)

  def initialize(@calls = [] of String, @margin = "")
  end

  def heading(level : Int32, text : String, indent : Int32) : Nil
    note "h#{level} #{text}", indent
  end

  def paragraph(line : String, indent : Int32) : Nil
    note "p #{line}", indent
  end

  def rule(line : String, indent : Int32) : Nil
    note "rule", indent
  end

  def html(line : String, indent : Int32) : Nil
    note "html #{line}", indent
  end

  def item(text : String, depth : Int32, number : Int32?, indent : Int32) : Nil
    note "item #{number || '*'} depth #{depth}: #{text}", indent
  end

  def list_gap : Nil
    note "gap"
  end

  def list_end(blank : Bool) : Nil
    note blank ? "list end, blank" : "list end"
  end

  def code_start(language : String, indent : Int32) : Nil
    note "code (#{language})", indent
  end

  def code_line(line : String) : Nil
    note "  #{line}"
  end

  def code_end : Nil
    note "code end"
  end

  def table_start(indent : Int32) : Nil
    note "table", indent
  end

  def table_row(cells : Array(String), line : String) : Nil
    note "  #{cells.join('/')} from #{line}"
  end

  def table_alignment(alignments : Array(Termify::Markdown::ColumnAlignment), line : String) : Nil
    note "  #{alignments.join('/')} from #{line}"
  end

  def table_end : Nil
    note "table end"
  end

  def quote_start(indent : Int32) : Termify::Markdown::BlockSink
    note "quote", indent
    Recorder.new(calls, @margin + "| ")
  end

  def quote_end : Nil
    note "quote end"
  end

  def finish : Nil
    note "finish"
  end

  def release : Nil
    note "release"
  end

  private def note(text : String, indent : Int32 = 0) : Nil
    calls << "#{@margin}#{text}#{" @#{indent}" if indent > 0}"
  end
end

private def parsed(text : String, *, by size : Int32 = text.size) : Array(String)
  recorder = Recorder.new
  parser = Termify::Markdown::BlockParser.new(recorder)
  text.each_char.each_slice(Math.max(size, 1)) { |chars| parser.feed(chars.join) }
  parser.reset
  expect_end(recorder.calls)
end

# Every document ends with these two, so the examples leave them out.
private def expect_end(calls : Array(String)) : Array(String)
  raise "Ends with #{calls.last(2)}" unless calls.last(2) == ["finish", "release"]
  calls[0...-2]
end

Spectator.describe Termify::Markdown::BlockParser do
  it "reports headings, lines of text, rules and tags" do
    text = "## Two *words*\none\n\ntwo\n---\n<br>\n"
    expect(parsed(text)).to eq(["h2 Two *words*", "p one", "p ", "p two", "rule", "html <br>"])
  end

  it "reports the same for chunks of any size" do
    text = "# A\n- one\n  ```x\n  y\n  ```\n> | a | b |\n> |---|--:|\n> | 1 | 2 |\n\nend"
    whole = parsed(text)
    expect([1, 2, 7].map { |size| parsed(text, by: size) }).to eq([whole, whole, whole])
  end

  it "takes a last line without a line break" do
    expect(parsed("one\ntwo")).to eq(["p one", "p two"])
  end

  describe "code" do
    it "is reported line by line, with its language and nothing taken for markup" do
      expect(parsed("```ruby run\n# no heading\n\n- x\n```\n")).to eq(["code (ruby run)", "  # no heading", "  ", "  - x", "code end"])
    end

    it "ends with the document" do
      expect(parsed("~~~\nx\n")).to eq(["code ()", "  x", "code end"])
    end

    it "loses the indent of the list item it is in" do
      expect(parsed("- a\n  ```\n  x\n    y\n  ```\n")).to eq(["item * depth 0: a @2", "code () @2", "  x", "    y", "code end"])
    end
  end

  describe "a table" do
    it "is reported with its cells, and each row as it was written" do
      expect(parsed("a | b\n---|--:\n| 1 | `x|y` |\nend\n")).to eq([
        "table", "  a/b from a | b", "  Left/Right from ---|--:", "  1/`x|y` from | 1 | `x|y` |", "table end", "p end",
      ])
    end

    it "is aligned by the colons in its delimiter row" do
      calls = parsed("a | b | c | d\n---|:--|:-:|--:\n")
      expect(calls[2]).to eq("  Left/Left/Middle/Right from ---|:--|:-:|--:")
    end

    it "is only text when no delimiter row follows" do
      expect(parsed("a | b\nc | d\n")).to eq(["p a | b", "p c | d"])
    end
  end

  describe "a list" do
    it "is reported with depths and numbers, and where the text of each item begins" do
      expect(parsed("3. a\n9. b\n   - c\nend\n")).to eq([
        "item 3 depth 0: a @3", "item 4 depth 0: b @3", "item * depth 1: c @5", "list end", "p end",
      ])
    end

    it "says where there are blank lines in it, and at the end of it" do
      expect(parsed("- a\n\n- b\n\nend\n")).to eq(["item * depth 0: a @2", "gap", "item * depth 0: b @2", "list end, blank", "p end"])
    end

    it "starts anew when it changes its kind, after a nested item too" do
      expect(parsed("- a\n5. b\n")).to eq(["item * depth 0: a @2", "item 5 depth 0: b @3"])
      expect(parsed("- a\n  - b\n5. c\n6. d\n")).to eq([
        "item * depth 0: a @2", "item * depth 1: b @4", "item 5 depth 0: c @3", "item 6 depth 0: d @3",
      ])
    end

    it "holds what is indented beneath an item" do
      expect(parsed("- a\n  more\n")).to eq(["item * depth 0: a @2", "p more @2"])
    end
  end

  it "begins afresh after a reset, in the middle of a list too" do
    recorder = Recorder.new
    parser = Termify::Markdown::BlockParser.new(recorder)
    2.times do
      parser.feed("1. one\n\n")
      parser.reset
    end
    expect(recorder.calls).to eq(["item 1 depth 0: one @3", "finish", "release"] * 2)
  end

  it "gives what is in a quote to a sink of its own" do
    expect(parsed("> one\n> > two\n> - x\nend\n")).to eq([
      "quote", "| p one", "| quote", "| | p two", "| | finish", "| | release", "| quote end",
      "| item * depth 0: x @2", "| finish", "| release", "quote end", "p end",
    ])
  end

  it "releases its sink even when that has raised" do
    recorder = Recorder.new
    parser = Termify::Markdown::BlockParser.new(Faulty.new(recorder))
    parser.feed("| a | b |\n|---|---|\n")
    expect { parser.reset }.to raise_error("no table")
    expect(recorder.calls.last).to eq("release")
  end
end

private class Faulty < Recorder
  def initialize(recorder : Recorder)
    super(recorder.calls)
  end

  def table_end : Nil
    raise "no table"
  end
end
