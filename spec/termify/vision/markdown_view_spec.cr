require "../../spec_helper"
require "../../../src/termify/vision/markdown"

private alias Attr = Termify::Vision::Style::Attr
private alias Clipboard = Termify::Vision::Clipboard
private alias Color = Colorize::ColorANSI
private alias Column = Termify::Vision::Column
private alias EventRouter = Termify::Vision::EventRouter
private alias Key = Termify::Vision::Key
private alias Look = Termify::Vision::Look
private alias MarkdownView = Termify::Vision::MarkdownView
private alias Mouse = Termify::Vision::Mouse
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias Theme = Termify::Vision::Theme

private UP    = Key.new(Key::Name::Up)
private DOWN  = Key.new(Key::Name::Down)
private ENTER = Key.new(Key::Name::Enter)

private def mouse(action : Mouse::Action, x : Int32, y : Int32, button = Mouse::Button::Left) : Mouse
  Mouse.new(action, button, x, y)
end

private def click(router : EventRouter, x : Int32, y : Int32) : Nil
  router.route(mouse(Mouse::Action::Press, x, y))
  router.route(mouse(Mouse::Action::Release, x, y))
end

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

# A table without the row above it, which has the button.
private def table(source : String, width : Int32 = 20) : Array(String)
  rows(source, width).skip(1)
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
      expect(rows("- a\n  ```\n  x\n  ```\n\n  b\n- c\n\n- d\n\nend")).to eq(["* a", "   text    [ Copy ]", "   x", "", "  b", "* c", "", "* d", "", "end"])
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
      surface = painted(MarkdownView.new("```ruby\ndef a # b\n  'c'\n```"), 18)
      expect(surface.to_s.lines.map(&.rstrip)).to eq([" ruby    [ Copy ]", " def a # b", "   'c'"])
      expect(text_with(surface, &.fg.==(Color::Magenta))).to eq("def")
      expect(text_with(surface, &.fg.==(Color::Green))).to eq("'c'")
      expect(text_with(surface, &.attrs.dim?)).to eq("ruby# b")
    end

    it "is highlighted as a whole, so a comment may go over several lines" do
      surface = painted(MarkdownView.new("```c\n/* a\nb */\nint x;\n```"), 18)
      expect(text_with(surface, &.attrs.dim?)).to eq("c/* ab */")
    end

    it "is plain in a language that is not known, and shown as it is" do
      surface = painted(MarkdownView.new("```nope\n**a** <b>\n\n\t`c`\n```"), 18)
      expect(surface.to_s.lines.map(&.rstrip)).to eq([" nope    [ Copy ]", " **a** <b>", "", "     `c`"])
      expect(text_with(surface, &.attrs.bold?)).to eq("")
    end

    it "wraps a long line" do
      expect(rows("```\none two three\n```", 14)).to eq([" t   [ Copy ]", " one two", " three"])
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
      expect(table(steps, 30)).to eq([
        "    Step        Took",
        "────────────────────",
        "Wrap the text  12 ms",
        "     Run           3",
      ])
    end

    it "wraps the wider columns when there is less room, and sets the rows apart" do
      expect(table(steps, 13)).to eq([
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
      expect(table(table, 9)).to eq(["one  two>", "────────>", "a    漢 >"])
      expect(table(table, 1)).to eq([">", ">", ">"])
    end

    it "breaks a word that is longer than any column needs" do
      expect(table("| a | b |\n|---|---|\n| #{"x" * 20} | y |\n", 19)).to eq(["a                 b", "─" * 19, "#{"x" * 16}  y", "xxxx"])
    end

    it "shows markup in its cells, and breaks them at a tag" do
      surface = painted(MarkdownView.new("| **a** | b |\n|---|---|\n| one<br/>*two* | `x|y` |\n"), 9)
      expect(surface.to_s.lines.skip(1).map(&.rstrip)).to eq(["a    b", "────────", "one  x|y", "two"])
      expect(text_with(surface, &.attrs.italic?)).to eq("two")
      expect(text_with(surface, &.fg.==(Color::Cyan))).to eq("x|y")
    end

    it "fills up rows that are too short, and keeps what is in those that are too long" do
      expect(table("| a | b |\n|---|---|\n| 1 |\n| 1 | 2 | 3 |\n")).to eq(["a  b", "───────", "1", "1  2  3"])
    end

    it "can have no cells yet" do
      expect(table("|\n|---|\n")).to eq(["", "─"])
    end

    it "is shown as written when it has no rows" do
      expect(rows("|---|\n|---|\n")).to eq(["|---|", "|---|"])
    end

    it "changes its shape as it arrives" do
      view = MarkdownView.new("| a | b |\n")
      expect(painted(view, 12).to_s.lines.map(&.rstrip)).to eq(["| a | b |"])
      view.append("|---|---|\n| 1 | 2")
      expect(painted(view, 12).to_s.lines.skip(1).map(&.rstrip)).to eq(["a  b", "────", "1  2"])
      view.append(" |\n| long | 4 |")
      expect(painted(view, 12).to_s.lines.skip(1).map(&.rstrip)).to eq(["a     b", "───────", "1     2", "long  4"])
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

  it "draws the symbols of the theme, also in the rows it has laid out" do
    view = MarkdownView.new("- a\n  - b\n\n> c\n\n---\n| d |\n|---|\n| #{"e" * 16} |\n")
    painted(view, 12)
    theme = Theme.new
    theme.replace_symbols("markdown-marker", first: "•", second: "◦")
    theme.replace_symbols("markdown-quote-bar", bar: "▌")
    theme.replace_symbols("markdown-rule", line: "━")
    theme.replace_symbols("markdown-table-rule", line: "=", cut: "…")
    expect(painted(view, 12, theme).to_s.lines.map(&.rstrip)).to eq([
      "• a", "  ◦ b", "", "▌ c", "", "━━━━━━━━━━━━", "",
      "    [ Copy ]", "d          …", "===========…", "eeeeeeeeeee…",
    ])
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
      expect(painted(view, 18).to_s.lines).to eq([" ruby    [ Copy ] ", " def              "])
      view.append(" a")
      expect(painted(view, 18).to_s.lines).to eq([" ruby    [ Copy ] ", " def a            "])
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

  describe "a button to copy" do
    let(source) { "one\n\n```sh\nls\n  pwd\n```\n\n> - x\n>   | a |\n>   |---|\n>   | 1 |\n\nend" }
    let(view) { MarkdownView.new(source) }
    let(copied) { [] of String }
    let(waits) { [] of Proc(Nil) }
    let(router) { EventRouter.new(view) }

    before_each do
      view.copier = ->(text : String) { copied << text; Clipboard::Route::Command }
      view.timer = ->(_span : Time::Span, block : Proc(Nil)) { waits << block; nil }
    end

    it "is at the right end of the row above" do
      expect(rows(source, 16)).to eq([
        "one", "", " sh    [ Copy ]", " ls", "   pwd", "",
        "│ * x", "│     [ Copy ]", "│   a", "│   ─", "│   1", "", "end",
      ])
    end

    it "copies the source without what is around it, by a click" do
      painted(view, 16)
      click(router, 12, 2)
      click(router, 7, 7)
      expect(copied).to eq(["ls\n  pwd", "| a |\n|---|\n| 1 |"])
    end

    it "does nothing when the pointer slides off, or beside it" do
      painted(view, 16)
      router.route(mouse(Mouse::Action::Press, 12, 2))
      router.route(mouse(Mouse::Action::Release, 12, 3))
      click(router, 3, 2)
      expect(copied).to be_empty
    end

    it "is chosen with the arrows and pressed with Enter or Space" do
      painted(view, 16)
      expect(router.route(UP)).to be_false
      {ENTER, DOWN, Key.new(' '), UP, ENTER}.each { |key| router.route(key) }
      expect(copied).to eq(["ls\n  pwd", "| a |\n|---|\n| 1 |", "ls\n  pwd"])
      router.route(DOWN)
      expect(router.route(DOWN)).to be_false
    end

    it "says for a while that it has copied" do
      painted(view, 16)
      click(router, 12, 2)
      expect(painted(view, 16).to_s.lines[2]).to eq(" sh  [ Copied ] ")
      click(router, 12, 2)
      waits.shift.call
      expect(painted(view, 16).to_s.lines[2]).to eq(" sh  [ Copied ] ")
      waits.shift.call
      expect(painted(view, 16).to_s.lines[2]).to eq(" sh    [ Copy ] ")
    end

    it "does not say so when there is no way to copy" do
      view.copier = nil
      routes = [] of Clipboard::Route
      view.on_copy { |_text, route| routes << route }
      painted(view, 16)
      click(router, 12, 2)
      expect(painted(view, 16).to_s.lines[2]).to eq(" sh    [ Copy ] ")
      expect(routes).to eq([Clipboard::Route::None])
    end

    it "copies what has come so far, and keeps its place as more comes" do
      view = MarkdownView.new("```\none")
      view.copier = ->(text : String) { copied << text; Clipboard::Route::Command }
      view.timer = ->(_span : Time::Span, _block : Proc(Nil)) { }
      router = EventRouter.new(view)
      painted(view, 16)
      click(router, 12, 0)
      view.append(" two\nthree")
      expect(painted(view, 16).to_s.lines.first).to eq(" tex [ Copied ] ")
      router.route(ENTER)
      expect(copied).to eq(["one", "one two\nthree"])
    end

    it "lights up when chosen, or when the pointer is on its block" do
      other = TextField.new
      screen = Column.new
      screen.add(other, size: 1)
      screen.add(view)
      screen.bounds = Rect.new(0, 0, 16, 14)
      router = EventRouter.new(screen)
      looks = -> do
        screen.update_layout
        surface = Surface.new(16, 14)
        screen.draw(Painter.new(surface))
        {surface[14, 3].style.attrs, surface[9, 8].style.attrs}
      end
      expect(looks.call).to eq({Attr::None, Attr::None})
      router.route(mouse(Mouse::Action::Move, 2, 5, Mouse::Button::None))
      expect(looks.call).to eq({Attr::Bold, Attr::None})
      router.route(mouse(Mouse::Action::Move, 2, 0, Mouse::Button::None))
      expect(looks.call).to eq({Attr::None, Attr::None})
      router.route(Key.new(Key::Name::Tab))
      expect(looks.call).to eq({Attr::Reverse, Attr::None})
      click(router, 12, 3)
      expect(looks.call).to eq({Attr::None, Attr::None})
      router.route(DOWN)
      expect(looks.call).to eq({Attr::None, Attr::Reverse})
    end

    it "is chosen only while it shows, and the arrows scroll on to the next" do
      scroll = ScrollView.new(MarkdownView.new("```\na\n```\n" + "\nline\n" * 4 + "\n```\nb\n```\n"))
      scroll.copier = ->(text : String) { copied << text; Clipboard::Route::Command }
      scroll.timer = ->(_span : Time::Span, _block : Proc(Nil)) { }
      scroll.bounds = Rect.new(0, 0, 20, 4)
      router = EventRouter.new(scroll)
      frame = -> do
        scroll.update_layout
        scroll.draw(Painter.new(Surface.new(20, 4)))
      end
      frame.call
      steps = Array.new(10) do
        copied.clear
        {ENTER, DOWN}.each do |key|
          router.route(key)
          frame.call
        end
        {copied.first?, scroll.scroll}
      end
      expect(steps).to eq([
        {"a", 1}, {nil, 2}, {nil, 3}, {nil, 4}, {nil, 5}, {nil, 6}, {nil, 7}, {nil, 8}, {nil, 8}, {"b", 9},
      ])
    end

    it "makes the view a stop for Tab, and only then" do
      expect(MarkdownView.new("a\n> - b\n>   ```\n>   x").focusable?).to be_true
      expect(MarkdownView.new("a `b`").focusable?).to be_false
    end
  end

  describe "a link" do
    let(source) { "see [the docs](http://a.b/c) or\n[a file](src/x.cr:42 \"Title\")\n\n```\ncode\n```\n" }
    let(view) { MarkdownView.new(source) }
    let(opened) { [] of String }
    let(told) { [] of String? }
    let(router) { EventRouter.new(view) }

    # The text that the terminal takes for a link, with its address.
    def terminal_links(surface : Surface) : Array({String, String})
      links = [] of {String, String}
      surface.height.times do |y|
        surface.width.times do |x|
          next unless url = surface[x, y].style.link
          char = surface[x, y].glyph.char.to_s
          last = links.last?
          last && last[1] == url ? (links[-1] = {last[0] + char, url}) : links << {char, url}
        end
      end
      links
    end

    it "is one for the terminal if it goes to the web or is a mail address" do
      markdown = "[a *b*](https://c) [d](mailto:e@f) [g](file:///h) [i](javascript:j) [k](l.md)"
      expect(terminal_links(painted(MarkdownView.new(markdown), 40))).to eq([{"a b", "https://c"}, {"d", "mailto:e@f"}])
    end

    it "stays one over the end of a row" do
      surface = painted(view, 7)
      expect(surface.to_s.lines.first(3).map(&.rstrip)).to eq(["see the", "docs or", "a file"])
      expect(terminal_links(surface)).to eq([{"thedocs", "http://a.b/c"}])
    end

    it "is only text to a click, Tab and the arrows until the application opens links" do
      plain = MarkdownView.new("[a](http://b)")
      expect(plain.focusable?).to be_false
      plain.on_link { }
      expect(plain.focusable?).to be_true
      expect(MarkdownView.new("a").tap(&.on_link { }).focusable?).to be_false
    end

    it "is opened by a click on any part of it" do
      view.on_link { |url| opened << url }
      painted(view, 7)
      {({5, 0}), ({1, 1}), ({6, 1}), ({0, 2}), ({6, 2})}.each { |x, y| click(router, x, y) }
      expect(opened).to eq(["http://a.b/c", "http://a.b/c", "src/x.cr:42"])
    end

    it "is chosen with the arrows, in turn with the buttons" do
      copied = [] of String
      view.copier = ->(text : String) { copied << text; Clipboard::Route::Command }
      view.on_link { |url| opened << url }
      painted(view, 30)
      {ENTER, DOWN, ENTER, DOWN, ENTER, UP, ENTER}.each { |key| router.route(key) }
      expect({opened, copied}).to eq({["http://a.b/c", "src/x.cr:42", "src/x.cr:42"], ["code"]})
    end

    it "leaves the arrows to the buttons when the application does not open links" do
      copied = [] of String
      view.copier = ->(text : String) { copied << text; Clipboard::Route::Command }
      painted(view, 30)
      router.route(ENTER)
      expect(copied).to eq(["code"])
    end

    it "tells where it goes while the pointer is on it" do
      view.on_point_link { |url| told << url }
      painted(view, 30)
      {4, 5, 0}.each { |x| router.route(mouse(Mouse::Action::Move, x, 0, Mouse::Button::None)) }
      expect(told).to eq(["http://a.b/c", nil])
    end

    it "tells where it goes while the keyboard has chosen it" do
      view.on_point_link { |url| told << url }
      view.on_link { }
      painted(view, 30)
      {UP, DOWN, DOWN}.each { |key| router.route(key) }
      expect(told).to eq(["http://a.b/c", "src/x.cr:42", nil])
    end

    it "lights up under the pointer, on all of its rows" do
      painted(view, 7)
      router.route(mouse(Mouse::Action::Move, 1, 1, Mouse::Button::None))
      expect(text_with(painted(view, 7), &.attrs.bold?)).to eq("thedocs")
    end

    describe "whose text is an address" do
      let(honest) do
        ["[https://a.com/x](https://a.com/y)", "[a.com](https://www.a.com)", "[www.a.com](http://login.a.com)",
         "[table.cr](https://a.com)", "[the web](http://b.com)", "[1.5 to 2](http://b.com)"]
      end

      it "shows where it goes if that is another host" do
        expect(rows("[https://mybank.com](https://evil.example)", 60)).to eq(["https://mybank.com (evil.example)"])
        expect(rows("[mybank.com](https://mybank.com@evil.example/a)", 60)).to eq(["mybank.com (evil.example)"])
        expect(rows("[**www.mybank.com**](https://mybank.com.evil.example)", 60)).to eq(["www.mybank.com (mybank.com.evil.example)"])
        expect(rows("[log in at https://a.com](https://nota.com)", 60)).to eq(["log in at https://a.com (nota.com)"])
        expect(rows("[a.com](run.sh)", 60)).to eq(["a.com (run.sh)"])
      end

      it "is left as it is otherwise" do
        expect(honest.map { |markdown| rows(markdown, 60).first }).to eq(honest.map(&.split("](").first.lchop('[')))
      end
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
