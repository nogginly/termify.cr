require "../../spec_helper"
require "../../../src/termify/vision"

private alias Group = Termify::Vision::Group
private alias Key = Termify::Vision::Key
private alias Look = Termify::Vision::Look
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Surface = Termify::Vision::Surface
private alias TextArea = Termify::Vision::TextArea
private alias TextField = Termify::Vision::TextField
private alias TextInput = Termify::Vision::TextInput
private alias Theme = Termify::Vision::Theme

private CYAN = Colorize::ColorANSI::Cyan
private RED  = Colorize::ColorANSI::Red
private BLUE = Colorize::ColorANSI::Blue

Theme.register("spec-path", Look.new(fg: :cyan))
Theme.register("spec-mistake", Look.new(fg: :red))

Spectator.describe Termify::Vision::TextInput do
  let(theme) { Theme.new }

  def surface_of(control : TextInput, width : Int32, height : Int32) : Surface
    control.bounds = Rect.new(0, 0, width, height)
    surface = Surface.new(width, height)
    control.draw(Painter.new(surface, theme: theme))
    surface
  end

  # Under each character: p for a path, m for a mistake, s for selected.
  def marks(control : TextInput, width : Int32, height : Int32 = 1) : Array(String)
    surface = surface_of(control, width, height)
    Array.new(height) do |row|
      String.build do |line|
        width.times do |column|
          style = surface[column, row].style
          line << case
          when style.attrs.reverse? then 's'
          when style.fg == CYAN     then 'p'
          when style.fg == RED      then 'm'
          else                           '.'
          end
        end
      end.rstrip('.')
    end
  end

  it "gives what matches a pattern the look of a section, in every row it takes" do
    area = TextArea.new("go ./abcdef/ghijkl ok\n./x")
    area.highlight(/\.\/\S+/, "spec-path")
    expect(area.height_for(11)).to eq(4)
    expect(marks(area, 11, 4)).to eq(["", "pppppppppp", "ppppp", "ppp"])
  end

  it "asks a block for the section, and again once the text has changed" do
    asked = [] of String
    field = TextField.new("/help /hlep /x")
    field.highlight(/\/\w+/) do |name|
      asked << name
      {"/help" => "spec-path", "/hlep" => "spec-mistake"}[name]?
    end
    expect([marks(field, 20), marks(field, 20)].uniq).to eq([["ppppp.mmmmm"]])
    field.text = "/hlep"
    expect({marks(field, 20), asked}).to eq({["mmmmm"], ["/help", "/hlep", "/x", "/hlep"]})
  end

  it "takes ranges of the whole text, the later over the earlier" do
    field = TextField.new("漢字 abc")
    field.highlight { |text| [{0..1, "spec-path"}, {3...text.size, "spec-path"}, {5...99, "spec-mistake"}, {2...2, "spec-path"}] }
    expect(marks(field, 20)).to eq(["pppp.ppm"])
  end

  it "covers whole characters" do
    field = TextField.new("ae\u0301\u0302b")
    field.highlight { [{2...3, "spec-path"}] }
    expect(marks(field, 20)).to eq([".p"])
  end

  it "scrolls with the text of a field, and is under what is selected" do
    field = TextField.new("abc ./def")
    field.highlight(/\.\/\S+/, "spec-path")
    expect(marks(field, 6)).to eq(["ppppp"])
    field.handle(Key.new(Key::Name::Left, :shift))
    expect(marks(field, 6)).to eq(["pppps"])
  end

  it "keeps what the section leaves unset as the control has it" do
    theme.set("text-field", Look.new(bg: :blue, underline: true))
    field = TextField.new("ab ./c")
    field.highlight(/\.\/\S+/, "spec-path")
    root = Group.new
    root.add(TextField.new("has the focus"))
    root.add(field)
    style = surface_of(field, 8, 1)[4, 0].style
    expect({style.fg, style.bg, style.attrs.underline?}).to eq({CYAN, BLUE, true})
  end

  it "leaves the text as it is" do
    field = TextField.new("./a")
    field.highlight(/\.\/\S+/, "spec-path")
    marks(field, 6)
    expect(field.text).to eq("./a")
  end
end
