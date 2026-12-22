require "../../spec_helper"
require "../../../src/termify/vision"

private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers

Spectator.describe Termify::Vision::Key do
  it "matches a character only with exactly the modifiers asked for" do
    plain = Key.new('c')
    ctrl = Key.new('c', Modifiers::Ctrl)
    expect({plain.char?('c'), plain.char?('c', :ctrl), ctrl.char?('c'), ctrl.char?('c', :ctrl)})
      .to eq({true, false, false, true})
  end

  it "matches a name only with exactly the modifiers asked for" do
    plain = Key.new(Key::Name::Left)
    ctrl = Key.new(Key::Name::Left, Modifiers::Ctrl)
    expect({plain.name?(:left), plain.name?(:left, :ctrl), ctrl.name?(:left), ctrl.name?(:left, :ctrl)})
      .to eq({true, false, false, true})
  end

  it "never matches a character against a name" do
    expect({Key.new('a').name?(:up), Key.new(Key::Name::Up).char?('A')}).to eq({false, false})
  end
end
