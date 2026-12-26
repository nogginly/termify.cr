require "../../spec_helper"

Spectator.describe Termify::ANSI::Clipboard do
  it "sends the text encoded, so that nothing in it can end the sequence" do
    expect(Termify::ANSI::Clipboard.copy("h\u00e9\a\n")).to eq("\e]52;c;aMOpBwo=\a")
  end
end
