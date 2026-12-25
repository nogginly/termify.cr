require "../../spec_helper"
require "../../../src/termify/ansi"

private alias ANSI = Termify::ANSI

Spectator.describe Termify::ANSI do
  describe ".color?" do
    it "finds names from either enum, however they are written" do
      expect({ANSI.color?("light_blue"), ANSI.color?("LightBlue"), ANSI.color?("deep_sky_blue1"), ANSI.color?("DeepSkyBlue1")})
        .to eq({Colorize::ColorANSI::LightBlue, Colorize::ColorANSI::LightBlue,
                ANSI::Color256::DeepSkyBlue1, ANSI::Color256::DeepSkyBlue1})
    end

    it "prefers the terminal's palette for a name in both" do
      expect(ANSI.color?("blue")).to eq(Colorize::ColorANSI::Blue)
    end

    it "reads hexadecimal in either case" do
      expect({ANSI.color?("#ff8000"), ANSI.color?("#FF8000")})
        .to eq({Colorize::ColorRGB.new(255, 128, 0), Colorize::ColorRGB.new(255, 128, 0)})
    end

    it "is nil for anything else" do
      expect(["", "gren", "#ff80", "#ff80001", "#ff800g", "x#ff8000", "12"].map { |name| ANSI.color?(name) }.uniq!).to eq([nil])
    end
  end
end
