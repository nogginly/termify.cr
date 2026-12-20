require "../../spec_helper"
require "../../../src/termify/vision"

private alias Style = Termify::Vision::Style

Spectator.describe Termify::Vision::Style do
  it "defaults to the terminal's own colours and no attributes" do
    expect({Style::DEFAULT.fg, Style::DEFAULT.bg, Style::DEFAULT.attrs})
      .to eq({Colorize::ColorANSI::Default, Colorize::ColorANSI::Default, Style::Attr::None})
  end

  it "compares by value" do
    bold_red = Style.new(fg: Colorize::ColorANSI::Red, attrs: Style::Attr::Bold)
    expect(bold_red).to eq(Style.new(fg: Colorize::ColorANSI::Red, attrs: Style::Attr::Bold))
    expect(bold_red).not_to eq(Style.new(fg: Colorize::ColorANSI::Red))
  end

  it "holds 256-colour and RGB colours" do
    style = Style.new(fg: Termify::ANSI::Color256::Teal, bg: Colorize::ColorRGB.new(1, 2, 3))
    expect({style.fg, style.bg}).to eq({Termify::ANSI::Color256::Teal, Colorize::ColorRGB.new(1, 2, 3)})
  end

  it "copies with fields replaced" do
    style = Style.new(fg: Colorize::ColorANSI::Red).copy_with(attrs: Style::Attr::Bold | Style::Attr::Underline)
    expect(style).to eq(Style.new(fg: Colorize::ColorANSI::Red, attrs: Style::Attr::Bold | Style::Attr::Underline))
  end
end
