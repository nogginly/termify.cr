require "json"
require "../../spec_helper"
require "../../../src/termify/vision"
require "../../../src/termify/vision/markdown"

private alias Attr = Termify::Vision::Style::Attr
private alias Border = Termify::Vision::Painter::Border
private alias Color = Colorize::ColorANSI
private alias Look = Termify::Vision::Look
private alias Style = Termify::Vision::Style
private alias Theme = Termify::Vision::Theme

Theme.register("spec-load", symbols: {mark: "x", wide: "漢"}, focused: Look.new(reverse: true), busy: Look.new)

private SCHEMA = JSON.parse(File.read("#{__DIR__}/../../../schema/vision-theme.json"))

Spectator.describe Termify::Vision::Theme do
  let(theme) { Theme.new }
  let(blue) { Style.new(fg: Color::Yellow, bg: Color::Blue) }

  # Load *json* and return the problems as text.
  def load(json : String, invalid : Look? = Theme::INVALID) : Array(String)
    theme.load(IO::Memory.new(json), invalid).map(&.to_s)
  end

  # As `#load`, with *json* as the only section, `spec-load`.
  def load_section(json : String, invalid : Look? = Theme::INVALID) : Array(String)
    load(%({"sections": {"spec-load": #{json}}}), invalid)
  end

  def style(**states) : Style
    theme.style("spec-load", blue, **states)
  end

  describe "#load" do
    it "reads looks and their states" do
      problems = load_section <<-JSON
        {"fg": "white", "bg": "#010203", "bold": true, "border": "rounded",
         "states": {"focused": {"reverse": false, "bold": false, "italic": true}}}
        JSON
      ground = Colorize::ColorRGB.new(1, 2, 3)
      expect({problems, style, style(focused: true), theme.border("spec-load")})
        .to eq({[] of String, Style.new(Color::White, ground, Attr::Bold),
                Style.new(Color::White, ground, Attr::Italic), Border::Rounded})
    end

    it "accepts a file that sets nothing, or names its schema" do
      expect({load("{}"), load(%({"$schema": "x.json", "sections": {}}))}).to eq({[] of String, [] of String})
    end

    it "keeps what the theme set and the file does not" do
      theme.set("spec-load", Look.new(fg: Color::Red, bold: true), focused: Look.new(dim: true))
      load_section(%({"fg": "green", "states": {"focused": {"italic": true}, "busy": {"underline": true}}}))
      expect(style).to eq(Style.new(Color::Green, Color::Blue, Attr::Bold))
      expect(style(focused: true, busy: true))
        .to eq(Style.new(Color::Blue, Color::Green, Attr::Bold | Attr::Dim | Attr::Italic | Attr::Underline))
    end

    it "names each mistake and its line, and uses the rest" do
      problems = load <<-JSON
        {
          "version": {"a": [1]},
          "sections": {
            "buton": {"bg": "red"},
            "spec-load": {
              "blod": true,
              "dim": "yes",
              "border": "tripple",
              "underline": true,
              "states": {
                "focussed": {"bold": true},
                "busy": {"states": {}},
                "focused": 3
              }
            }
          }
        }
        JSON
      expect(problems).to eq([
        %(line 2: unknown property "version"),
        %(line 4: no section named "buton"),
        %(line 6: spec-load: unknown property "blod"),
        %(line 7: spec-load.dim: "yes" is not true or false),
        %(line 8: spec-load.border: "tripple" is not a border),
        %(line 11: section "spec-load" has no state "focussed"),
        %(line 12: spec-load.states.busy: unknown property "states"),
        %(line 13: spec-load.states.focused must be an object),
      ])
      expect(style).to eq(blue.copy_with(attrs: Attr::Underline))
    end

    it "reports a value of the wrong kind, cutting short a long one" do
      expect(load("[]") + load("null")).to eq(["line 1: a theme file must be an object"] * 2)
      expect(load(%({"sections": {"spec-load": {"fg": [#{"1," * 30}1]}}})))
        .to eq(["line 1: spec-load.fg: [#{"1," * 19}1... is not a colour"])
    end

    it "changes nothing when the file is not JSON, however far it got" do
      problems = load(%({"sections": {\n"spec-load": {"fg": "red"},\n}}))
      expect(problems.size).to eq(1)
      expect(problems[0]).to start_with("line 3: not valid JSON, so nothing in it was used: ")
      expect(style).to eq(blue)
      expect({load("").size, load("{} x").size}).to eq({1, 1})
    end
  end

  describe "#load with symbols" do
    def symbols : {String, String}
      {theme.symbol("spec-load", "mark"), theme.symbol("spec-load", "wide")}
    end

    it "takes those it finds, and keeps the others" do
      expect(load_section(%({"symbols": {"mark": "✓"}, "bold": true}))).to be_empty
      expect(load_section(%({"symbols": {"wide": "ab"}}))).to be_empty
      expect(symbols).to eq({"✓", "ab"})
      expect(style.attrs).to eq(Attr::Bold)
    end

    it "names each mistake, and leaves out only that symbol" do
      problems = load_section <<-JSON
        {"symbols": {
          "mark": "漢",
          "wide": "",
          "tick": "x"
        }}
        JSON
      problems += load_section(%({"symbols": {"mark": "\\n", "wide": 2}}))
      problems += load(%({"sections": {"label": {"symbols": {"mark": "x"}}}}))
      expect(problems).to eq([
        %(line 2: spec-load.symbols.mark: "漢" takes up 2, not 1),
        %(line 3: spec-load.symbols.wide: "" takes up 0, not 2),
        %(line 4: section "spec-load" has no symbol "tick"),
        %(line 1: spec-load.symbols.mark: "\\n" has a control character),
        %(line 1: spec-load.symbols.wide: 2 is not a symbol),
        %(line 1: section "label" has no symbol "mark"),
      ])
      expect(symbols).to eq({"x", "漢"})
    end
  end

  it "refuses a file that is not UTF-8, and ignores a byte order mark" do
    expect(theme.load(IO::Memory.new("{\n\xff}".to_slice)).map(&.to_s))
      .to eq(["line 2: not valid UTF-8, so nothing in it was used"])
    expect(load("\uFEFF{}")).to be_empty
  end

  describe "#load with a colour it cannot read" do
    let(magenta) { Style.new(fg: Color::White, bg: Color::Magenta) }

    it "gives the look both invalid colours, so that it can be seen and read" do
      expect(load_section(%({"fg": "black", "bg": "gren", "bold": true})))
        .to eq([%(line 1: spec-load.bg: "gren" is not a colour)])
      expect(style).to eq(magenta.copy_with(attrs: Attr::Bold))
    end

    it "does so only in the state it was for" do
      load_section(%({"fg": "black", "states": {"focused": {"fg": 7}}}))
      expect({style, style(focused: true)}).to eq({Style.new(Color::Black, Color::Blue), magenta})
    end

    it "can use another look" do
      load_section(%({"bg": "gren"}), Look.new(reverse: true))
      expect(style).to eq(Style.new(Color::Blue, Color::Yellow))
    end

    it "can leave out only that colour" do
      expect(load_section(%({"fg": "black", "bg": "gren"}), nil).size).to eq(1)
      expect(style).to eq(Style.new(Color::Black, Color::Blue))
    end
  end

  describe "the schema" do
    let(definitions) { SCHEMA["definitions"] }

    it "lists every colour name once" do
      names = Color.names.map(&.underscore) + Termify::ANSI::Color256.names.map(&.underscore)
      expect(definitions["color"]["anyOf"][1]["enum"].as_a.map(&.as_s)).to eq(names.uniq!)
      expect(names.reject { |name| Termify::ANSI.color?(name) }).to be_empty
    end

    it "lists every border" do
      expect(definitions["border"]["enum"].as_a.map(&.as_s)).to eq(Border.names.map(&.downcase))
    end

    it "lists every section that Vision registers, and its states" do
      sections = SCHEMA["properties"]["sections"]["properties"].as_h
      listed = sections.transform_values(&.["properties"]["states"]["properties"].as_h.keys)
      expect(listed).to eq(Theme.registry.reject { |name, _| name.starts_with?("spec-") })
    end

    it "lists the symbols of each section that has any" do
      sections = SCHEMA["properties"]["sections"]["properties"].as_h
      having, lacking = sections.partition { |_, section| section["allOf"][0]["$ref"] == "#/definitions/section-with-symbols" }
      listed = having.to_h { |name, section| {name, section["properties"]["symbols"]["properties"].as_h.keys} }
      expect(listed).to eq(Theme.symbols.reject { |name, _| name.starts_with?("spec-") })
      expect(lacking.compact_map { |name, section| name if section["properties"]["symbols"]? }).to be_empty
      common = definitions["section"]["properties"].as_h
      expect(definitions["section-with-symbols"]["properties"].as_h.reject("symbols")).to eq(common)
    end

    it "lists the properties that can be loaded, for sections and for states" do
      values = {"color" => %("red"), "attribute" => "true", "border" => %("heavy")}
      look = definitions["look"]["properties"].as_h
      members = look.map do |name, property|
        type = (property["$ref"]? || property["allOf"][0]["$ref"]).as_s.lchop("#/definitions/")
        "#{name.to_json}: #{values[type]}"
      end
      json = "{#{members.join(", ")}}"
      expect(load_section(%({"states": {"busy": #{json}}}))).to be_empty
      expect(load_section(json)).to be_empty
      expect(look.keys).to eq(["fg", "bg", "bold", "dim", "italic", "underline", "reverse", "strikethrough", "border"])
      expect(definitions["section"]["properties"].as_h.keys).to eq(look.keys + ["states"])
    end
  end

  it "loads the sample theme, whose own sections only the sample registers" do
    unknown = File.open("#{__DIR__}/../../../samples/vision/night.json") { |file| theme.load(file) }
    expect(unknown.map(&.message)).to eq([%(no section named "backdrop"),
                                          %(no section named "progress-bar"), %(no section named "status-bar")])
  end
end
