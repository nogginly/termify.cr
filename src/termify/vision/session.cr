module Termify::Vision
  # A full-screen session on a terminal: negotiates capabilities, takes over
  # the screen, and gives it back.
  #
  # ```
  # Termify::Vision::Session.open do |session|
  #   Termify::Vision::Painter.new(session.surface).text(0, 0, "Hello")
  #   session.present
  # end
  # ```
  #
  # Opening puts the input in raw mode, switches to the alternate screen and
  # hides the cursor, recording each step. Closing undoes them in reverse,
  # after ending any synchronized update and resetting the style, so a session
  # interrupted mid-frame still leaves a clean shell. Closing happens when the
  # block returns or raises, and on SIGINT, SIGTERM or SIGHUP, after which the
  # process exits with 128 plus the signal number.
  class Session
    # Raised by `.open` when the output is not a terminal.
    class NotATerminal < Exception
    end

    {% if flag?(:windows) %}
      private SIGNALS = [] of Signal
    {% else %}
      private SIGNALS = [Signal::INT, Signal::TERM, Signal::HUP]
    {% end %}

    getter terminal : Terminal
    getter capabilities : Capabilities

    # The grid drawn into, sized to the terminal when the session opened.
    getter surface : Surface

    @undo = [] of Proc(Nil)
    @closed = false
    @signals_trapped = false

    # Open a session on *terminal*, yield it, and close it however the block
    # ends. Returns the block's value. Specs pass `trap_signals: false` to
    # leave the process's signal handlers alone.
    def self.open(terminal : Terminal = Terminal.new, trap_signals : Bool = true, & : Session -> _)
      raise NotATerminal.new("Vision needs a terminal for output") unless terminal.output_tty?

      session = new(terminal)
      begin
        session.start(trap_signals)
        yield session
      ensure
        session.close
      end
    end

    private def initialize(@terminal : Terminal)
      @capabilities = Capabilities.negotiate(terminal)
      size = terminal.size
      @surface = Surface.new(size.columns, size.rows)
      @backend = Backend.new(terminal.output, @capabilities.synchronized_output?, @capabilities.truecolor?)
    end

    # Send the terminal whatever changed in `surface` since the last frame.
    # Returns false, having written nothing, when nothing changed.
    def present : Bool
      surface.present(@backend)
    end

    # Bytes written by the last frame that `#present` sent.
    def last_frame_size : Int32
      @backend.last_frame_size
    end

    # :nodoc:
    # Take over the screen. Called by `.open` inside its `ensure`, so a failure
    # partway is undone by `#close`.
    def start(trap_signals : Bool) : Nil
      raw = terminal.enter_raw_input
      @undo << -> { raw.restore; nil }
      push(ANSI::Screen.switch_to_alternate, ANSI::Screen.switch_to_default)
      push(ANSI::Cursor.hide, ANSI::Cursor.show)
      terminal.output.flush
      install_signal_handlers if trap_signals
    end

    # Give the terminal back: end any synchronized update, reset the style,
    # then undo each step of opening in reverse. Closing twice is harmless.
    def close : Nil
      return if @closed
      @closed = true

      output = terminal.output
      output << ANSI::Screen.end_synchronized_update << ANSI::RESET
      @undo.reverse_each do |step|
        output.flush
        step.call
      end
      output.flush
      SIGNALS.each(&.reset) if @signals_trapped
    end

    # Write *enter* now and record *leave* for closing.
    private def push(enter : String, leave : String) : Nil
      terminal.output << enter
      @undo << -> { terminal.output << leave; nil }
    end

    private def install_signal_handlers : Nil
      @signals_trapped = true
      SIGNALS.each do |signal|
        signal.trap do
          close
          exit 128 + signal.value
        end
      end
    end
  end
end
