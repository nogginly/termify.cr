require "../../spec_helper"
require "../../../src/termify/vision"

Spectator.describe Termify::Vision::MouseTracking do
  it "starts each level with its own mode, and nothing for None" do
    expect(Termify::Vision::MouseTracking.values.map(&.sequence))
      .to eq(["", "\e[?1000h\e[?1006h", "\e[?1002h\e[?1006h", "\e[?1003h\e[?1006h"])
  end
end
