require "../../spec_helper"
require "../../../src/termify/vision"

private alias Capabilities = Termify::Vision::Capabilities

# A terminal whose ends are in memory but which answers queries anyway, and
# whose environment says what *truecolor* says.
private class AnsweringTerminal < Termify::Terminal
  def initialize(reply : String, output : IO = IO::Memory.new, @truecolor : Bool = false)
    super(IO::Memory.new(reply), output)
  end

  def interactive? : Bool
    true
  end

  def truecolor_supported? : Bool
    @truecolor
  end
end

private def synchronized(reply : String) : Bool
  Capabilities.negotiate(AnsweringTerminal.new(reply)).synchronized_output?
end

Spectator.describe Termify::Vision::Capabilities do
  let(da1) { "\e[?62;22c" }

  it "asks about mode 2026 and CSI u, then for device attributes, in one write" do
    written = IO::Memory.new
    Capabilities.negotiate(AnsweringTerminal.new(da1, written))
    expect(written.to_s).to eq("\e[?2026$p\e[?u\e[c")
  end

  it "finds synchronized output when the mode is reported set or reset" do
    expect(["1", "2"].map { |state| synchronized("\e[?2026;#{state}$y#{da1}") }).to eq([true, true])
  end

  it "does not find it when the mode is unrecognised or permanently reset" do
    expect(["0", "4"].map { |state| synchronized("\e[?2026;#{state}$y#{da1}") }).to eq([false, false])
  end

  it "does not find it when device attributes arrive with no mode report" do
    expect(synchronized(da1)).to be_false
  end

  it "finds CSI u when the keyboard setting is reported, whatever it is" do
    replies = ["\e[?0u#{da1}", "\e[?2026;2$y\e[?1u#{da1}", da1]
    expect(replies.map { |reply| Capabilities.negotiate(AnsweringTerminal.new(reply)).csi_u? }).to eq([true, true, false])
  end

  it "supports nothing when nothing answers" do
    capabilities = Capabilities.negotiate(AnsweringTerminal.new(""))
    expect({capabilities.synchronized_output?, capabilities.csi_u?}).to eq({false, false})
  end

  it "reads a device attributes reply longer than the default limit" do
    long_da1 = "\e[?64;1;2;6;9;15;16;17;18;21;22;28;29;31;32c"
    expect(synchronized("\e[?2026;2$y#{long_da1}")).to be_true
  end

  it "asks nothing of a terminal that cannot answer" do
    written = IO::Memory.new
    term = Termify::Terminal.new(IO::Memory.new("\e[?2026;2$y#{da1}"), written)
    expect({Capabilities.negotiate(term).synchronized_output?, written.to_s}).to eq({false, ""})
  end

  it "takes truecolor from the terminal's environment" do
    expect([true, false].map { |value| Capabilities.negotiate(AnsweringTerminal.new(da1, truecolor: value)).truecolor? })
      .to eq([true, false])
  end
end
