require "./division"
require "./group"
require "./stack"

module Termify::Vision
  # Places its children in rows whose columns line up, as in a form.
  #
  # ```
  # form = Termify::Vision::Grid.new(:fit, :fill, gap: 1)
  # form.add_row(Label.new("Name"), name)
  # form.add_row(Label.new("Notes"), notes, size: 4)
  # form.add_row(nil, subscribed)
  # ```
  #
  # The widths of the columns are given to `new`, and are sizes as for a `Row`: see `Stack`. A
  # column that is `:fit` is as wide as the widest view in it.
  #
  # Hide a view, and its place stays empty. Hide every view in a row, and the row takes no room.
  # A view added by `#add`, such as a dialog, is in no row and keeps its own bounds.
  class Grid < Group
    private record Line, cells : Array(View?), slot : Division::Slot do
      # The views that show, each with the index of its column.
      def each(& : View, Int32 ->) : Nil
        cells.each_with_index { |view, column| yield view, column if view && view.visible? }
      end
    end

    # Free columns between one column and the next.
    getter gap : Int32

    # Empty rows between one row and the next.
    getter row_gap : Int32

    @columns : Array(Division::Slot)
    @lines = [] of Line

    def initialize(*columns : Stack::Size, @gap : Int32 = 0, @row_gap : Int32 = 0)
      @columns = columns.map { |size| Division::Slot.new(size) }.to_a
    end

    # Add a row of *views*, from the first column on. Nil leaves a place empty, and so does
    # giving fewer views than there are columns.
    #
    # The row is as high as the highest of them, or as *size* and *min* say, as for a `Column`.
    # A row whose views have no wish, such as one with only a `List`, gets what is left.
    #
    # Raises `ArgumentError`, having added none, if there are more views than columns or one is
    # already in a group.
    def add_row(*views : View?, size : Stack::Size = Stack::Flex::Fit, min : Int32 = 0) : Nil
      cells = [] of View?
      views.each { |view| cells << view }
      raise ArgumentError.new("#{cells.size} views for #{@columns.size} columns") if cells.size > @columns.size
      raise ArgumentError.new("A view is already in a group") if cells.any?(&.try(&.parent))

      cells.each { |view| add(view) if view }
      @lines << Line.new(cells, Division::Slot.new(size, min))
    end

    # Take *view* out. Its place stays empty, and its row goes with the last view in it.
    def remove(view : View) : Nil
      super
      return if view.parent

      @lines.each { |line| line.cells.map! { |cell| cell unless cell.try(&.same?(view)) } }
      @lines.reject!(&.cells.none?)
    end

    def layout : Nil
      lines = shown_lines
      widths = widths(lines, bounds.width)
      heights = rows(lines).lengths(bounds.height) { |index| height(lines[index], widths) }
      y = 0
      lines.zip(heights) do |line, height|
        place(line, widths, y, height)
        y += height + row_gap
      end
    end

    # The columns it needs to show all of its children, or nil if one column has no wish.
    def width : Int32?
      lines = shown_lines
      Division.new(@columns, gap).total { |column| wanted(lines, column) }
    end

    # The rows it needs to show all of its children, or nil if one row has no wish.
    def height_for(width : Int32) : Int32?
      lines = shown_lines
      widths = widths(lines, width)
      rows(lines).total { |index| height(lines[index], widths) }
    end

    private def place(line : Line, widths : Array(Int32), y : Int32, height : Int32) : Nil
      line.each do |view, column|
        x = widths.first(column).sum + column * gap
        view.bounds = Rect.new(x, y, widths[column], height)
      end
    end

    private def shown_lines : Array(Line)
      @lines.select(&.cells.any? { |view| view && view.visible? })
    end

    private def rows(lines : Array(Line)) : Division
      Division.new(lines.map(&.slot), row_gap)
    end

    private def widths(lines : Array(Line), total : Int32) : Array(Int32)
      Division.new(@columns, gap).lengths(total) { |column| wanted(lines, column) }
    end

    # The widest wish in *column*. One with nothing in it needs no room.
    private def wanted(lines : Array(Line), column : Int32) : Int32?
      views = lines.compact_map(&.cells[column]?).select(&.visible?)
      views.empty? ? 0 : views.compact_map(&.width).max?
    end

    private def height(line : Line, widths : Array(Int32)) : Int32?
      highest = nil
      line.each do |view, column|
        next unless height = view.height_for(widths[column])
        highest = Math.max(highest || 0, height)
      end
      highest
    end

    # As in a `Row`, a width is measured only where it decides something.
    private def wish(child : View) : Wish
      Wish.new(child, fit?(child) ? child.width : nil, child.height_for(child.bounds.width))
    end

    private def fit?(child : View) : Bool
      @lines.any? do |line|
        column = line.cells.index(&.try(&.same?(child)))
        column ? @columns[column].size == Stack::Flex::Fit : false
      end
    end
  end
end
