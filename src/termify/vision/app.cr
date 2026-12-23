module Termify::Vision
  # Runs a tree of views on a terminal: takes events from a `Session`, routes each
  # to a view, and draws. The only part of windowing that knows of a terminal.
  #
  # ```
  # Termify::Vision::App.run(root) do |app|
  #   app.on_event { |event| app.quit if event.is_a?(Termify::Vision::Key) && event.char?('q') }
  # end
  # ```
  class App
    # How long to go on taking waiting events before drawing a frame.
    private BATCH = 16.milliseconds

    # The view that fills the screen.
    getter root : View

    @on_event : (Event ->)? = nil
    @quitting = false

    def initialize(@root : View)
      @router = EventRouter.new(root)
    end

    # Yield an app for *root* to be set up, then run it on *terminal* until
    # `#quit`. The terminal is not touched before the block returns. See
    # `Session.open` for the other arguments.
    def self.run(root : View, terminal : Terminal = Terminal.new, trap_signals : Bool = true,
                 mouse : MouseTracking = MouseTracking::Drag, control_keys : Bool = true, & : App ->) : Nil
      app = new(root)
      yield app
      Session.open(terminal, trap_signals, mouse, control_keys) { |session| app.run(session) }
    end

    # Call the block with every event that no view handled.
    def on_event(&block : Event ->) : Nil
      @on_event = block
    end

    # End `#run` once the current event has been dealt with.
    def quit : Nil
      @quitting = true
    end

    # Run on a session that is already open, until `#quit`. Raises `IO::EOFError`
    # if the input ends first.
    def run(session : Session) : Nil
      @router.route(Resize.new(session.surface.width, session.surface.height))
      until @quitting
        draw(session)
        take_events(session)
      end
    end

    # Everything is drawn every time, back to front. `Session#present` sends only
    # the cells that changed.
    private def draw(session : Session) : Nil
      painter = Painter.new(session.surface)
      painter.fill
      root.draw(painter.within(root.bounds))
      session.present
    end

    # Wait for an event, then take whatever else is waiting, so that a burst of
    # them, as in a fast drag, costs one frame rather than one each.
    private def take_events(session : Session) : Nil
      dispatch(session.next_event)
      deadline = Time.instant + BATCH
      until @quitting || Time.instant >= deadline
        event = session.next_event(Time::Span.zero)
        break unless event
        dispatch(event)
      end
    end

    private def dispatch(event : Event?) : Nil
      return unless event
      @on_event.try(&.call(event)) unless @router.route(event)
    end
  end
end
