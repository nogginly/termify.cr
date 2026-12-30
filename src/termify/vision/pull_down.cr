require "./pressable"

module Termify::Vision
  Theme.register("pull-down", symbols: {mark: "▾"}, focused: Look.new(reverse: true), open: Look.new)

  # One row that shows a choice, and opens a list to pick another. Like `List`, it holds
  # objects of any type, and the block says what to show for each.
  #
  # ```
  # size = Termify::Vision::PullDown(Size).new(sizes) { |size| size.name }
  # size.on_change { |size| cart.size = size }
  # ```
  #
  # Closed, it opens with a click, the space bar, or an arrow up or down. Enter is left to the
  # views around it, such as a dialog with a default button. Open, the arrows move through the
  # list, and Enter, the space bar or a click picks a row and closes it. Escape closes it and
  # keeps the choice as it was, and so does going elsewhere.
  #
  # Its looks are the theme's section `pull-down`, with the states `focused` and `open`, and
  # those of `Popup` and `List`.
  class PullDown(T) < Pressable
    # Shown after the choice, with a space before it.

    # The most rows of the list to show at once.
    property rows = 8

    getter? open = false

    @label : Proc(T, String)
    @list : List(T)
    @chosen : Int32?
    @on_change : Proc(T, Nil)? = nil

    def initialize(items : Array(T), &label : T -> String)
      @label = label
      @list = List(T).new(items, &label)
      @chosen = @list.selected_index
      @list.click_chooses = true
      @list.on_choose { pick }
    end

    def self.new(items : Array(T))
      new(items, &.to_s)
    end

    def items : Array(T)
      @list.items
    end

    # Which row is chosen, or nil when there are none.
    def selected_index : Int32?
      @chosen
    end

    # The object chosen, or nil when there are none.
    def selected : T?
      @chosen.try { |index| items[index]? }
    end

    # Choose the row *index*, or the nearest there is. Does not call `#on_change`.
    def select_row(index : Int32) : Nil
      @list.select_row(index)
      @chosen = @list.selected_index
    end

    # Call the block with the object each time the user chooses another.
    def on_change(&block : T ->) : Nil
      @on_change = block
    end

    # The columns it needs to show any of its choices.
    def width : Int32
      longest + 2
    end

    def height_for(width : Int32) : Int32?
      1
    end

    def popup : Popup?
      return unless open?

      # One more than the longest, for the bar of a list that scrolls.
      Popup.new(@list, width: Math.max(longest + 1, bounds.width), height: Math.min(items.size, rows)) { close }
    end

    # Open the list, or close it and keep the choice as it was.
    def press : Nil
      return close if open? || items.empty?

      @chosen.try { |index| @list.select_row(index) }
      @open = true
    end

    def handle(event : Event) : Bool
      return super unless event.is_a?(Key)

      if open?
        return false unless pressed_by?(event)
        pick
      else
        return false unless pressed_by?(event) || event.name?(:down) || event.name?(:up)
        press
      end
      true
    end

    def draw(painter : Painter) : Nil
      style = painter.style("pull-down", focused: focused?, open: open?)
      painter.fill(Rect.new(0, 0, bounds.width, 1), style)
      room = Rect.new(0, 0, bounds.width - 2, 1)
      selected.try { |item| painter.within(room).text(0, 0, @label.call(item), style) }
      painter.text(bounds.width - 1, 0, painter.theme.symbol("pull-down", "mark"), style)
    end

    private def pick : Nil
      close
      before = @chosen
      @chosen = @list.selected_index
      return if @chosen == before

      selected.try { |item| @on_change.try(&.call(item)) }
    end

    private def close : Nil
      @open = false
    end

    private def longest : Int32
      items.max_of? { |item| Glyph.width_of(@label.call(item)) } || 0
    end
  end
end
