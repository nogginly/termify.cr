require "../../spec_helper"
require "../../../src/termify/vision"

private alias Label = Termify::Vision::Label
private alias Look = Termify::Vision::Look
private alias Painter = Termify::Vision::Painter
private alias Style = Termify::Vision::Style
private alias Surface = Termify::Vision::Surface
private alias Theme = Termify::Vision::Theme

Spectator.describe Termify::Vision::Label do
  let(surface) { Surface.new(6, 3) }

  it "shows its lines, cutting off what does not fit" do
    label = Label.new("漢字\n\nabcdefgh\nno room")
    label.draw(Painter.new(surface))
    expect(surface.to_s).to eq("漢字  \n      \nabcdef")
  end

  it "knows the size it needs" do
    label = Label.new("漢字\nabc")
    size = {label.width, label.height}
    label.text = ""
    expect({size, label.width, label.height}).to eq({ {4, 2}, 0, 0 })
  end

  it "looks like what it is on, unless the theme says otherwise" do
    base = Style.new(fg: Colorize::ColorANSI::Yellow, bg: Colorize::ColorANSI::Blue)
    Label.new("a").draw(Painter.new(surface, base: base))
    plain = surface[0, 0].style
    theme = Theme.new
    theme.set("label", Look.new(fg: :red))
    Label.new("a").draw(Painter.new(surface, theme: theme, base: base))
    expect({plain, surface[0, 0].style}).to eq({base, base.copy_with(fg: Colorize::ColorANSI::Red)})
  end

  it "goes on in the next row when it wraps" do
    label = Label.new("one two three", wrap: true)
    label.bounds = Termify::Vision::Rect.new(0, 0, 6, 3)
    label.draw(Painter.new(surface))
    expect({surface.to_s, label.height_for(6), label.height_for(20)}).to eq({"one   \ntwo   \nthree ", 3, 1})
  end

  it "would like a row for each line when it does not wrap" do
    expect(Label.new("one two\nthree").height_for(2)).to eq(2)
  end

  it "cannot have the focus" do
    expect(Label.new("a").focusable?).to be_false
  end
end
