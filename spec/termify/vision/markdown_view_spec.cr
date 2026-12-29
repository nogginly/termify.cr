require "../../spec_helper"
require "../../../src/termify/vision/markdown"

private alias Attr = Termify::Vision::Style::Attr
private alias Color = Colorize::ColorANSI
private alias Look = Termify::Vision::Look
private alias MarkdownView = Termify::Vision::MarkdownView
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias Theme = Termify::Vision::Theme

private def painted(view : MarkdownView, width : Int32, theme : Theme = Theme::DEFAULT) : Surface
  height = view.height_for(width) || 0
  view.bounds = Rect.new(0, 0, width, height)
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface, theme: theme))
  surface
end

private def rows(source : String, width : Int32 = 20) : Array(String)
  painted(MarkdownView.new(source), width).to_s.lines.map(&.rstrip)
end

# The text of the cells whose style the block accepts.
private def text_with(surface : Surface, & : Termify::Vision::Style -> Bool) : String
  String.build do |io|
    surface.height.times do |y|
      surface.width.times { |x| io << surface[x, y].glyph.char if yield surface[x, y].style }
    end
  end
end

Spectator.describe MarkdownView do
  describe "text" do
    it "joins the lines of a paragraph, and wraps them to its width" do
      expect(rows("one two\nthree four\n\nfive", 9)).to eq(["one two", "three", "four", "", "five"])
    end

    it "keeps a break that is asked for" do
      expect(rows("one  \ntwo\\\nthree")).to eq(["one", "two", "three"])
    end

    it "shows markup as looks, also over the end of a row" do
      surface = painted(MarkdownView.new("a **b c** *d* `e` ~~f~~ [g](http://h)"), 3)
      expect(text_with(surface, &.attrs.bold?)).to eq("bc")
      expect(text_with(surface, &.attrs.italic?)).to eq("d")
      expect(text_with(surface, &.fg.==(Color::Cyan))).to eq("e")
      expect(text_with(surface, &.attrs.strikethrough?)).to eq("f")
      expect(text_with(surface, &.attrs.underline?)).to eq("g")
    end

    it "lays one look over another" do
      surface = painted(MarkdownView.new("# a *b*"), 9)
      expect(surface[2, 0].style.attrs).to eq(Attr::Bold | Attr::Underline | Attr::Italic)
    end

    it "shows headings, rules and tags" do
      expect(rows("## Two\ntext\n---\n<br>\n", 6)).to eq(["Two", "", "text", "", "──────", "", "<br>"])
    end

    it "counts the columns of wide characters" do
      expect(rows("漢字かな", 5)).to eq(["漢字", "かな"])
    end
  end

  describe "a list" do
    it "begins each row of an item beneath its text" do
      expect(rows("- one two three\n  - four five\n    six\n10. ten eleven", 11)).to eq([
        "* one two", "  three", "  + four", "    five", "    six", "10. ten", "    eleven",
      ])
    end

    it "keeps blocks and empty lines within an item" do
      expect(rows("- a\n  ```\n  x\n  ```\n\n  b\n- c\n\n- d\n\nend")).to eq(["* a", "   x", "", "  b", "* c", "", "* d", "", "end"])
    end

    it "shows an item with no text yet" do
      expect(rows("- a\n- ")).to eq(["* a", "*"])
    end
  end

  it "puts a bar beside every row of a quote, and of one within it" do
    expect(rows("> one two three\n> > four\n\nend", 9)).to eq(["│ one two", "│ three", "│", "│ │ four", "", "end"])
  end

  describe "code" do
    it "is highlighted, below its language" do
      surface = painted(MarkdownView.new("```ruby\ndef a # b\n  'c'\n```"), 12)
      expect(surface.to_s.lines.map(&.rstrip)).to eq([" ruby", " def a # b", "   'c'"])
      expect(text_with(surface, &.fg.==(Color::Magenta))).to eq("def")
      expect(text_with(surface, &.fg.==(Color::Green))).to eq("'c'")
      expect(text_with(surface, &.attrs.dim?)).to eq("ruby# b")
    end

    it "is highlighted as a whole, so a comment may go over several lines" do
      surface = painted(MarkdownView.new("```c\n/* a\nb */\nint x;\n```"), 9)
      expect(text_with(surface, &.attrs.dim?)).to eq("c/* ab */")
    end

    it "is plain in a language that is not known, and shown as it is" do
      surface = painted(MarkdownView.new("```nope\n**a** <b>\n\n\t`c`\n```"), 14)
      expect(surface.to_s.lines.map(&.rstrip)).to eq([" nope", " **a** <b>", "", "     `c`"])
      expect(text_with(surface, &.attrs.bold?)).to eq("")
    end

    it "wraps a long line" do
      expect(rows("```\none two three\n```", 9)).to eq([" one two", " three"])
    end

    it "fills its rows up to the edge, but not beyond what it is in" do
      theme = Theme.new
      theme.set("markdown-code", Look.new(bg: :blue))
      surface = painted(MarkdownView.new("> ```\n> a\n> ```"), 6, theme)
      expect((0...6).map { |x| surface[x, 0].style.bg == Color::Blue }).to eq([false, false, true, true, true, true])
    end
  end

  describe "a table" do
    let(steps) { "| Step | Took |\n|:-:|--:|\n| Wrap the text | 12 ms |\n| Run | 3 |\n" }

    it "is as wide as its text, with columns aligned as the source says" do
      expect(rows(steps, 30)).to eq([
        "    Step        Took",
        "────────────────────",
        "Wrap the text  12 ms",
        "     Run           3",
      ])
    end

    it "wraps the wider columns when there is less room, and sets the rows apart" do
      expect(rows(steps, 13)).to eq([
        " Step    Took",
        "─────────────",
        " Wrap   12 ms",
        " the",
        " text",
        "",
        " Run        3",
      ])
    end

    it "is cut off, with a mark, when it is wider than its longest words" do
      table = "| one | two | three |\n|---|---|---|\n| a | 漢字 | c |\n"
      expect(rows(table, 9)).to eq(["one  two>", "────────>", "a    漢 >"])
      expect(rows(table, 1)).to eq([">", ">", ">"])
    end

    it "breaks a word that is longer than any column needs" do
      expect(rows("| a | b |\n|---|---|\n| #{"x" * 20} | y |\n", 19)).to eq(["a                 b", "─" * 19, "#{"x" * 16}  y", "xxxx"])
    end

    it "shows markup in its cells, and breaks them at a tag" do
      surface = painted(MarkdownView.new("| **a** | b |\n|---|---|\n| one<br/>*two* | `x|y` |\n"), 9)
      expect(surface.to_s.lines.map(&.rstrip)).to eq(["a    b", "────────", "one  x|y", "two"])
      expect(text_with(surface, &.attrs.italic?)).to eq("two")
      expect(text_with(surface, &.fg.==(Color::Cyan))).to eq("x|y")
    end

    it "fills up rows that are too short, and keeps what is in those that are too long" do
      expect(rows("| a | b |\n|---|---|\n| 1 |\n| 1 | 2 | 3 |\n")).to eq(["a  b", "───────", "1", "1  2  3"])
    end

    it "can have no cells yet" do
      expect(rows("|\n|---|\n")).to eq(["", "─"])
    end

    it "is shown as written when it has no rows" do
      expect(rows("|---|\n|---|\n")).to eq(["|---|", "|---|"])
    end

    it "changes its shape as it arrives" do
      view = MarkdownView.new("| a | b |\n")
      expect(painted(view, 12).to_s.lines.map(&.rstrip)).to eq(["| a | b |"])
      view.append("|---|---|\n| 1 | 2")
      expect(painted(view, 12).to_s.lines.map(&.rstrip)).to eq(["a  b", "────", "1  2"])
      view.append(" |\n| long | 4 |")
      expect(painted(view, 12).to_s.lines.map(&.rstrip)).to eq(["a     b", "───────", "1     2", "long  4"])
    end
  end

  it "takes its looks from the theme as it draws" do
    view = MarkdownView.new("# a\nb")
    theme = Theme.new
    theme.set("markdown", Look.new(bg: :blue))
    theme.set("markdown-heading", Look.new(fg: :red))
    surface = painted(view, 3, theme)
    expect({surface[0, 0].style.fg, surface[0, 0].style.bg}).to eq({Color::Red, Color::Blue})
    expect(surface[2, 2].style.bg).to eq(Color::Blue)
  end

  describe "#append" do
    let(source) { "# A\none\ntwo\n\n- a\n  ```ruby\n  def x\n\n  end\n  ```\n\n- b\n\n> q\n> r\n\nc | d\n--|--\n1 | 2\n\nend **now**" }

    it "ends with the same, however the text is cut" do
      whole = painted(MarkdownView.new(source), 14)
      {1, 2, 5}.each do |size|
        view = MarkdownView.new
        source.each_char.each_slice(size) do |chars|
          view.append(chars.join)
          painted(view, 14)
        end
        streamed = painted(view, 14)
        expect(streamed.to_s).to eq(whole.to_s)
        expect(text_with(streamed, &.attrs.bold?)).to eq(text_with(whole, &.attrs.bold?))
        expect(view.source).to eq(source)
      end
    end

    it "shows a block that is not finished" do
      view = MarkdownView.new("```ruby\ndef")
      expect(painted(view, 6).to_s.lines).to eq([" ruby ", " def  "])
      view.append(" a")
      expect(painted(view, 7).to_s.lines).to eq([" ruby  ", " def a "])
    end

    it "keeps a scroll view at the end" do
      view = MarkdownView.new("a")
      scroll = ScrollView.new(view, follow: true)
      scroll.bounds = Rect.new(0, 0, 10, 2)
      scroll.update_layout
      view.append("\n\nb\n\nc")
      scroll.update_layout
      expect({scroll.scroll, scroll.at_end?}).to eq({3, true})
    end
  end

  it "shows another text instead" do
    view = MarkdownView.new("one\n\ntwo")
    painted(view, 9)
    view.source = "three"
    expect(painted(view, 9).to_s.lines).to eq(["three    "])
    expect(view.source).to eq("three")
  end

  it "is empty without text, and draws in no columns at all" do
    view = MarkdownView.new
    expect(view.height_for(10)).to eq(0)
    view.append("- one\n\n> ```\n> two\n> ```")
    expect(view.height_for(0)).to be > 0
    painted(view, 1)
  end
end

Spectator.describe Termify::Vision do
  it "requires each of its files but the view for Markdown" do
    source = Path[__DIR__] / "../../../src/termify"
    files = Dir.glob(source / "vision/*.cr").map { |file| File.basename(file, ".cr") }.sort!
    required = File.read(source / "vision.cr").scan(/^require "\.\/vision\/(\w+)"$/m).map(&.[1])
    expect(required).to eq(files - ["markdown"])
  end
end
