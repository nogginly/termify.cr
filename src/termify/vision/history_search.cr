require "./group"
require "./history"
require "./label"
require "./list"
require "./popup"
require "./text_field"

module Termify::Vision
  Theme.register("history-search", like: "popup")
  Theme.register("history-search-frame", like: "popup-frame")
  Theme.register("history-search-field", like: "text-field")
  Theme.register("history-search-list", like: "list")
  Theme.register("history-search-list-row", like: "list-row")
  Theme.register("history-search-list-scrollbar", like: "list-scrollbar")
  Theme.register("history-search-about", like: "label")

  # What a `TextInput` opens to search its `History`: a field, a list of the entries that
  # contain what is typed there, newest first, and the whole of the selected one beside it. It
  # is there as `TextInput#history_search`, to be adjusted:
  #
  # ```
  # prompt.history_search.list_percent = 30
  # ```
  #
  # Its looks are the theme's section `history-search`, for the background and the title, and
  # that with `-frame`, also for the line between the list and the entry, `-field`, `-list`,
  # `-list-row`, `-list-scrollbar`, and `-about` for the entry. Each starts from the section of
  # the component it is for, such as `text-field`.
  class HistorySearch < Group
    private TITLE = "Search: "

    # Rows of the list, and the columns it is worth opening for.
    private ROWS   = 5..8
    private NARROW = 40

    # How much of the width the list has, from 10 to 100. With 100 the entry is not shown
    # beside it.
    getter list_percent = 50

    getter? open = false

    @history : History? = nil
    @field = TextField.new
    @list : List(Int32)
    @on_take : Int32 ->

    # Calls the block with the number of the entry that is taken.
    protected def initialize(&@on_take : Int32 ->)
      @list = List(Int32).new([] of Int32) { |index| line_of(index) }
      @list.section = "history-search-list"
      @list.shows_focus = true
      @field.section = "history-search-field"
      @list.click_chooses = true
      @list.on_choose { take }
      @field.on_change { search }
      add(@field)
      add(@list)
    end

    def list_percent=(percent : Int32) : Int32
      @list_percent = percent.clamp(10, 100)
      layout
      percent
    end

    protected def open(@history : History) : Nil
      @open = true
      @field.text = ""
      search
    end

    protected def close : Nil
      @open = false
      @history = nil
    end

    # Its popup, over *row* of a view that is *width* columns wide. It keeps its size while the
    # user types, or the field would move when it opens upwards.
    protected def popup(row : Int32, width : Int32) : Popup
      rows = entries.size.clamp(ROWS)
      Popup.new(self, y: row, width: Math.max(width - 2, NARROW), height: rows + 1, section: "history-search") { close }
    end

    def layout : Nil
      rows = Math.max(bounds.height - 1, 0)
      @field.bounds = Rect.new(TITLE.size, 0, Math.max(bounds.width - TITLE.size, 0), 1)
      @list.bounds = Rect.new(0, 1, list_width, rows)
    end

    private def list_width : Int32
      bounds.width * list_percent // 100
    end

    def draw(painter : Painter) : Nil
      super
      painter.text(0, 0, TITLE)
      return if list_percent == 100

      line = list_width
      rows = @list.bounds.height
      draw_line(painter.within(Rect.new(line, 1, 1, rows)))
      draw_entry(painter.within(Rect.new(line + 2, 1, Math.max(bounds.width - line - 2, 1), rows)))
    end

    # In the look and with the border of the frame.
    private def draw_line(painter : Painter) : Nil
      vertical = painter.theme.border("history-search-frame").chars[1]
      painter.fill(style: painter.style("history-search-frame"), char: vertical)
    end

    private def draw_entry(painter : Painter) : Nil
      style = painter.style("history-search-about")
      rows = Wrap.rows(whole, painter.bounds.width).first(painter.bounds.height)
      rows.each_with_index { |line, row| painter.text(0, row, line, style) }
    end

    private def whole : String
      @list.selected.try { |index| entries[index]? } || "Nothing found"
    end

    # Select the next match, which is older.
    protected def older : Nil
      @list.handle(Key.new(Key::Name::Down))
    end

    # The arrows and Enter are for the list, and the rest for the field. What that leaves alone
    # goes on, such as Escape.
    def handle(event : Event) : Bool
      case event
      when Key
        return @field.handle(event) unless event.modifiers.none?
        case event.code
        when Key::Name::Up, Key::Name::Down, Key::Name::PageUp, Key::Name::PageDown then @list.handle(event)
        when Key::Name::Enter                                                       then take
        else                                                                             @field.handle(event)
        end
      when Paste then @field.handle(event)
      else            false
      end
    end

    private def take : Bool
      @list.selected.try { |index| @on_take.call(index) }
      true
    end

    private def search : Nil
      @list.items = @history.try(&.search(@field.text)) || [] of Int32
      @list.select_row(0)
    end

    private def entries : Array(String)
      @history.try(&.entries) || [] of String
    end

    # The first line of an entry that has what was searched for, or its first with anything on
    # it when that is spread over several.
    private def line_of(index : Int32) : String
      lines = entries[index].lines
      wanted = @field.text.downcase
      lines.find(&.downcase.includes?(wanted)).try(&.presence) || lines.find("", &.presence)
    end
  end
end
