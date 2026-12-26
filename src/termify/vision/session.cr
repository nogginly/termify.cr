module Termify::Vision
  # A full-screen session on a terminal: negotiates capabilities, takes over
  # the screen, delivers input, and gives the screen back.
  #
  # ```
  # Termify::Vision::Session.open do |session|
  #   loop do
  #     Termify::Vision::Painter.new(session.surface).text(0, 0, "Press q to quit")
  #     session.present
  #     event = session.next_event
  #     break if event.is_a?(Termify::Vision::Key) && event.char?('q')
  #   end
  # end
  # ```
  #
  # Opening puts the input in raw mode, switches to the alternate screen, hides
  # the cursor and turns on input reporting, recording each step. Closing undoes
  # them in reverse, after ending any synchronized update and resetting the
  # style, so a session interrupted mid-frame still leaves a clean shell.
  # Closing happens when the block returns or raises, and on Ctrl-C, SIGINT,
  # SIGTERM or SIGHUP, after which the process exits with 128 plus the signal
  # number.
  #
  # Ctrl-Z gives the screen back, stops the process, and takes the screen again
  # when it is continued. That and resizing happen inside `#next_event`, so an
  # application that never calls it does neither.
  class Session
    # Raised by `.open` when the output is not a terminal.
    class NotATerminal < Exception
    end

    # Exit status after Ctrl-C where there is no SIGINT to send: 128 plus 2.
    private INTERRUPTED = 130

    getter terminal : Terminal
    getter capabilities : Capabilities

    # The grid drawn into. It follows the terminal's size, changing only inside
    # `#next_event`.
    getter surface : Surface

    @queue = EventQueue.new

    # Pairs that take over one thing and give it back, in the order to enter.
    @steps = [] of {Proc(Nil), Proc(Nil)}

    # What gives back each step entered so far.
    @undo = [] of Proc(Nil)

    @traps : SignalTraps? = nil
    @closed = false

    # True from a stop this session made until the SIGCONT that follows it.
    @continue_expected = false

    # Open a session on *terminal*, yield it, and close it however the block
    # ends. Returns the block's value.
    #
    # - *mouse* says what the mouse reports; nothing unless asked.
    # - *control_keys* false delivers Ctrl-C and Ctrl-Z as keys, rather than
    #   interrupting and suspending.
    # - *cursor* is the shape of the cursor, wherever it is shown.
    # - *trap_signals* false leaves the process's signal handlers alone. A
    #   resize is then noticed at the next event or timeout, not at once.
    def self.open(terminal : Terminal = Terminal.new, trap_signals : Bool = true,
                  mouse : MouseTracking = MouseTracking::None, control_keys : Bool = true,
                  cursor : ANSI::Cursor::Shape = ANSI::Cursor::Shape::Terminal, & : Session -> _)
      raise NotATerminal.new("Vision needs a terminal for output") unless terminal.output_tty?

      session = new(terminal, mouse, control_keys, cursor)
      begin
        session.start(trap_signals)
        yield session
      ensure
        session.close
      end
    end

    private def initialize(@terminal : Terminal, @mouse : MouseTracking, @control_keys : Bool,
                           @cursor : ANSI::Cursor::Shape)
      @capabilities = Capabilities.negotiate(terminal)
      size = terminal.size
      @surface = Surface.new(size.columns, size.rows)
      @backend = Backend.new(terminal.output, @capabilities.synchronized_output?, @capabilities.truecolor?)
      @reader = InputReader.new(terminal, @queue)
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

    # The next thing that happened, waiting up to *timeout* for it, or for as
    # long as it takes when that is nil. Returns nil when the time runs out, or
    # after `#wake`.
    # Raises `IO::EOFError` when the input has ended and every event before
    # that has been returned.
    #
    # On `Resize`, `surface` already has its new size and the application must
    # draw everything again.
    def next_event(timeout : Time::Span? = nil) : Event?
      deadline = timeout.try { |span| Time.instant + span }
      loop do
        event = screen_event || @queue.shift?
        return event if event

        remaining = deadline.try { |instant| {instant - Time.instant, Time::Span.zero}.max }
        return unless @queue.wait(remaining)
      end
    end

    # Make `#next_event` return nil now, or the next time it has to wait. May be
    # called from any fiber.
    def wake : Nil
      @queue.interrupt
    end

    # How long a lone ESC waits for the rest of a sequence before it counts as
    # the Escape key. Raise it if arrow keys type letters over a slow line.
    # Never waited for on terminals with CSI u.
    def escape_timeout : Time::Span
      @reader.escape_timeout
    end

    # :ditto:
    def escape_timeout=(span : Time::Span) : Time::Span
      @reader.escape_timeout = span
    end

    # :nodoc:
    # Take over the screen. Called by `.open` inside its `ensure`, so a failure
    # partway is undone by `#close`.
    def start(trap_signals : Bool) : Nil
      if trap_signals
        traps = SignalTraps.new { |signal| signalled(signal) }
        @traps = traps
        traps.trap
      end
      plan_steps
      take_over
      @reader.start { |event| control_key?(event) }
    end

    # Give the terminal back: stop reading, end any synchronized update, reset
    # the style, then undo each step of opening in reverse. Signals return to
    # the handlers they had. Closing twice is harmless.
    def close : Nil
      return if @closed
      @closed = true

      @reader.stop
      @queue.finish
      give_back
      @traps.try(&.release)
    end

    # Everything after the alternate screen belongs to it: terminals keep a
    # separate CSI u setting for each screen.
    private def plan_steps : Nil
      raw = Terminal::RawInput.new { }
      enter_raw = -> { raw = terminal.enter_raw_input(all_keys: true); nil }
      leave_raw = -> { raw.restore; nil }
      @steps << {enter_raw, leave_raw}
      plan(ANSI::Screen.switch_to_alternate, ANSI::Screen.switch_to_default)
      plan(ANSI::Cursor.hide, ANSI::Cursor.show)
      plan(ANSI::Cursor.shape(@cursor), ANSI::Cursor.shape(:terminal)) unless @cursor.terminal?
      plan(ANSI::Keyboard.push_csi_u, ANSI::Keyboard.pop_csi_u) if capabilities.csi_u?
      plan(ANSI::Paste.enable, ANSI::Paste.disable)
      plan(@mouse.sequence, ANSI::Mouse.disable) unless @mouse.none?
    end

    # Add a step that writes *starting* to enter and *ending* to leave.
    private def plan(starting : String, ending : String) : Nil
      enter = -> { terminal.output << starting; nil }
      leave = -> { terminal.output << ending; nil }
      @steps << {enter, leave}
    end

    private def take_over : Nil
      @steps.each do |enter, leave|
        enter.call
        @undo << leave
      end
      terminal.output.flush
    end

    private def give_back : Nil
      output = terminal.output
      output << ANSI::Screen.end_synchronized_update << ANSI::RESET
      while leave = @undo.pop?
        output.flush
        leave.call
      end
      output.flush
    end

    # Deal with whatever happened to the screen, and return a `Resize` if the
    # application must draw again. The size is compared every time, which is how
    # a resize is noticed where there is no SIGWINCH.
    private def screen_event : Resize?
      notices = @queue.take_notices
      suspend_process if notices.suspend?
      retake if notices.resume?

      size = terminal.size
      if size.columns != surface.width || size.rows != surface.height
        surface.resize(size.columns, size.rows)
      elsif notices.none?
        return
      else
        surface.full_repaint!
      end
      Resize.new(surface.width, surface.height)
    end

    private def suspend_process : Nil
      give_back
      @continue_expected = true
      terminal.suspend_process
      take_over
    end

    # After a stop that gave no warning, such as SIGSTOP, the shell may have
    # changed anything, so give everything back and take it again.
    private def retake : Nil
      give_back
      take_over
    end

    # A session that stopped the process itself has already taken the screen
    # back by the time this SIGCONT is dealt with.
    private def continued : Nil
      if @continue_expected
        @continue_expected = false
      else
        @queue.notify(:resume)
      end
    end

    # Handle Ctrl-C and Ctrl-Z, which reach a session as input on every
    # terminal. Runs on the reader's fiber, so Ctrl-C works even when the
    # application is not asking for events.
    private def control_key?(event : Event) : Bool
      return false unless @control_keys && event.is_a?(Key)

      if event.char?('c', :ctrl)
        interrupt
        true
      elsif event.char?('z', :ctrl)
        @queue.notify(:suspend)
        true
      else
        false
      end
    end

    # Do what the terminal does for Ctrl-C outside a session. A handler, the
    # session's own among them, decides what happens next; with none the
    # process is about to die, so give the terminal back first.
    private def interrupt : Nil
      close unless SignalTraps.interrupt_handled?
      exit INTERRUPTED unless terminal.interrupt_process
    end

    private def signalled(signal : Signal) : Nil
      {% unless flag?(:windows) %}
        case signal
        when Signal::WINCH then @queue.notify(:redraw)
        when Signal::TSTP  then @queue.notify(:suspend)
        when Signal::CONT  then continued
        else
          close
          exit 128 + signal.value
        end
      {% end %}
    end
  end
end
