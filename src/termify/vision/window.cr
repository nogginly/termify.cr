require "./group"

module Termify::Vision
  Theme.register("window")
  Theme.register("window-frame", active: Look.new(border: Painter::Border::Double),
    arranging: Look.new(border: Painter::Border::Heavy))
  Theme.register("window-title", active: Look.new)

  # A framed, titled view on a `Desktop`, holding one view as its content. Use a
  # `Group` as the content to show several.
  #
  # By default the frame is double when the window is in focus, and single
  # otherwise. A window can always have the focus, even when nothing in it can. Tab
  # stays among the views inside it, and no mouse action passes through it.
  #
  # Dragging the title moves it, and dragging the bottom right corner resizes it.
  # The keyboard does both once `#start_arranging` is called, with a heavy frame
  # for as long as that lasts.
  #
  # Its looks are the theme's sections `window`, for its background and what is
  # drawn on that, `window-frame` with the states `active` and `arranging`, and
  # `window-title` with `active`.
  class Window < Group
    # What a drag of the mouse has hold of.
    private enum Grip
      None
      Title
      Corner
    end

    # Columns and rows that each arrow key stands for.
    private STEPS = {
      Key::Name::Up    => {0, -1},
      Key::Name::Down  => {0, 1},
      Key::Name::Left  => {-1, 0},
      Key::Name::Right => {1, 0},
    }

    property title : String

    # The view inside the frame.
    getter content : View

    # The position and size this window was given, or last dragged to. `bounds` is
    # where it shows, which differs while the desktop is too small for that.
    getter placement : Rect = Rect.new(0, 0, 0, 0)

    # The least size it can be given by the mouse or the arrow keys.
    property minimum_width = 8
    property minimum_height = 3

    @grip = Grip::None

    # Column of the title that the mouse has hold of.
    @grip_column = 0

    # The placement to return to if arranging is cancelled; nil when not
    # arranging.
    @before : Rect? = nil

    def initialize(@title : String, bounds : Rect, @content : View)
      add(content)
      self.bounds = bounds
    end

    # Move or resize. On a desktop, `bounds` is then the nearest position that
    # keeps the title within reach.
    def bounds=(bounds : Rect) : Rect
      @placement = bounds
      settle
      bounds
    end

    # Work out from `placement` where to show. The desktop calls this when its
    # own size changes.
    def settle : Nil
      occupy(within_reach(placement))
    end

    # Move by this many columns and rows, as far as the title stays within reach.
    def move(columns : Int32, rows : Int32) : Nil
      return if columns.zero? && rows.zero?
      self.bounds = within_reach(Rect.new(bounds.x + columns, bounds.y + rows, bounds.width, bounds.height))
    end

    # Resize by this many columns and rows, keeping the top left corner, down to
    # `minimum_width` and `minimum_height`.
    def resize(columns : Int32, rows : Int32) : Nil
      return if columns.zero? && rows.zero?

      width = Math.max(bounds.width + columns, minimum_width)
      height = Math.max(bounds.height + rows, minimum_height)
      self.bounds = within_reach(Rect.new(bounds.x, bounds.y, width, height))
    end

    # Bring this window into focus and let the arrow keys move it, or with Shift
    # resize it, until Enter accepts or Escape puts it back. Every other key is
    # ignored meanwhile. Losing the focus accepts. Does nothing behind a modal view.
    def start_arranging : Nil
      focus
      @before ||= placement if active?
    end

    def arranging? : Bool
      !@before.nil?
    end

    # Stop arranging, and keep the position and size reached.
    def finish_arranging : Nil
      @before = nil
    end

    # Stop arranging, and return to the position and size before it.
    def cancel_arranging : Nil
      before = @before
      return unless before
      @before = nil
      self.bounds = before
    end

    def layout : Nil
      content.bounds = Rect.new(1, 1, bounds.width - 2, bounds.height - 2)
    end

    # The theme section for the background. The frame and the title use the same
    # name followed by `-frame` and `-title`. Override it, and register all three,
    # for a kind of window with looks of its own.
    def section : String
      "window"
    end

    def draw(painter : Painter) : Nil
      painter = painter.on(section)
      painter.frame("#{section}-frame", active: active?, arranging: arranging?)
      title_row = painter.within(Rect.new(1, 0, bounds.width - 2, 1))
      title_row.text(1, 0, " #{title} ", painter.style("#{section}-title", active: active?))
      super(painter)
    end

    def focusable? : Bool
      true
    end

    def tab_scope? : Bool
      true
    end

    # While arranging, the keyboard belongs to the window and not to what it holds.
    def focus_end : View
      return self if arranging?
      super
    end

    def focus_changed(focused : Bool) : Nil
      finish_arranging unless focused
    end

    # Take every mouse action that nothing inside wanted, so that none reaches
    # what is behind, and while arranging every key and paste.
    def handle(event : Event) : Bool
      case event
      when Mouse
        drag(event) if event.button.left?
        true
      when Key
        return false unless arranging?
        arrange(event)
        true
      else
        arranging?
      end
    end

    # Whether a press at (*x*, *y*) that brings this window into focus goes on
    # to do what it would have done had the window been in focus already. One on
    # the frame always does.
    def passes_click?(x : Int32, y : Int32) : Bool
      return true unless content.bounds.contains?(x, y)
      desktop = parent
      desktop.is_a?(Desktop) ? desktop.click_through? : true
    end

    private def arrange(key : Key) : Nil
      case key.code
      when Key::Name::Enter  then finish_arranging
      when Key::Name::Escape then cancel_arranging
      else
        step = STEPS[key.code]?
        return unless step
        key.modifiers.shift? ? resize(*step) : move(*step)
      end
    end

    private def drag(event : Mouse) : Nil
      case event.action
      when .press?   then grab(event.x, event.y)
      when .drag?    then pull(event.x, event.y)
      when .release? then @grip = Grip::None
      end
    end

    private def grab(x : Int32, y : Int32) : Nil
      @grip_column = x
      @grip = if y.zero?
                Grip::Title
              elsif x == bounds.width - 1 && y == bounds.height - 1
                Grip::Corner
              else
                Grip::None
              end
    end

    # Bring what was grabbed to (*x*, *y*). That is counted from this window as it
    # is now, moved or resized since the press, so the difference is how far there
    # is left to go.
    private def pull(x : Int32, y : Int32) : Nil
      case @grip
      when .title?  then move(x - @grip_column, y)
      when .corner? then resize(x - (bounds.width - 1), y - (bounds.height - 1))
      end
    end

    private def within_reach(rect : Rect) : Rect
      desktop = parent
      desktop.is_a?(Desktop) ? desktop.within_reach(rect) : rect
    end
  end
end
