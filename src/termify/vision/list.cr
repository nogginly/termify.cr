require "./view"

module Termify::Vision
  Theme.register("list")
  Theme.register("list-row", selected: Look.new(bold: true), focused: Look.new(reverse: true))
  Theme.register("list-scrollbar", symbols: Scrollbar::SYMBOLS)

  # Rows to pick one from, scrolling when there are more than fit. It holds objects of
  # any type, and the block given to `new` says what to show for each. Without a block
  # that is their `to_s`.
  #
  # ```
  # files = Termify::Vision::List(Path).new(paths) { |path| path.basename }
  # files.on_select { |path| preview.show(path) }
  # files.on_choose { |path| open(path) }
  # ```
  #
  # One row is always selected, unless the list is empty. The arrows, Page Up, Page Down,
  # Home and End move the selection, and so does a click, or a drag. The wheel scrolls
  # and leaves it alone. Enter chooses the selected row; a click does so
  # only with `click_chooses`.
  #
  # Its looks are the theme's sections `list`, for the background and the rows that are
  # not selected, `list-row` with the states `selected` and `focused`, both for the
  # selected row only, and `list-scrollbar`. See `#section`.
  class List(T) < View
    # Rows that one step of the wheel scrolls by.
    private WHEEL = 3

    getter items : Array(T)

    # Which row is selected, or nil when there are none.
    getter selected_index : Int32?

    # Whether a click also chooses the row it selects, as Enter does. For a list that goes away
    # once something is chosen, such as one in a `Popup`.
    property? click_chooses = false

    # Whether the selected row looks as if the list had the focus. For a list that is given its
    # keys by a view that has it, such as a field that searches.
    property? shows_focus = false

    # The section of the theme for its background. The other two have this with `-row` and
    # `-scrollbar` after it.
    property section = "list"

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

    # The selected row, unless the wheel has taken it out of sight.
    def focus_row : Int32?
      row = (@selected_index || 0) - @scroll
      row if 0 <= row < bounds.height
    end

    def layout : Nil
      scroll_to_selected
    end

    def draw(painter : Painter) : Nil
      painter = painter.on(section)
      width = scrolls? ? bounds.width - 1 : bounds.width
      Math.min(items.size - @scroll, bounds.height).times do |row|
        draw_row(painter.within(Rect.new(0, row, width, 1)), @scroll + row)
      end
      return unless scrolls?

      bar = painter.within(Rect.new(width, 0, 1, bounds.height))
      Scrollbar.draw(bar, @scroll, items.size, "#{section}-scrollbar", painter.style("#{section}-scrollbar"))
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
      style = painter.style("#{section}-row", selected: chosen, focused: chosen && (focused? || shows_focus?))
      painter.fill(style: style)
      painter.text(0, 0, @label.call(items[index]), style)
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
      when .release? then release(event)
      when .scroll?  then scroll(event.button)
      else                false
      end
    end

    private def release(event : Mouse) : Bool
      return false unless event.button.left?

      on_a_row = event.x.in?(0...bounds.width) && event.y.in?(0...Math.min(bounds.height, items.size - @scroll))
      choose if click_chooses? && on_a_row
      true
    end

    # Leaves the wheel alone at either end, for a view that scrolls around this one.
    private def scroll(button : Mouse::Button) : Bool
      step = case button
             when .wheel_up?   then -WHEEL
             when .wheel_down? then WHEEL
             else                   return false
             end
      before = @scroll
      @scroll = (@scroll + step).clamp(0, last_scroll)
      before != @scroll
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
