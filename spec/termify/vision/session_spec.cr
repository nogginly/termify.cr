require "../../spec_helper"
require "../../../src/termify/vision"

private alias Session = Termify::Vision::Session
private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers
private alias Resize = Termify::Vision::Resize

# A terminal that behaves as a real one for a session: it can be drawn on and
# asked, has whatever size it is given, and counts raw mode. Its input is
# *reply* and then nothing more, unless another is given. In place of
# signalling the spec run, it writes `<stop>` and `<interrupt>`.
private class SessionTerminal < Termify::Terminal
  getter raw_entered = 0
  getter raw_restored = 0

  property size : Termify::Terminal::Size = Termify::Terminal::Size.new(4, 2)

  def initialize(reply : String = "\e[?62c", output : IO = IO::Memory.new, input : IO = IO::Memory.new(reply))
    super(input, output)
  end

  def interactive? : Bool
    true
  end

  def output_tty? : Bool
    true
  end

  def suspend_process : Nil
    output << "<stop>"
  end

  def interrupt_process : Bool
    output << "<interrupt>"
    true
  end

  def enter_raw_input(all_keys : Bool = false) : Termify::Terminal::RawInput
    @raw_entered += 1
    Termify::Terminal::RawInput.new { @raw_restored += 1 }
  end
end

# Yield a terminal whose input stays open after its first reply, what is
# written to it, and the end to type into.
private def with_open_input(&)
  reader, writer = IO.pipe
  writer.print "\e[?62c"
  written = IO::Memory.new
  yield SessionTerminal.new(output: written, input: reader), written, writer
ensure
  reader.try(&.close)
  writer.try(&.close)
end

