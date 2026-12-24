module Termify::Vision
  # :nodoc:
  # What an application has yet to be told. The input reader and signal handlers
  # fill it from their own fibers; `Session#next_event` empties it.
  #
  # It has no limit. A full queue would have to block the reader, which would
  # then miss Ctrl-C, or drop what the user typed.
  class EventQueue
    # Something that happened to the screen rather than an event in itself.
    # Repeats before the next `#take_notices` count once.
    @[Flags]
    enum Notice
      # The terminal's contents can no longer be trusted.
      Redraw
      # The user asked to suspend.
      Suspend
      # The process was continued after a stop.
      Resume
    end

    # Longest single wait when none is given. The caller simply waits again.
    private IDLE = 1.hour

    @events = Deque(Event).new
    @notices = Notice::None
    @finished = false
    @interrupted = false
    @lock = Mutex.new
    @wake = Channel(Nil).new(1)

    def push(event : Event) : Nil
      @lock.synchronize { @events.push(event) }
      wake
    end

    def notify(notice : Notice) : Nil
      @lock.synchronize { @notices |= notice }
      wake
    end

    # No more events will be pushed.
    def finish : Nil
      @lock.synchronize { @finished = true }
      wake
    end

    # Make the current `#wait`, or else the next, return false at once.
    def interrupt : Nil
      @lock.synchronize { @interrupted = true }
      wake
    end

    # The oldest event, or nil when there is none yet. Raises `IO::EOFError`
    # when there will never be another.
    def shift? : Event?
      @lock.synchronize do
        event = @events.shift?
        raise IO::EOFError.new("The session's input has ended") if event.nil? && @finished
        event
      end
    end

    # The notices since last asked.
    def take_notices : Notice
      @lock.synchronize do
        taken = @notices
        @notices = Notice::None
        taken
      end
    end

    # Wait until something may have arrived. False when *span* passed first or
    # `#interrupt` was called. Other fibers run even when *span* is zero.
    def wait(span : Time::Span?) : Bool
      select
      when @wake.receive
        !take_interrupt
      when timeout(span || IDLE)
        span.nil?
      end
    end

    private def take_interrupt : Bool
      @lock.synchronize do
        taken = @interrupted
        @interrupted = false
        taken
      end
    end

    private def wake : Nil
      select
      when @wake.send(nil)
      else
        # A wake-up is already waiting.
      end
    end
  end
end
