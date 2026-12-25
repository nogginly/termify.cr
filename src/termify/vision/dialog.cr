require "./window"

module Termify::Vision
  Theme.register("dialog")
  Theme.register("dialog-frame", active: Look.new(border: Painter::Border::Double),
    arranging: Look.new(border: Painter::Border::Heavy))
  Theme.register("dialog-title", active: Look.new)

  # A modal window: while it is open, all input goes to it. Add it to a `Desktop`
  # or any other `Group` to open it. It closes with an answer of type *T*, or
  # with nil when cancelled, and passes that to the block.
  #
  # ```
  # form = Termify::Vision::Group.new
  # dialog = Termify::Vision::Dialog(Bool).new("Quit?", desktop.centered(30, 5), form) do |answer|
  #   app.quit if answer
  # end
  # desktop.add(dialog)
  # ```
  #
  # Whatever had the focus has it again afterwards. Views behind are still drawn,
  # and may change. Dialogs stack: only the last one opened gets input.
  #
  # Its looks are the theme's sections `dialog`, `dialog-frame` and `dialog-title`,
  # with the same states as a window's.
  class Dialog(T) < Window
    # Whether Escape cancels. A view in the dialog that handles Escape gets it
    # first.
    property? escape_cancels = true

    @on_close : Proc(T?, Nil)

    def initialize(title : String, bounds : Rect, content : View, &on_close : T? ->)
      @on_close = on_close
      super(title, bounds, content)
    end

    def modal? : Bool
      true
    end

    def section : String
      "dialog"
    end

    # Close with *answer*. Does nothing when not open.
    def close(answer : T) : Nil
      finish(answer)
    end

    # Close without an answer. Does nothing when not open.
    def cancel : Nil
      finish(nil)
    end

    def handle(event : Event) : Bool
      return true if super
      return false unless escape_cancels? && event.is_a?(Key) && event.name?(:escape)

      cancel
      true
    end

    private def finish(answer : T?) : Nil
      group = parent
      return unless group

      group.remove(self)
      @on_close.call(answer)
    end
  end
end
