require "../../spec_helper"
require "../../../src/termify/vision"

private alias Session = Termify::Vision::Session

# A terminal with both ends in memory that behaves as a real one for a
# session: it can be drawn on and asked, has a fixed size, and counts raw mode.
private class SessionTerminal < Termify::Terminal
  getter raw_entered = 0
  getter raw_restored = 0

  def initialize(reply : String = "\e[?62c", output : IO = IO::Memory.new)
    super(IO::Memory.new(reply), output)
  end

  def interactive? : Bool
    true
  end

  def output_tty? : Bool
    true
  end

  def size : Termify::Terminal::Size
    Termify::Terminal::Size.new(4, 2)
  end

  def enter_raw_input : Termify::Terminal::RawInput
    @raw_entered += 1
    Termify::Terminal::RawInput.new { @raw_restored += 1 }
  end
end

Spectator.describe Termify::Vision::Session do
  let(negotiate) { "\e[?2026$p\e[c" }
  let(enter) { "\e[?1049h\e[?25l" }
  let(leave) { "\e[?2026l\e[0m\e[?25h\e[?1049l" }

  it "negotiates, takes over the screen, then gives it back in reverse" do
    written = IO::Memory.new
    Session.open(SessionTerminal.new(output: written), trap_signals: false) { }
    expect(written.to_s).to eq(negotiate + enter + leave)
  end

  it "keeps the input raw for the whole session and restores it on close" do
    term = SessionTerminal.new
    during = Session.open(term, trap_signals: false) { {term.raw_entered, term.raw_restored} }
    # Negotiation enters and leaves raw mode once by itself, before the session's own.
    expect({during, term.raw_restored}).to eq({ {2, 1}, 2 })
  end

  it "returns the block's value" do
    expect(Session.open(SessionTerminal.new, trap_signals: false) { :done }).to eq(:done)
  end

  it "gives the screen back before an exception from the block propagates" do
    written = IO::Memory.new
    term = SessionTerminal.new(output: written)
    expect { Session.open(term, trap_signals: false) { raise "boom" } }.to raise_error(Exception, "boom")
    expect({written.to_s.ends_with?(leave), term.raw_restored}).to eq({true, term.raw_entered})
  end

  it "closes only once" do
    written = IO::Memory.new
    Session.open(SessionTerminal.new(output: written), trap_signals: false, &.close)
    expect(written.to_s).to eq(negotiate + enter + leave)
  end

  it "leaves the process's signal handlers alone when told not to trap signals" do
    handler = ->(_signal : Signal) { }
    Signal::TERM.trap(&handler)
    Session.open(SessionTerminal.new, trap_signals: false) { }
    found = Signal::TERM.trap_handler?
    Signal::TERM.reset
    expect(found).to eq(handler)
  end

  it "traps signals for the length of the session only" do
    during = Session.open(SessionTerminal.new) { !Signal::TERM.trap_handler?.nil? }
    expect({during, Signal::TERM.trap_handler?.nil?}).to eq({true, true})
  end

  it "refuses an output that is not a terminal, writing nothing" do
    written = IO::Memory.new
    term = Termify::Terminal.new(IO::Memory.new, written)
    expect { Session.open(term, trap_signals: false) { } }.to raise_error(Session::NotATerminal)
    expect(written.to_s).to be_empty
  end

  it "sizes the surface to the terminal" do
    expect(Session.open(SessionTerminal.new, trap_signals: false, &.surface.bounds))
      .to eq(Termify::Vision::Rect.new(0, 0, 4, 2))
  end

  it "presents frames synchronized when the terminal supports it" do
    written = IO::Memory.new
    term = SessionTerminal.new("\e[?2026;2$y\e[?62c", written)
    Session.open(term, trap_signals: false) do |session|
      written.clear
      session.present
    end
    expect(written.to_s).to start_with("\e[?2026h\e[H\e[0m    \e[2;1H    \e[?2026l")
  end

  it "presents frames unsynchronized when it does not" do
    written = IO::Memory.new
    Session.open(SessionTerminal.new(output: written), trap_signals: false) do |session|
      written.clear
      session.present
    end
    expect(written.to_s).to start_with("\e[H\e[0m    \e[2;1H    \e[?2026l\e[0m")
  end
end
