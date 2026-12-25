require "./view"

module Termify::Vision
  Theme.register("list")
  Theme.register("list-row", selected: Look.new(bold: true), focused: Look.new(reverse: true))
  Theme.register("list-scrollbar")

  # Rows to pick one from, scrolling when there are more than fit. It holds objects of
  # any type, and the block given to `new` says what to show for each. Without a block
  # that is their `to_s`.
  #
  # ```
  # files = Termify::Vision::List.new(paths) { |path| path.basename }
  # files.on_select { |path| preview.show(path) }
  # files.on_choose { |path| open(path) }
  # ```
  #
  # One row is always selected, unless the list is empty. The arrows, Page Up, Page Down,
  # Home and End move the selection, and so does a click, or a drag. The wheel scrolls
  # and leaves it alone. Enter chooses the selected row; a click never does.
  #
  # Its looks are the theme's sections `list`, for the background and the rows that are
  # not selected, `list-row` with the states `selected` and `focused`, both for the
  # selected row only, and `list-scrollbar`.
  class List(T) < View
    # Rows that one step of the wheel scrolls by.
    private WHEEL = 3

    getter items : Array(T)

    # Which row is selected, or nil when there are none.
    getter selected_index : Int32?

    # The first row that shows.
    @scroll = 0

    @label : Proc(T, String)
    @on_select : Proc(T, Nil)? = nil
    @on_choose : Proc(T, Nil)? = nil

    def initialize(@items : Array(T), &label : T -> String)
      @label = label
      @selected_index = items.empty? ? nil : 0
    end

    def self.new(items : Array(T))
      new(items, &.to_s)
    end

    # The object on the selected row, or nil when there are none.
    def selected : T?
      @selected_index.try { |index| items[index]? }
    end

    # Show *items* instead. What was selected stays so if it is among them, wherever
    # it is now. Otherwise the same row is, or the last. Does not call `#on_select`.
    #
    # Assign the array again after changing it, or the selection may be out of date.
    def items=(items : Array(T)) : Array(T)
      index = @selected_index
      last = selected
      @items = items
      moved = items.index(last) if index && items[index]? != last
      select_row(moved || index || 0)
      items
    end

    # Select the row *index*, or the nearest there is, and bring it into view. Does not
    # call `#on_select`.
    def select_row(index : Int32) : Nil
      @selected_index = items.empty? ? nil : index.clamp(0, items.size - 1)
      scroll_to_selected
    end

    # Call the block with the object each time the user selects another row.
    def on_select(&block : T ->) : Nil
      @on_select = block
    end

    # Call the block with the selected object when Enter is pressed. Without a block,
    # Enter is left to the views around this one, such as a dialog with a default button.
    def on_choose(&block : T ->) : Nil
      @on_choose = block
    end

    def focusable? : Bool
      true
    end

    def layout : Nil
      scroll_to_selected
    end

    def draw(painter : Painter) : Nil
      painter = painter.on("list")
      width = scrolls? ? bounds.width - 1 : bounds.width
      Math.min(items.size - @scroll, bounds.height).times do |row|
        draw_row(painter.within(Rect.new(0, row, width, 1)), @scroll + row)
      end
      draw_scrollbar(painter.within(Rect.new(width, 0, 1, bounds.height))) if scrolls?
    end

    def handle(event : Event) : Bool
      case event
      when Key   then key(event)
      when Mouse then mouse(event)
      else            false
      end
    end

    private def draw_row(painter : Painter, index : Int32) : Nil
      chosen = index == @selected_index
      style = chosen ? painter.style("list-row", selected: true, focused: focused?) : painter.style("list-row")
      painter.fill(style: style)
      painter.text(0, 0, @label.call(items[index]), style)
    end

    # A track with a thumb on it, which shows which part of the list is in view. The thumb
    # is at an end only when the list is, if it has anywhere else to go.
    private def draw_scrollbar(painter : Painter) : Nil
      height = bounds.height
      thumb = Math.max(height * height // items.size, 1)
      room = height - thumb
      top = @scroll * room // last_scroll
      top = top.clamp(1, room - 1) if room > 1 && @scroll.in?(1...last_scroll)
      style = painter.style("list-scrollbar")
      painter.fill(style: style, char: '│')
      painter.fill(Rect.new(0, top, 1, thumb), style, '█')
    end

    private def scrolls? : Bool
      items.size > bounds.height
    end

    # The most that can be scrolled, with the last item on the last row.
    private def last_scroll : Int32
      Math.max(items.size - bounds.height, 0)
    end

    private def key(key : Key) : Bool
      return false unless key.modifiers.none?
      return choose if key.name?(:enter)

      row = destination(key)
      return false unless row
      move_to(row)
      true
    end

    # The row that *key* goes to, which may be beyond either end, or nil when it does
    # not move the selection.
    private def destination(key : Key) : Int32?
      row = @selected_index || 0
      page = Math.max(bounds.height - 1, 1)
      case key.code
      when Key::Name::Up       then row - 1
      when Key::Name::Down     then row + 1
      when Key::Name::PageUp   then row - page
      when Key::Name::PageDown then row + page
      when Key::Name::Home     then 0
      when Key::Name::End      then items.size - 1
      end
    end

    private def choose : Bool
      block = @on_choose
      return false unless block
      selected.try { |item| block.call(item) }
      true
    end

    # Dragging beyond the top or bottom scrolls, as the selection must stay in view.
    private def mouse(event : Mouse) : Bool
      row = @scroll + event.y.clamp(-1, bounds.height)
      case event.action
      when .press?   then event.button.left? && row < items.size && move_to(row)
      when .drag?    then event.button.left? && move_to(row)
      when .release? then event.button.left?
      when .scroll?  then scroll(event.button)
      else                false
      end
    end

    private def scroll(button : Mouse::Button) : Bool
      step = case button
             when .wheel_up?   then -WHEEL
             when .wheel_down? then WHEEL
             else                   return false
             end
      @scroll = (@scroll + step).clamp(0, last_scroll)
      true
    end

    private def move_to(index : Int32) : Bool
      before = @selected_index
      select_row(index)
      return true if before == @selected_index

      selected.try { |item| @on_select.try(&.call(item)) }
      true
    end

    private def scroll_to_selected : Nil
      return if bounds.height.zero?

      row = @selected_index || 0
      @scroll = @scroll.clamp(row + 1 - bounds.height, row).clamp(0, last_scroll)
    end
  end
end
