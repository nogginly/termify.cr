require "../../spec_helper"
require "../../../src/termify/vision"

private alias SgrState = Termify::Vision::SgrState
private alias Style = Termify::Vision::Style
private alias Attr = Termify::Vision::Style::Attr

# The sequences for going through *styles* in order, from an unknown state.
private def transitions(*styles : Style) : Array(String)
  state = SgrState.new
  styles.to_a.map { |style| state.transition(style) }
end

Spectator.describe Termify::Vision::SgrState do
  let(red) { Colorize::ColorANSI::Red }

  it "starts with a reset, then only what differs from the default" do
    expect(transitions(Style::DEFAULT)).to eq(["\e[0m"])
    expect(transitions(Style.new(fg: red, attrs: Attr::Bold))).to eq(["\e[0;1;31m"])
  end

  it "emits nothing when the style has not changed" do
    expect(transitions(Style::DEFAULT, Style::DEFAULT)).to eq(["\e[0m", ""])
  end

  it "turns attributes off as well as on" do
    styles = [Attr::Italic, Attr::Underline, Attr::Reverse, Attr::Strikethrough].map { |attr| Style.new(attrs: attr) }
    expect(styles.map { |style| transitions(style, Style::DEFAULT)[1] })
      .to eq(["\e[23m", "\e[24m", "\e[27m", "\e[29m"])
  end

  it "turns bold off with the code shared by bold and dim" do
    expect(transitions(Style.new(attrs: Attr::Bold), Style::DEFAULT)[1]).to eq("\e[22m")
  end

  it "turns dim back on when only bold goes off" do
    expect(transitions(Style.new(attrs: Attr::Bold | Attr::Dim), Style.new(attrs: Attr::Dim))[1]).to eq("\e[22;2m")
  end

  it "adds an attribute without repeating the ones already on" do
    expect(transitions(Style.new(attrs: Attr::Bold), Style.new(attrs: Attr::Bold | Attr::Underline))[1]).to eq("\e[4m")
  end

  it "returns colours to the terminal's default" do
    expect(transitions(Style.new(fg: red, bg: red), Style::DEFAULT)[1]).to eq("\e[39;49m")
  end

  it "changes only the colour that changed" do
    blue = Colorize::ColorANSI::Blue
    expect(transitions(Style.new(fg: red, bg: blue), Style.new(fg: blue, bg: blue))[1]).to eq("\e[34m")
  end

  it "opens a link, goes from one to another, and closes it" do
    one = Style.new(link: "http://a")
    two = Style.new(link: "http://b", attrs: Attr::Bold)
    sent = transitions(one, one, two, Style::DEFAULT)
    expect(sent.map(&.gsub(/id=\w+/, "id"))).to eq([
      "\e]8;id;http://a\e\\\e[0m", "", "\e]8;id;http://b\e\\\e[1m", "\e]8;;\e\\\e[22m",
    ])
  end

  it "ends an open link when it finishes, and only then" do
    state = SgrState.new
    state.transition(Style.new(link: "http://a"))
    expect({state.finish, state.finish}).to eq({"\e]8;;\e\\", ""})
  end

  it "sends RGB as the nearest palette colour without truecolor" do
    rgb = Style.new(fg: Colorize::ColorRGB.new(255, 0, 0), bg: Colorize::ColorRGB.new(128, 128, 128))
    expect([SgrState.new(truecolor: false), SgrState.new].map(&.transition(rgb)))
      .to eq(["\e[0;38;5;196;48;5;244m", "\e[0;38;2;255;0;0;48;2;128;128;128m"])
  end

  it "leaves other colours alone without truecolor" do
    expect(SgrState.new(truecolor: false).transition(Style.new(fg: Colorize::ColorANSI::Red))).to eq("\e[0;31m")
  end

  it "starts again from a reset after #reset" do
    state = SgrState.new
    state.transition(Style.new(attrs: Attr::Bold))
    state.reset
    expect(state.transition(Style.new(attrs: Attr::Bold))).to eq("\e[0;1m")
  end
end
