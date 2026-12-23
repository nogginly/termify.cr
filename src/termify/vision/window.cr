require "./group"

module Termify::Vision
  # A framed, titled view on a `Desktop`, holding one view as its content. Use a
  # `Group` as the content to show several.
  #
  # The frame is double when the window is in focus, and single otherwise. A
  # window can always have the focus, even when nothing in it can. Tab stays
  # among the views inside it, and no mouse action passes through it.
  class Window < Group
    property title : String

    # The view inside the frame.
    getter content : View

    def initialize(@title : String, bounds : Rect, @content : View)
      add(content)
      self.bounds = bounds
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
    # what is behind.
    def handle(event : Event) : Bool
      event.is_a?(Mouse)
    end

    # Whether a press at (*x*, *y*) that brings this window into focus goes on
    # to do what it would have done had the window been in focus already. One on
    # the frame always does.
    def passes_click?(x : Int32, y : Int32) : Bool
      return true unless content.bounds.contains?(x, y)
      desktop = parent
      desktop.is_a?(Desktop) ? desktop.click_through? : true
    end
  end
end
