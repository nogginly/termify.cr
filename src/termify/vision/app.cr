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

    # How everything looks. Another theme shows from the next frame on.
    property theme : Theme

    # What `#copy` uses. Replace it to copy in some other way.
    property clipboard : Clipboard = Clipboard.new

    @on_event : (Event ->)? = nil
    @quitting = false

    # The session being run on, to be woken by other fibers.
    @session : Session? = nil

    @posted = [] of Proc(Nil)
    @lock = Mutex.new

    def initialize(@root : View, @theme : Theme = Theme::DEFAULT)
      @router = EventRouter.new(root)
      root.copier = ->copy(String)
      root.timer = ->(span : Time::Span, block : Proc(Nil)) { after(span, &block) }
    end

    # Yield an app for *root* to be set up, then run it on *terminal* until
    # `#quit`, with the looks in *theme*. The terminal is not touched before the
    # block returns. See `Session.open` for the other arguments.
    #
    # The cursor is a bar, since in text it stands between two characters. Give
    # `ANSI::Cursor::Shape::Terminal` as *cursor* to keep the one the user has set.
    def self.run(root : View, terminal : Terminal = Terminal.new, trap_signals : Bool = true,
                 mouse : MouseTracking = MouseTracking::Drag, control_keys : Bool = true,
                 theme : Theme = Theme::DEFAULT,
                 cursor : ANSI::Cursor::Shape = ANSI::Cursor::Shape::BlinkingBar, & : App ->) : Nil
      app = new(root, theme)
      yield app
      Session.open(terminal, trap_signals, mouse, control_keys, cursor) { |session| app.run(session) }
    end

    # Call the block with every event that no view handled.
    def on_event(&block : Event ->) : Nil
      @on_event = block
    end

    # Run the block between frames on the fiber that draws, then draw. Views may
    # only be changed there, so any other fiber must change them through this.
    #
    # ```
    # spawn do
    #   loop do
    #     sleep 1.second
    #     app.post { clock.time = Time.local }
    #   end
    # end
    # ```
    #
    # Returns at once, without waiting for the block. Blocks run in the order
    # posted, and an exception in one ends `#run`. One posted before `#run` runs
    # before the first frame; one posted after `#quit` never does.
    def post(&block : ->) : Nil
      @lock.synchronize { @posted << block }
      @session.try(&.wake)
    end

    # Run the block once, as `#post` does, when *span* has passed. Never, if the app has quit
    # by then.
    #
    # ```
    # status.text = "Saved"
    # app.after(3.seconds) { status.text = "" }
    # ```
    def after(span : Time::Span, &block : ->) : Nil
      spawn do
        sleep span
        post(&block)
      end
    end

    # Put *text* on the user's clipboard, also when that is on another machine, and
    # return how it was sent. Does nothing, and returns `Clipboard::Route::None`,
    # unless the app is running. Call it where views may be changed.
    #
    # ```
    # copy = Termify::Vision::Button.new("Copy")
    # copy.on_press { status.text = "Not copied" if app.copy(label.text).none? }
    # ```
    #
    # `Clipboard::Route::Terminal` alone is a request that the terminal may ignore,
    # so do not claim more than that the text was sent.
    def copy(text : String) : Clipboard::Route
      session = @session
      return Clipboard::Route::None unless session
      clipboard.copy(text, session.terminal.output)
    end

    # End `#run` once the current event or posted block has been dealt with. May be
    # called from any fiber.
    def quit : Nil
      @quitting = true
      @session.try(&.wake)
    end

    # Run on a session that is already open, until `#quit`. Raises `IO::EOFError`
    # if the input ends first.
    def run(session : Session) : Nil
      @session = session
      @router.route(Resize.new(session.surface.width, session.surface.height))
      run_posted
      until @quitting
        draw(session)
        take_events(session)
        run_posted
      end
    ensure
      @session = nil
    end

    # Everything is drawn every time, back to front. `Session#present` sends only
    # the cells that changed.
    private def draw(session : Session) : Nil
      root.update_layout
      painter = Painter.new(session.surface, theme: theme)
      painter.fill
      root.draw(painter.within(root.bounds))
      popup = Popup.open_in(root)
      popup.try(&.draw(painter))
      session.surface.cursor = popup.try(&.content.focused_cursor) || root.focused_cursor
      session.present
    end

    # Run what was waiting when called. A block that posts another does not hold up
    # the next frame.
    private def run_posted : Nil
      blocks = @lock.synchronize do
        taken = @posted
        @posted = [] of Proc(Nil)
        taken
      end
      blocks.each { |block| block.call unless @quitting }
      @router.report_focus
    end

    # Wait for an event or a wake-up, then take whatever else is waiting, so that a
    # burst of events, as in a fast drag, costs one frame rather than one each.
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
