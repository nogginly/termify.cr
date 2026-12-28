module Termify::Vision
  Theme.register("popup")
  Theme.register("popup-frame")

  # Something shown over everything else, that hangs from a view. A view that has one open
  # returns it from `View#popup`, and it shows for as long as that view, or one in it, has the
  # focus.
  #
  # It has a cell to hang from, in the coordinates of that view. It opens beneath the cell, or
  # above when there is more room there, and is always wholly on the screen.
  #
  # The focus stays where it is. Keys go to the popup's content first, and what that leaves
  # alone goes on to the focused view. So a list in a popup takes the arrows, and letters are
  # still typed into a field. The cursor is in the content, if that has one for it.
  #
  # Its looks are the theme's sections `popup`, for its background, and `popup-frame`, or two
  # others that are named the same way.
  class Popup
    getter content : View

    # The view it hangs from. Nil until it is in use.
    getter owner : View? = nil

    # Where it is on the screen, with its frame.
    getter bounds = Rect.new(0, 0, 0, 0)

    # *width* and *height* are what the content would like. It gets less when the screen has no
    # room. The block is called when the user closes it, or the focus has gone elsewhere, and
    # `View#popup` should then return nil. *section* is the one for its background, and the frame
    # has that with `-frame` after it.
    def initialize(@content : View, *, @x : Int32 = 0, @y : Int32 = 0, @width : Int32, @height : Int32,
                   @frame : Bool = true, @section : String = "popup", &@on_dismiss : ->)
    end

    # The popup that is showing over *root*, put in its place, or nil. It is the first one that
    # the focused view, or a view around it, returns. One that hangs from a cell out of sight
    # does not show.
    def self.open_in(root : View) : Popup?
      view : View? = root.focus_end
      while view
        popup = view.popup
        return (popup if popup.place(view, root)) if popup
        view = view.parent
      end
    end

    def dismiss : Nil
      @on_dismiss.call
    end

    # Draw it, with a painter for the whole screen.
    def draw(painter : Painter) : Nil
      inside = painter.within(bounds).on(@section)
      inside.frame("#{@section}-frame") if @frame
      content.draw(inside.within(Rect.new(edge, edge, content.bounds.width, content.bounds.height)))
    end

    # Put it beside its cell in *view*. Returns false when that cannot be seen.
    protected def place(view : View, root : View) : Bool
      @owner = view
      cell = view.seen_from_outside(root, @x, @y)
      return false unless cell

      screen = root.bounds
      below = screen.bottom - cell.last - 1
      above = cell.last - screen.y
      wanted = @height + 2 * edge
      upwards = below < wanted && above > below
      height = Math.min(wanted, upwards ? above : below)
      width = Math.min(@width + 2 * edge, screen.width)
      column = Math.max(Math.min(cell.first - edge, screen.right - width), screen.x)
      occupy(Rect.new(column, upwards ? cell.last - height : cell.last + 1, width, height))
      true
    end

    private def occupy(@bounds : Rect) : Nil
      content.bounds = Rect.new(bounds.x + edge, bounds.y + edge, bounds.width - 2 * edge, bounds.height - 2 * edge)
      content.update_layout
    end

    # The columns, and rows, that the frame takes on each side.
    private def edge : Int32
      @frame ? 1 : 0
    end
  end
end
