module Termify::Vision
  # A grid of cells, `width` columns by `height` rows, stored row by row.
  #
  # `#put_glyph` is the only method that writes a cell, and it keeps one
  # invariant on every write: a `Cell::Occupancy::Lead` is always immediately
  # followed by its `Cell::Occupancy::Continuation`, and a Continuation never
  # appears anywhere else. Overwriting either half of a wide glyph blanks the
  # other half, so the terminal is never asked to draw half a glyph.
  #
  # `#present` sends the terminal only the cells that differ from the last frame
  # it sent. It keeps those in a second grid, `prev`, and compares every cell,
  # every frame: there is no damage tracking to forget.
  class Surface
    getter width : Int32
    getter height : Int32

    # Where the terminal's cursor goes at the end of the next frame, or nil to hide
    # it. Also hidden when that is outside the surface.
    property cursor : {Int32, Int32}? = nil

    # Where the last frame left the cursor.
    @prev_cursor : {Int32, Int32}? = nil

    def initialize(width : Int32, height : Int32)
      @width = Math.max(width, 0)
      @height = Math.max(height, 0)
      @cells = Slice(Cell).new(@width * @height, Cell.blank)
      @prev = Slice(Cell).new(@width * @height, Cell.blank)
      @spans = [] of Span
      @full_repaint = true
    end

    # The whole surface, at the origin.
    def bounds : Rect
      Rect.new(0, 0, width, height)
    end

    # The cell at column *x*, row *y*. Raises `IndexError` outside the surface.
    def [](x : Int32, y : Int32) : Cell
      raise IndexError.new("(#{x}, #{y}) is outside a #{width}x#{height} surface") unless bounds.contains?(x, y)
      @cells[index(x, y)]
    end

    # Change the size. Every cell becomes blank, and the next frame is full.
    def resize(width : Int32, height : Int32) : Nil
      @width = Math.max(width, 0)
      @height = Math.max(height, 0)
      @cells = Slice(Cell).new(@width * @height, Cell.blank)
      @prev = Slice(Cell).new(@width * @height, Cell.blank)
      full_repaint!
    end

    # Make the next `#present` send every cell, because what the terminal shows
    # can no longer be trusted to match the last frame: after a resize, a
    # resume, or a return from another screen. A new surface starts this way.
    def full_repaint! : Nil
      @full_repaint = true
    end

    # Send *backend* every cell that differs from the last frame, as spans of
    # adjacent cells, in one frame, which leaves the cursor at `cursor`. Returns
    # false, having written nothing at all, when no cell differs and the cursor is
    # where it was.
    def present(backend : Backend) : Bool
      collect_spans
      place = cursor.try { |x, y| {x, y} if bounds.contains?(x, y) }
      return false if @spans.empty? && place == @prev_cursor

      backend.begin_frame
      draw_spans(backend)
      place ? backend.show_cursor(*place) : backend.hide_cursor
      backend.end_frame
      @prev.copy_from(@cells)
      @prev_cursor = place
      @full_repaint = false
      true
    end

    # The cursor is hidden while it draws, or it would be seen darting about on a
    # terminal without synchronized output.
    private def draw_spans(backend : Backend) : Nil
      return if @spans.empty?

      backend.hide_cursor
      @spans.each { |span| backend.draw(self, span) }
    end

    # Write *glyph* in *style* at column *x*, row *y*, within *clip*.
    #
    # - Outside *clip* or the surface: nothing is written.
    # - A glyph of width 2 with only one half inside *clip* and the surface: a
    #   blank is written where that half would be.
    # - A control character or a glyph of width 0: nothing is written. Text
    #   from `Glyph.each` never contains either.
    #
    # Any wide glyph this write cuts in half is blanked, even where that half
    # lies outside *clip*: the invariant outranks the clip.
    def put_glyph(x : Int32, y : Int32, glyph : Glyph, style : Style = Style::DEFAULT, clip : Rect = bounds) : Nil
      area = clip.intersect(bounds)
      return unless paintable?(glyph)

      if glyph.width == 2
        put_wide(x, y, glyph, style, area)
      elsif area.contains?(x, y)
        write(x, y, Cell.new(glyph, style, Cell::Occupancy::Narrow))
      end
    end

    # One line per row. A wide glyph is written once, for its Lead, so every
    # line occupies exactly `width` columns on a terminal. Styles are not shown.
    def to_s(io : IO) : Nil
      height.times do |row|
        io << '\n' unless row.zero?
        width.times do |column|
          cell = @cells[index(column, row)]
          io << cell.glyph.char unless cell.continuation?
        end
      end
    end

    # Fill `@spans` with the runs of changed cells. An unchanged cell always
    # ends the open run. A run that would start on a Continuation starts at its
    # Lead instead, so the glyph is written whole.
    private def collect_spans : Nil
      @spans.clear
      height.times do |row|
        start = nil
        width.times do |column|
          if changed?(column, row)
            start ||= @cells[index(column, row)].continuation? ? column - 1 : column
          elsif open = start
            @spans << Span.new(open, row, column - open)
            start = nil
          end
        end
        start.try { |open| @spans << Span.new(open, row, width - open) }
      end
    end

    private def changed?(x : Int32, y : Int32) : Bool
      @full_repaint || @cells[index(x, y)] != @prev[index(x, y)]
    end

    private def put_wide(x : Int32, y : Int32, glyph : Glyph, style : Style, area : Rect) : Nil
      left = area.contains?(x, y)
      right = area.contains?(x + 1, y)
      if left && right
        write(x, y, Cell.new(glyph, style, Cell::Occupancy::Lead))
        write(x + 1, y, Cell.continuation(style))
      elsif left
        write(x, y, Cell.blank(style))
      elsif right
        write(x + 1, y, Cell.blank(style))
      end
    end

    private def paintable?(glyph : Glyph) : Bool
      !Glyph.control?(glyph.char) && !glyph.width.zero?
    end

    # Store *cell* at (x, y), first blanking the other half of any wide glyph
    # that the cell currently there belongs to.
    private def write(x : Int32, y : Int32, cell : Cell) : Nil
      current = @cells[index(x, y)]
      blank_at(x - 1, y) if current.continuation?
      blank_at(x + 1, y) if current.lead?
      @cells[index(x, y)] = cell
    end

    # Replace the cell at (x, y) with a blank in its own style.
    private def blank_at(x : Int32, y : Int32) : Nil
      return unless bounds.contains?(x, y)
      @cells[index(x, y)] = Cell.blank(@cells[index(x, y)].style)
    end

    private def index(x : Int32, y : Int32) : Int32
      y * width + x
    end
  end
end