Spectator.describe Termify::Vision::Session do
  let(negotiate) { "\e[?2026$p\e[?u\e[c" }
  let(enter) { "\e[?1049h\e[?25l\e[?2004h" }
  let(leave) { "\e[?2026l\e[0m\e[?2004l\e[?25h\e[?1049l" }

  it "negotiates, takes over the screen, then gives it back in reverse" do
    written = IO::Memory.new
    Session.open(SessionTerminal.new(output: written), trap_signals: false) { }
    expect(written.to_s).to eq(negotiate + enter + leave)
  end

  it "turns on CSI u and the mouse inside the alternate screen, when it has them" do
    written = IO::Memory.new
    term = SessionTerminal.new("\e[?0u\e[?62c", written)
    Session.open(term, trap_signals: false, mouse: :click) { }
    expect(written.to_s).to eq(negotiate +
                               "\e[?1049h\e[?25l\e[>1u\e[?2004h\e[?1000h\e[?1006h" +
                               "\e[?2026l\e[0m\e[?1000l\e[?1002l\e[?1003l\e[?1015l\e[?1006l" +
                               "\e[?2004l\e[<u\e[?25h\e[?1049l")
  end

  it "shapes the cursor for as long as it has the screen" do
    output = IO::Memory.new
    Session.open(SessionTerminal.new(output: output), trap_signals: false, cursor: :bar) { }
    expect(output.to_s.scan(/\e\[(?:\?1049[hl]|\d q)/).map(&.[0])).to eq(["\e[?1049h", "\e[6 q", "\e[0 q", "\e[?1049l"])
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

  it "puts back the handler a signal had before the session" do
    handler = ->(_signal : Signal) { }
    Signal::TERM.trap(&handler)
    during = Session.open(SessionTerminal.new) { Signal::TERM.trap_handler? == handler }
    found = Signal::TERM.trap_handler?
    Signal::TERM.reset
    expect({during, found}).to eq({false, handler})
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

  describe "#next_event" do
    it "returns what was typed, then raises when the input has ended" do
      Session.open(SessionTerminal.new("\e[?62cq\e[A"), trap_signals: false) do |session|
        expect([session.next_event, session.next_event]).to eq([Key.new('q'), Key.new(Key::Name::Up)])
        expect { session.next_event }.to raise_error(IO::EOFError)
      end
    end

    it "returns nil when nothing happens in time" do
      with_open_input do |term, _, _|
        expect(Session.open(term, trap_signals: false, &.next_event(10.milliseconds))).to be_nil
      end
    end

    it "returns nil when another fiber wakes it" do
      with_open_input do |term, _, _|
        event = Session.open(term, trap_signals: false) do |session|
          spawn { session.wake }
          session.next_event
        end
        expect(event).to be_nil
      end
    end

    it "sees input that has already arrived when given no time at all" do
      with_open_input do |term, _, typing|
        event = Session.open(term, trap_signals: false) do |session|
          typing.print "a"
          found = nil
          100.times { found ||= session.next_event(0.seconds) }
          found
        end
        expect(event).to eq(Key.new('a'))
      end
    end

    it "takes a lone ESC as the Escape key after the escape timeout" do
      with_open_input do |term, _, typing|
        event = Session.open(term, trap_signals: false) do |session|
          session.escape_timeout = 5.milliseconds
          typing.print "\e"
          session.next_event(2.seconds)
        end
        expect(event).to eq(Key.new(Key::Name::Escape))
      end
    end

    it "resizes the surface before returning a resize" do
      with_open_input do |term, _, _|
        Session.open(term, trap_signals: false) do |session|
          term.size = Termify::Terminal::Size.new(6, 3)
          event = session.next_event(2.seconds)
          expect({event, session.surface.width, session.surface.height}).to eq({Resize.new(6, 3), 6, 3})
        end
      end
    end

    it "asks for a redraw on SIGWINCH even when the size is the same" do
      with_open_input do |term, _, _|
        Session.open(term) do |session|
          session.present
          Process.signal(Signal::WINCH, Process.pid)
          expect({session.next_event(2.seconds), session.present}).to eq({Resize.new(4, 2), true})
        end
      end
    end

    it "gives the screen back and takes it again on SIGCONT" do
      with_open_input do |term, written, _|
        Session.open(term) do |session|
          written.clear
          Process.signal(Signal::CONT, Process.pid)
          expect({session.next_event(2.seconds), written.to_s}).to eq({Resize.new(4, 2), leave + enter})
        end
      end
    end
  end

  describe "control keys" do
    it "suspends on Ctrl-Z: gives the screen back, stops, takes it again" do
      with_open_input do |term, written, typing|
        Session.open(term, trap_signals: false) do |session|
          written.clear
          typing.print "\u001a"
          expect({session.next_event(2.seconds), written.to_s}).to eq({Resize.new(4, 2), leave + "<stop>" + enter})
        end
      end
    end

    it "closes before interrupting on Ctrl-C when nothing handles SIGINT" do
      with_open_input do |term, written, typing|
        Session.open(term, trap_signals: false) do |session|
          written.clear
          typing.print "\e[99;5u"
          expect { session.next_event(2.seconds) }.to raise_error(IO::EOFError)
          expect(written.to_s).to eq(leave + "<interrupt>")
        end
      end
    end

    it "leaves the session open on Ctrl-C when the application handles SIGINT" do
      Signal::INT.trap { }
      with_open_input do |term, written, typing|
        Session.open(term, trap_signals: false) do |session|
          written.clear
          typing.print "\u0003a"
          expect({session.next_event(2.seconds), written.to_s}).to eq({Key.new('a'), "<interrupt>"})
        end
      end
    ensure
      Signal::INT.reset
    end

    it "delivers both as keys when asked to" do
      with_open_input do |term, _, typing|
        events = Session.open(term, trap_signals: false, control_keys: false) do |session|
          typing.print "\u0003\u001a"
          [session.next_event(2.seconds), session.next_event(2.seconds)]
        end
        expect(events).to eq([Key.new('c', Modifiers::Ctrl), Key.new('z', Modifiers::Ctrl)])
      end
    end
  end
end
