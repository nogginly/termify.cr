require "./group"
require "./history"
require "./label"
require "./list"
require "./text_input"

module Termify::Vision
  # :nodoc:
  # What a `TextInput` opens to search its `History`: a field, a list of the entries that
  # contain what is typed there, newest first, and the whole of the selected one beside it. It
  # calls the block with the number of the entry that is taken.
  class HistorySearch < Group
    private TITLE = "Search: "

    # Rows of the list, and the columns it is worth opening for.
    private ROWS   = 5..8
    private NARROW = 40

    getter? open = false

    @history : History? = nil
    @field = TextField.new
    @list : List(Int32)
    @on_take : Int32 ->

    def initialize(&@on_take : Int32 ->)
      @list = List(Int32).new([] of Int32) { |index| line_of(index) }
      @list.shows_focus = true
      @list.click_chooses = true
      @list.on_choose { take }
      @field.on_change { search }
      add(@field)
      add(Label.new(TITLE), Rect.new(0, 0, TITLE.size, 1))
      add(@list)
    end

    def open(@history : History) : Nil
      @open = true
      @field.text = ""
      search
    end

    def close : Nil
      @open = false
      @history = nil
    end

    # Its popup, over *row* of a view that is *width* columns wide. It keeps its size while the
    # user types, or the field would move when it opens upwards.
    def popup(row : Int32, width : Int32) : Popup
      rows = entries.size.clamp(ROWS)
      Popup.new(self, y: row, width: Math.max(width - 2, NARROW), height: rows + 1) { close }
    end

    def layout : Nil
      rows = Math.max(bounds.height - 1, 0)
      @field.bounds = Rect.new(TITLE.size, 0, Math.max(bounds.width - TITLE.size, 0), 1)
      @list.bounds = Rect.new(0, 1, list_width, rows)
    end

    private def list_width : Int32
      bounds.width // 2
    end

    def draw(painter : Painter) : Nil
      super
      left = list_width + 1
      beside = painter.within(Rect.new(left, 1, Math.max(bounds.width - left, 0), @list.bounds.height))
      Wrap.rows(whole, Math.max(beside.bounds.width, 1)).first(beside.bounds.height).each_with_index do |line, row|
        beside.text(0, row, line, beside.style("completion-about"))
      end
    end

    private def whole : String
      @list.selected.try { |index| entries[index]? } || "Nothing found"
    end

    # Select the next match, which is older.
    def older : Nil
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
