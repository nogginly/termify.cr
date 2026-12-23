require "./group"

module Termify::Vision
  # A framed, titled view on a `Desktop`, holding one view as its content. Use a
  # `Group` as the content to show several.
  #
  # The frame is double when the window is in focus, and single otherwise. A
  # window can always have the focus, even when nothing in it can. Tab stays
  # among the views inside it, and no mouse action passes through it. Dragging the
  # title moves it.
  class Window < Group
    property title : String

    # The view inside the frame.
    getter content : View

    # The position and size this window was given, or last dragged to. `bounds` is
    # where it shows, which differs while the desktop is too small for that.
    getter placement : Rect = Rect.new(0, 0, 0, 0)

    # Column of the title being dragged.
    @grabbed : Int32? = nil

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

    def layout : Nil
      content.bounds = Rect.new(1, 1, bounds.width - 2, bounds.height - 2)
    end

    def draw(painter : Painter) : Nil
      painter.fill
      painter.border(kind: active? ? Painter::Border::Double : Painter::Border::Single)
      painter.within(Rect.new(1, 0, bounds.width - 2, 1)).text(1, 0, " #{title} ")
      super
    end

    def focusable? : Bool
      true
    end

    def tab_scope? : Bool
      true
    end

    # Take every mouse action that nothing inside wanted, so that none reaches
    # what is behind. Those of the left button on the title move the window.
    def handle(event : Event) : Bool
      return false unless event.is_a?(Mouse)
      drag(event) if event.button.left?
      true
    end

    # Whether a press at (*x*, *y*) that brings this window into focus goes on
    # to do what it would have done had the window been in focus already. One on
    # the frame always does.
    def passes_click?(x : Int32, y : Int32) : Bool
      return true unless content.bounds.contains?(x, y)
      desktop = parent
      desktop.is_a?(Desktop) ? desktop.click_through? : true
    end

    # Positions are counted from this window, which has moved since the last
    # event, so what they differ by from the press is how far there is to go.
    private def drag(event : Mouse) : Nil
      case event.action
      when .press?   then @grabbed = event.y.zero? ? event.x : nil
      when .drag?    then @grabbed.try { |column| move(event.x - column, event.y) }
      when .release? then @grabbed = nil
      end
    end

    private def within_reach(rect : Rect) : Rect
      desktop = parent
      desktop.is_a?(Desktop) ? desktop.within_reach(rect) : rect
    end
  end
end
