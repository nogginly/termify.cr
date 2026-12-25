require "../../spec_helper"
require "../../../src/termify/vision"

private alias Color = Colorize::ColorANSI
private alias Look = Termify::Vision::Look
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias Style = Termify::Vision::Style
private alias Surface = Termify::Vision::Surface
private alias Theme = Termify::Vision::Theme

Theme.register("spec-panel")
Theme.register("spec-item", focused: Look.new(reverse: true))
Theme.register("spec-edge", active: Look.new(border: Painter::Border::Double))

Spectator.describe Termify::Vision::Painter do
  let(surface) { Surface.new(6, 3) }
  let(painter) { Painter.new(surface) }

  describe "#text" do
    it "advances by width and returns the next column" do
      expect(painter.text(0, 0, "a漢b")).to eq(4)
      expect(surface.to_s).to eq("a漢b  \n      \n      ")
    end

    it "returns the next column even past the edge" do
      expect(painter.text(4, 0, "abcd")).to eq(8)
      expect(surface.to_s).to eq("    ab\n      \n      ")
    end

    it "writes a blank where a wide glyph would cross the edge" do
      painter.text(0, 1, "漢字漢")
      expect(surface.to_s).to eq("      \n漢字漢\n      ")
      painter.text(1, 2, "漢字漢")
      expect(surface.to_s).to eq("      \n漢字漢\n 漢字 ")
    end

    it "applies the style to every glyph" do
      red = Style.new(fg: Colorize::ColorANSI::Red)
      painter.text(0, 0, "a漢", red)
      expect([surface[0, 0].style, surface[1, 0].style, surface[2, 0].style]).to eq([red, red, red])
    end
  end

  describe "#within" do
    it "draws relative to the sub-area and only inside it" do
      inner = painter.within(Rect.new(2, 1, 3, 1))
      inner.text(0, 0, "abcdef")
      inner.text(0, 1, "below")
      expect(surface.to_s).to eq("      \n  abc \n      ")
    end

    it "cannot draw outside its parent, however it is nested" do
      outer = painter.within(Rect.new(1, 0, 3, 3))
      outer.within(Rect.new(-1, -1, 10, 10)).fill(char: '#')
      expect(surface.to_s).to eq(" ###  \n ###  \n ###  ")
    end

    it "keeps the whole area, and limits what shows to the surface" do
      inner = painter.within(Rect.new(4, 2, 10, 10))
      expect({inner.area, inner.bounds, inner.clip})
        .to eq({Rect.new(4, 2, 10, 10), Rect.new(0, 0, 10, 10), Rect.new(4, 2, 2, 1)})
    end

    it "cuts off content that hangs over the left edge, rather than sliding it" do
      painter.within(Rect.new(-3, 0, 10, 1)).text(0, 0, "abcdefghij")
      expect(surface.to_s).to eq("defghi\n      \n      ")
    end

    it "blanks the half that shows of a wide glyph cut by the left edge" do
      painter.fill(char: '.')
      painter.within(Rect.new(-1, 0, 6, 1)).text(0, 0, "漢字")
      expect(surface.to_s).to eq(" 字...\n......\n......")
    end

    it "cuts off a border that hangs over the right and bottom edges" do
      painter.within(Rect.new(3, 1, 6, 4)).border
      expect(surface.to_s).to eq("      \n   ┌──\n   │  ")
    end

    it "cuts off a border at its parent's edge, however it is nested" do
      painter.within(Rect.new(1, 0, 3, 3)).within(Rect.new(-1, -1, 4, 2)).border
      expect(surface.to_s).to eq(" ──┘  \n      \n      ")
    end
  end

  describe "#fill" do
    it "fills a rectangle" do
      painter.fill(Rect.new(1, 1, 3, 2), char: '.')
      expect(surface.to_s).to eq("      \n ...  \n ...  ")
    end

    it "fills with a wide glyph every other column, blanking a straddle" do
      painter.fill(Rect.new(0, 0, 5, 1), char: '漢')
      expect(surface.to_s).to eq("漢漢  \n      \n      ")
    end

    it "keeps a wide fill in step with a rectangle that starts off the left edge" do
      painter.fill(Rect.new(-1, 0, 6, 1), char: '漢')
      expect(surface.to_s).to eq(" 漢漢 \n      \n      ")
    end
  end

  describe "#border" do
    it "frames the edge of a rectangle" do
      painter.border(Rect.new(0, 0, 4, 3))
      expect(surface.to_s).to eq("┌──┐  \n│  │  \n└──┘  ")
    end

    it "draws each line style" do
      drawn = Painter::Border.values.map do |kind|
        small = Surface.new(3, 2)
        Painter.new(small).border(kind: kind)
        small.to_s
      end
      expect(drawn).to eq(["┌─┐\n└─┘", "╔═╗\n╚═╝", "╭─╮\n╰─╯", "┏━┓\n┗━┛"])
    end

    it "is clipped by the painter's area" do
      painter.within(Rect.new(0, 0, 3, 3)).border(Rect.new(0, 0, 6, 3))
      expect(surface.to_s).to eq("┌──   \n│     \n└──   ")
    end

    it "draws nothing for an empty rectangle" do
      painter.border(Rect.new(0, 0, 0, 3))
      expect(surface.to_s).to eq("      \n      \n      ")
    end
  end

  describe "drawing on a base" do
    let(blue) { Style.new(fg: Color::Yellow, bg: Color::Blue) }

    it "draws in its colours when given no style" do
      on_blue = Painter.new(surface, base: blue)
      on_blue.fill
      on_blue.border
      on_blue.text(1, 1, "a漢")
      expect(surface.to_s).to eq("┌────┐\n│a漢 │\n└────┘")
      expect(styles).to eq([blue])
    end

    it "takes no attributes from it" do
      expect(Painter.new(surface, base: blue.copy_with(attrs: Style::Attr::Bold)).base).to eq(blue)
    end

    it "still draws in the terminal's own colours when told to" do
      Painter.new(surface, base: blue).fill(style: Style::DEFAULT)
      expect(styles).to eq([Style::DEFAULT])
    end
  end

  describe "with a theme" do
    let(theme) do
      Theme.new.tap do |theme|
        theme.set("spec-panel", Look.new(fg: Color::Yellow, bg: Color::Blue, bold: true))
        theme.set("spec-item", Look.new(fg: Color::White))
        theme.set("spec-edge", active: Look.new(fg: Color::Red))
      end
    end
    let(painter) { Painter.new(surface, theme: theme) }
    let(panel) { Style.new(fg: Color::Yellow, bg: Color::Blue) }

    it "paints a background, and gives its colours to what is drawn on it" do
      painter.text(0, 0, "behind")
      on_panel = painter.within(Rect.new(1, 0, 4, 3)).on("spec-panel")
      on_panel.within(Rect.new(1, 1, 2, 1)).text(0, 0, "ab")
      expect(surface.to_s).to eq("b    d\n  ab  \n      ")
      expect((0...6).map { |column| surface[column, 1].style })
        .to eq([Style::DEFAULT, panel, panel, panel, panel, Style::DEFAULT])
    end

    it "leaves the painter it came from as it was" do
      painter.on("spec-panel")
      expect(painter.base).to eq(Style::DEFAULT)
    end

    it "finds styles in the theme, over the colours drawn on" do
      on_panel = painter.on("spec-panel").within(Rect.new(1, 1, 2, 1))
      expect({on_panel.style("spec-item", focused: false), on_panel.style("spec-item", focused: true)})
        .to eq({Style.new(fg: Color::White, bg: Color::Blue), Style.new(fg: Color::Blue, bg: Color::White)})
    end

    it "draws a frame in the style and with the border of a section" do
      painter.frame("spec-edge", active: false)
      expect(surface.to_s).to eq("┌────┐\n│    │\n└────┘")
      painter.frame("spec-edge", active: true)
      expect(surface.to_s).to eq("╔════╗\n║    ║\n╚════╝")
      expect({surface[0, 0].style, surface[1, 1].style}).to eq({Style.new(fg: Color::Red), Style::DEFAULT})
    end
  end

  # Every style on the surface, once each.
  private def styles : Array(Style)
    (0...3).flat_map { |row| (0...6).map { |column| surface[column, row].style } }.uniq!
  end
end
