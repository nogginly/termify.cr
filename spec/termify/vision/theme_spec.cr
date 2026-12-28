require "../../spec_helper"
require "../../../src/termify/vision"

private alias Attr = Termify::Vision::Style::Attr
private alias Border = Termify::Vision::Painter::Border
private alias Color = Colorize::ColorANSI
private alias Look = Termify::Vision::Look
private alias Style = Termify::Vision::Style
private alias Theme = Termify::Vision::Theme

Theme.register("spec-label")
Theme.register("spec-button", focused: Look.new(reverse: true), disabled: Look.new(dim: true))
Theme.register("spec-heading", Look.new(fg: Color::Red, bold: true, underline: true), quiet: Look.new(bold: false))
Theme.register("spec-frame", Look.new(border: Border::Rounded), active: Look.new(border: Border::Double),
  moving: Look.new(border: Border::Heavy))

Theme.register("spec-row", selected: Look.new(bold: true), focused: Look.new(reverse: true))
Theme.register("spec-search-row", like: "spec-row", busy: Look.new(dim: true))
Theme.register("spec-search-row-last", Look.new(italic: true), like: "spec-search-row")
Theme.register("spec-search-frame", like: "spec-frame")

Spectator.describe Termify::Vision::Theme do
  let(theme) { Theme.new }
  let(blue) { Style.new(fg: Color::Yellow, bg: Color::Blue) }

  describe "#style" do
    it "takes colours that nothing sets from what is drawn on" do
      expect(theme.style("spec-label", blue)).to eq(blue)
    end

    it "takes no attributes from what is drawn on" do
      base = blue.copy_with(attrs: Attr::Bold | Attr::Underline)
      expect(theme.style("spec-label", base)).to eq(blue)
    end

    it "takes each colour separately" do
      theme.set("spec-label", Look.new(fg: Color::White))
      expect(theme.style("spec-label", blue)).to eq(Style.new(fg: Color::White, bg: Color::Blue))
    end

    it "can set a colour back to the terminal's own" do
      theme.set("spec-label", Look.new(bg: Color::Default))
      expect(theme.style("spec-label", blue)).to eq(Style.new(fg: Color::Yellow))
    end

    it "uses what was registered, and over it what the theme sets" do
      theme.set("spec-heading", Look.new(fg: Color::Green, underline: false))
      expect(theme.style("spec-heading", blue))
        .to eq(Style.new(fg: Color::Green, bg: Color::Blue, attrs: Attr::Bold))
      expect(Theme::DEFAULT.style("spec-heading", blue))
        .to eq(Style.new(fg: Color::Red, bg: Color::Blue, attrs: Attr::Bold | Attr::Underline))
    end

    it "lets a state turn off what the section turns on" do
      expect(theme.style("spec-heading", blue, quiet: true))
        .to eq(Style.new(fg: Color::Red, bg: Color::Blue, attrs: Attr::Underline))
    end

    it "ignores a state that is false" do
      expect(theme.style("spec-button", blue, focused: false, disabled: false)).to eq(blue)
    end

    it "puts a registered state before the section as the theme sets it" do
      theme.set("spec-heading", Look.new(bold: true))
      expect(theme.style("spec-heading", blue, quiet: true).attrs).to eq(Attr::Underline)
    end

    it "lets the later of two states win" do
      theme.set("spec-button", focused: Look.new(fg: Color::Red), disabled: Look.new(fg: Color::Green))
      both = theme.style("spec-button", Style.new(fg: Color::White, bg: Color::Blue), focused: false, disabled: true)
      expect(both).to eq(Style.new(fg: Color::Green, bg: Color::Blue, attrs: Attr::Dim))
      swapped = theme.style("spec-button", blue, disabled: true, focused: true)
      expect(swapped).to eq(Style.new(fg: Color::Red, bg: Color::Green, attrs: Attr::Dim))
    end

    it "replaces what the theme set before" do
      theme.set("spec-label", Look.new(fg: Color::Red))
      theme.set("spec-label", Look.new(bold: true))
      expect(theme.style("spec-label", blue)).to eq(blue.copy_with(attrs: Attr::Bold))
    end
  end

  describe "#style with reverse" do
    let(button) { Look.new(fg: Color::White, bg: Color::Green) }

    it "exchanges the colours seen" do
      theme.set("spec-button", button)
      expect(theme.style("spec-button", blue, focused: true)).to eq(Style.new(fg: Color::Green, bg: Color::White))
    end

    it "leaves colours set with it, or after it, as they are" do
      theme.set("spec-button", button, focused: Look.new(bg: Color::Yellow))
      expect(theme.style("spec-button", blue, focused: true)).to eq(Style.new(fg: Color::Green, bg: Color::Yellow))
      theme.set("spec-label", Look.new(reverse: true, bg: Color::Red))
      expect(theme.style("spec-label", blue)).to eq(Style.new(fg: Color::Blue, bg: Color::Red))
    end

    it "can be turned off by the theme" do
      theme.set("spec-button", button, focused: Look.new(reverse: false, bg: Color::Yellow))
      expect(theme.style("spec-button", blue, focused: true)).to eq(Style.new(fg: Color::White, bg: Color::Yellow))
    end

    it "is not undone by being set twice" do
      theme.set("spec-button", button, focused: Look.new(reverse: true))
      expect(theme.style("spec-button", blue, focused: true)).to eq(Style.new(fg: Color::Green, bg: Color::White))
    end

    it "asks the terminal to reverse its own colours" do
      expect(theme.style("spec-button", Style::DEFAULT, focused: true)).to eq(Style.new(attrs: Attr::Reverse))
    end

    it "asks the terminal to reverse when one colour is its own" do
      base = Style.new(fg: Color::Red)
      expect(theme.style("spec-button", base, focused: true)).to eq(Style.new(fg: Color::Red, attrs: Attr::Reverse))
    end

    it "asks for no reverse once both colours have been set" do
      theme.set("spec-button", focused: Look.new(fg: Color::Default, bg: Color::Blue))
      expect(theme.style("spec-button", Style::DEFAULT, focused: true)).to eq(Style.new(bg: Color::Blue))
    end

    it "keeps to the colours seen when what is drawn on is reversed" do
      base = Style.new(attrs: Attr::Reverse)
      expect(theme.style("spec-label", base)).to eq(base)
      expect(theme.style("spec-button", base, focused: true)).to eq(Style::DEFAULT)
      theme.set("spec-label", Look.new(bg: Color::Blue))
      expect(theme.style("spec-label", base)).to eq(Style.new(fg: Color::Blue, attrs: Attr::Reverse))
    end
  end

  describe "a section that starts from another" do
    it "looks like it, in this theme too, until something is set" do
      theme.set("spec-row", Look.new(bg: Color::Green), selected: Look.new(fg: Color::White))
      expect(theme.style("spec-search-row", blue)).to eq(theme.style("spec-row", blue))
      expect(theme.style("spec-search-row-last", blue, selected: true))
        .to eq(Style.new(fg: Color::White, bg: Color::Green, attrs: Attr::Bold | Attr::Italic))
      theme.set("spec-search-row", Look.new(bg: Color::Red))
      expect(theme.style("spec-search-row", blue)).to eq(Style.new(fg: Color::Yellow, bg: Color::Red))
      expect(theme.style("spec-row", blue)).to eq(Style.new(fg: Color::Yellow, bg: Color::Green))
    end

    it "keeps what a state of the other sets, over what it sets for itself" do
      theme.set("spec-row", selected: Look.new(bg: Color::Yellow))
      theme.set("spec-search-row", Look.new(bg: Color::Blue))
      expect(theme.style("spec-search-row", blue, selected: true).bg).to eq(Color::Yellow)
      theme.set("spec-search-row", Look.new(bg: Color::Blue), selected: Look.new(bg: Color::Red))
      expect(theme.style("spec-search-row", blue, selected: true).bg).to eq(Color::Red)
    end

    it "has the same states, and its own" do
      expect(Theme.registry["spec-search-row"]).to eq(["selected", "focused", "busy"])
      expect(theme.style("spec-search-row", blue, selected: true, busy: true).attrs).to eq(Attr::Bold | Attr::Dim)
      expect { theme.style("spec-row", blue, busy: true) }.to raise_error(ArgumentError, "Section 'spec-row' has no state 'busy'")
    end

    it "has the border of the other" do
      theme.set("spec-frame", active: Look.new(border: Border::Heavy))
      expect([theme.border("spec-search-frame"), theme.border("spec-search-frame", active: true)]).to eq([Border::Rounded, Border::Heavy])
    end

    it "must start from one that is registered" do
      expect { Theme.register("spec-lost", like: "spec-nothing") }
        .to raise_error(ArgumentError, "No section 'spec-nothing' is registered")
    end
  end

  describe "#border" do
    it "is the one set last, or single" do
      expect({theme.border("spec-label"), theme.border("spec-frame"),
              theme.border("spec-frame", active: true, moving: false),
              theme.border("spec-frame", active: true, moving: true)})
        .to eq({Border::Single, Border::Rounded, Border::Double, Border::Heavy})
    end
  end

  describe "names" do
    it "must be registered to be used" do
      expect { theme.style("spec-buton", blue) }.to raise_error(ArgumentError, "No section 'spec-buton' is registered")
      expect { theme.style("spec-button", blue, focussed: false) }
        .to raise_error(ArgumentError, "Section 'spec-button' has no state 'focussed'")
    end

    it "must be registered to be set" do
      expect { theme.set("spec-buton") }.to raise_error(ArgumentError, "No section 'spec-buton' is registered")
      expect { theme.set("spec-button", focussed: Look.new) }
        .to raise_error(ArgumentError, "Section 'spec-button' has no state 'focussed'")
    end

    it "can be registered only once" do
      expect { Theme.register("spec-label") }
        .to raise_error(ArgumentError, "Section 'spec-label' is already registered")
    end
  end
end
