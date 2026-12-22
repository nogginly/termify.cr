require "../../spec_helper"

Spectator.describe Termify::ANSI::Keyboard do
  it "pushes, pops and asks for the CSI u setting" do
    keyboard = Termify::ANSI::Keyboard
    expect({keyboard.push_csi_u, keyboard.pop_csi_u, keyboard.request_csi_u}).to eq({"\e[>1u", "\e[<u", "\e[?u"})
  end
end
