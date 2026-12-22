require "../../spec_helper"

Spectator.describe Termify::ANSI::Paste do
  it "turns bracketed paste on and off" do
    expect({Termify::ANSI::Paste.enable, Termify::ANSI::Paste.disable}).to eq({"\e[?2004h", "\e[?2004l"})
  end
end
