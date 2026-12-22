require "../spec_helper"

Spectator.describe Termify::ANSI do
  describe "constants" do
    it "RESET is the SGR reset sequence" do
      expect(Termify::ANSI::RESET).to eq("\e[0m")
    end

    it "BOLD is SGR 1" do
      expect(Termify::ANSI::BOLD).to eq("\e[1m")
    end

    it "ITALIC is SGR 3" do
      expect(Termify::ANSI::ITALIC).to eq("\e[3m")
    end

    it "UNDERLINE is SGR 4" do
      expect(Termify::ANSI::UNDERLINE).to eq("\e[4m")
    end

    it "STRIKETHROUGH is SGR 9" do
      expect(Termify::ANSI::STRIKETHROUGH).to eq("\e[9m")
    end
  end

  describe ".fg (Color256)" do
    it "produces the correct 256-color foreground sequence" do
      expect(Termify::ANSI.fg(Colorize::Color256.new(196))).to eq("\e[38;5;196m")
    end
  end

  describe ".bg (Color256)" do
    it "produces the correct 256-color background sequence" do
      expect(Termify::ANSI.bg(Colorize::Color256.new(21))).to eq("\e[48;5;21m")
    end
  end

  describe ".fg (ColorRGB)" do
    it "produces the correct truecolor foreground sequence" do
      expect(Termify::ANSI.fg(Colorize::ColorRGB.new(255, 128, 0))).to eq("\e[38;2;255;128;0m")
    end
  end

  describe ".bg (ColorRGB)" do
    it "produces the correct truecolor background sequence" do
      expect(Termify::ANSI.bg(Colorize::ColorRGB.new(0, 0, 0))).to eq("\e[48;2;0;0;0m")
    end
  end

  describe "ANSI::Color256 enum" do
    # Enum values are auto-assigned from 0; spot-check canonical 256-color indices.
    it "Black is index 0" do
      expect(Termify::ANSI::Color256::Black.value).to eq(0)
    end

    it "Red is index 9" do
      expect(Termify::ANSI::Color256::Red.value).to eq(9)
    end

    it "Blue is index 12" do
      expect(Termify::ANSI::Color256::Blue.value).to eq(12)
    end

    it "White is index 15" do
      expect(Termify::ANSI::Color256::White.value).to eq(15)
    end

    describe ".fg" do
      it "produces the correct 256-color foreground sequence for a named Color256" do
        expect(Termify::ANSI.fg(Termify::ANSI::Color256::Red)).to eq("\e[38;5;9m")
      end

      it "produces the correct 256-color foreground sequence for a high-index Color256" do
        # Grey93 is the last entry, index 255
        expect(Termify::ANSI.fg(Termify::ANSI::Color256::Grey93)).to eq("\e[38;5;255m")
      end
    end

    describe ".bg" do
      it "produces the correct 256-color background sequence for a named Color256" do
        expect(Termify::ANSI.bg(Termify::ANSI::Color256::Blue)).to eq("\e[48;5;12m")
      end
    end
  end

  describe ".fg (ColorANSI)" do
    it "uses the colour's own code, and 39 for the terminal's default" do
      expect([Termify::ANSI.fg(Colorize::ColorANSI::Red), Termify::ANSI.fg(Colorize::ColorANSI::Default)])
        .to eq(["\e[31m", "\e[39m"])
    end
  end

  describe ".bg (ColorANSI)" do
    it "adds 10 to the colour's code, giving 49 for the terminal's default" do
      expect([Termify::ANSI.bg(Colorize::ColorANSI::Red), Termify::ANSI.bg(Colorize::ColorANSI::Default)])
        .to eq(["\e[41m", "\e[49m"])
    end
  end

  describe ".fg_params and .bg_params" do
    it "are the sequences' parameters, without the escape" do
      colors = [Colorize::ColorANSI::Red, Termify::ANSI::Color256::Red, Colorize::ColorRGB.new(1, 2, 3)] of Termify::ANSI::Color
      expect(colors.map { |color| {Termify::ANSI.fg_params(color), Termify::ANSI.bg_params(color)} })
        .to eq([{"31", "41"}, {"38;5;9", "48;5;9"}, {"38;2;1;2;3", "48;2;1;2;3"}])
    end
  end

  describe "DEVICE_ATTRIBUTES_REQUEST" do
    it "is the primary device attributes request" do
      expect(Termify::ANSI::DEVICE_ATTRIBUTES_REQUEST).to eq("\e[c")
    end
  end

  describe ".nearest_256" do
    it "maps colours on the cube to their own entries" do
      colors = [{0, 0, 0}, {255, 255, 255}, {255, 0, 0}, {0, 135, 255}]
      expect(colors.map { |(red, green, blue)| Termify::ANSI.nearest_256(Colorize::ColorRGB.new(red.to_u8, green.to_u8, blue.to_u8)).value })
        .to eq([16_u8, 231_u8, 196_u8, 33_u8])
    end

    it "prefers the grey ramp for greys between cube levels" do
      expect([{8, 8, 8}, {128, 128, 128}].map { |(red, green, blue)| Termify::ANSI.nearest_256(Colorize::ColorRGB.new(red.to_u8, green.to_u8, blue.to_u8)).value })
        .to eq([232_u8, 244_u8])
    end

    it "picks the nearest cube colour for colours off the cube" do
      expect(Termify::ANSI.nearest_256(Colorize::ColorRGB.new(200, 100, 50)).value).to eq(167_u8)
    end
  end

  describe ".sgr" do
    it "wraps parameters in one sequence" do
      expect(Termify::ANSI.sgr("0;1;38;5;3")).to eq("\e[0;1;38;5;3m")
    end

    it "is empty for no parameters, rather than a reset" do
      expect(Termify::ANSI.sgr("")).to be_empty
    end
  end

  describe ".repeat" do
    it "returns empty string for n=0" do
      expect(Termify::ANSI.repeat("-", 0)).to eq("")
    end

    it "returns empty string for negative n" do
      expect(Termify::ANSI.repeat("-", -1)).to eq("")
    end

    it "returns the char itself for n=1" do
      expect(Termify::ANSI.repeat("-", 1)).to eq("-")
    end

    it "returns char + REP sequence for n>1" do
      expect(Termify::ANSI.repeat("-", 3)).to eq("-\e[2b")
    end

    it "REP count is n-1" do
      expect(Termify::ANSI.repeat("*", 5)).to eq("*\e[4b")
    end
  end
end
