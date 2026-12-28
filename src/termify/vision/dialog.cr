require "./window"
require "./button"

module Termify::Vision
  Theme.register("dialog")
  Theme.register("dialog-frame", active: Look.new(border: Painter::Border::Double),
    arranging: Look.new(border: Painter::Border::Heavy))
  Theme.register("dialog-title", active: Look.new)

  # :nodoc:
  # The buttons of a dialog, side by side in the middle of a row.
  class ButtonRow < Group
    # Columns between two buttons.
    private GAP = 2

    def layout : Nil
      buttons = visible_children.select(Button)
      column = Math.max((bounds.width - buttons.sum(&.width) - GAP * (buttons.size - 1)) // 2, 0)
      buttons.each do |button|
        button.bounds = Rect.new(column, 0, button.width, 1)
        column += button.width + GAP
      end
    end

    def default : Button?
      children.select(Button).find(&.default?)
    end
  end

  # A modal window: while it is open, all input goes to it. Add it to a `Desktop`
  # or any other `Group` to open it. It closes with an answer of type *T*, or
  # with nil when cancelled, and passes that to the block.
  #
  # Its content can be any view, and `#button` adds buttons beneath that. To ask for
  # some text, for instance:
  #
  # ```
  # name = Termify::Vision::TextField.new
  # dialog = Termify::Vision::Dialog(String).new("Save as", desktop.centered(30, 4), name) do |answer|
  #   save(answer) if answer
  # end
  # dialog.button("Save", default: true) { name.text unless name.text.blank? }
  # dialog.button("Cancel") { dialog.cancel }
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

    @buttons = ButtonRow.new

    def initialize(title : String, bounds : Rect, content : View, &on_close : T? ->)
      @on_close = on_close
      super(title, bounds, content)
    end

    # Add a button to the bottom row, after any others. When it is pressed the block is
    # called, and the dialog closes with the answer it returns. If that is nil, the
    # dialog stays open.
    #
    # Enter presses the *default* button, wherever the focus is, unless the view that
    # has it takes Enter itself, as another button does. The default button has the
    # focus to begin with when nothing in the content can.
    def button(label : String, default : Bool = false, &block : -> T?) : Button
      button = Button.new(label)
      button.on_press do
        answer = block.call
        close(answer) unless answer.nil?
      end
      add(@buttons) unless @buttons.parent
      @buttons.add(button)
      make_default(button) if default
      layout
      button
    end

    def layout : Nil
      super
      return unless @buttons.parent

      inside = content.bounds
      content.bounds = Rect.new(inside.x, inside.y, inside.width, inside.height - 1)
      @buttons.bounds = Rect.new(inside.x, inside.bottom - 1, inside.width, 1)
      @buttons.layout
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
      return false unless event.is_a?(Key)

      if event.name?(:enter) && (button = @buttons.default) && button.visible?
        button.press
        true
      elsif event.name?(:escape) && escape_cancels?
        cancel
        true
      else
        false
      end
    end

    private def make_default(button : Button) : Nil
      @buttons.default.try(&.default=(false))
      button.default = true
      button.focus if content.focusables.empty?
    end

    private def finish(answer : T?) : Nil
      group = parent
      return unless group

      group.remove(self)
      @on_close.call(answer)
    end
  end
end
