require "./completion"
require "./group"
require "./label"
require "./list"
require "./popup"

module Termify::Vision
  Theme.register("completion", like: "popup")
  Theme.register("completion-frame", like: "popup-frame")
  Theme.register("completion-list", like: "list")
  Theme.register("completion-list-row", like: "list-row")
  Theme.register("completion-list-scrollbar", like: "list-scrollbar")
  Theme.register("completion-about", like: "label")

  # :nodoc:
  # The list that a `Completion` opens, with what there is to say about the selected entry
  # beside it. It has the state of one completion, and calls the block when an entry is to be
  # taken. The text is the business of the `TextInput` that it belongs to.
  class CompletionMenu < Group
    # The most rows, and the columns for what is beside the list.
    private ROWS  =  8
    private ABOUT = 34

    # The offer that is open, or nil.
    getter offer : Completion::Offer? = nil

    # Where the offer is from.
    getter source : Completion::Source? = nil

    # What the user has typed of an entry.
    getter typed = ""

    @list : List(Completion::Entry)
    @on_take : ->

    def initialize(&@on_take : ->)
      @list = List(Completion::Entry).new([] of Completion::Entry, &.label)
      @list.section = "completion-list"
      @list.click_chooses = true
      add(@list)
      take = @on_take
      @list.on_choose { take.call }
    end

    def open? : Bool
      !offer.nil?
    end

    # Show *offer*. An entry that is *typed* in full is selected, or else the first.
    def open(@offer : Completion::Offer, @source : Completion::Source, @typed : String) : Nil
      @list.items = offer.entries
      @list.select_row(offer.entries.index { |entry| entry.text == typed } || 0)
    end

    def close : Nil
      @offer = nil
      @source = nil
    end

    def selected : Completion::Entry?
      @list.selected if open?
    end

    # What all the entries begin with.
    def common : String
      texts = @list.items.map(&.text)
      first = texts.shift? || ""
      size = texts.min_of? { |text| common_size(first, text) } || first.size
      first[0, size]
    end

    private def common_size(first : String, second : String) : Int32
      size = 0
      first.each_char.zip(second.each_char) do |mine, theirs|
        break unless mine == theirs
        size += 1
      end
      size
    end

    def width : Int32
      list_width + (about? ? ABOUT + 1 : 0)
    end

    # High enough for the longest text beside the list, so that selecting does not resize it.
    def height : Int32
      about = @list.items.max_of? { |entry| about_rows(entry, ABOUT).size } || 0
      Math.max(@list.items.size, about).clamp(1, ROWS)
    end

    def layout : Nil
      @list.bounds = Rect.new(0, 0, Math.min(list_width, bounds.width), Math.min(@list.items.size, bounds.height))
    end

    # One column more than the longest label, for the bar.
    private def list_width : Int32
      (@list.items.max_of? { |entry| Glyph.width_of(entry.label) } || 0) + 1
    end

    private def about? : Bool
      @list.items.any?(&.about)
    end

    private def about_rows(entry : Completion::Entry, width : Int32) : Array(String)
      about = entry.about
      about && width > 0 ? Wrap.rows(about, width) : [] of String
    end

    def draw(painter : Painter) : Nil
      super
      return unless entry = selected

      left = list_width + 1
      beside = painter.within(Rect.new(left, 0, Math.max(bounds.width - left, 0), bounds.height))
      style = beside.style("completion-about")
      about_rows(entry, bounds.width - left).each_with_index { |line, row| beside.text(0, row, line, style) }
    end

    # Takes only the keys that select, and Enter unless there is nothing left to put in. The
    # others go on to the text.
    def handle(event : Event) : Bool
      return false unless event.is_a?(Key) && event.modifiers.none?

      case event.code
      when Key::Name::Up, Key::Name::Down, Key::Name::PageUp, Key::Name::PageDown
        @list.handle(event)
      when Key::Name::Enter
        return false if selected.try(&.text) == @typed
        @on_take.call
        true
      else
        false
      end
    end
  end
end
