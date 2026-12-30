require "./group"

module Termify::Vision
  Theme.register("scroll-view")
  Theme.register("scroll-view-scrollbar", symbols: Scrollbar::SYMBOLS, focused: Look.new(bold: true))

  # Shows part of a view that is higher than there is room for, with a bar beside it.
  #
  # ```
  # help = Termify::Vision::ScrollView.new(Termify::Vision::Label.new(text, wrap: true))
  # log = Termify::Vision::ScrollView.new(output, follow: true)
  # form = Termify::Vision::ScrollView.new(fields, min_height: 3, max_height: 10)
  # ```
  #
  # The content must define `View#height_for`, or it is only as high as this view and there
  # is nothing to scroll.
  #
  # The wheel scrolls, and so do the arrows, Page Up, Page Down, Home and End when nothing in
  # the content wants them. When the focus moves within the content, or the view that has it
  # uses a key, that is brought into sight. After that the user can scroll away from it.
  #
  # Its looks are the theme's sections `scroll-view`, for the background, and
  # `scroll-view-scrollbar`, with the state `focused` for when the keys scroll because
  # nothing in the content can have the focus.
  class ScrollView < Group
    # Rows that one step of the wheel scrolls by.
    private WHEEL = 3

    getter content : View

    # How many rows of the content are above the part that shows.
    getter scroll = 0

    # Limits to the height this view would like, which is otherwise that of its content.
    property min_height : Int32
    property max_height : Int32

    # Whether to stay at the end as the content grows, or as this view changes size. It does
    # so only while it is at the end, so a user who scrolls up is left there.
    property? follow : Bool

    # The most that can be scrolled, with the last row of the content at the bottom.
    @last_scroll = 0

    # The view in the content that had the focus in the last frame.
    @focused : View? = nil

    # Whether to bring the focus into sight, wherever the user has scrolled to.
    @seek = false

    def initialize(@content : View, *, @min_height : Int32 = 1, @max_height : Int32 = Int32::MAX, @follow : Bool = false)
      add(@content)
    end

    def width : Int32?
      content.width.try { |columns| columns + 1 }
    end

    # One column is always kept for the bar. So the content is measured for one width only,
    # and does not wrap anew when the bar appears.
    def height_for(width : Int32) : Int32?
      content.height_for(content_width(width)).try { |rows| Math.max(Math.min(rows, max_height), min_height) }
    end

    def layout : Nil
      follows = follow? && at_end?
      width = content_width(bounds.width)
      height = Math.max(content.height_for(width) || 0, bounds.height)
      @last_scroll = height - bounds.height
      @scroll = follows ? @last_scroll : scroll.clamp(0, @last_scroll)
      content.bounds = Rect.new(0, -scroll, width, height)
    end

    def update_layout : Nil
      super
      show_focus
    end

    # Whether the last row of the content shows.
    def at_end? : Bool
      scroll >= @last_scroll
    end

    # Put *row* of the content at the top, or as near to it as there is content for.
    # Returns false when that changes nothing.
    def scroll_to(row : Int32) : Bool
      before = scroll
      @scroll = row.clamp(0, @last_scroll)
      content.bounds = Rect.new(0, -scroll, content.bounds.width, content.bounds.height)
      before != scroll
    end

    def scroll_to_end : Bool
      scroll_to(@last_scroll)
    end

    # When nothing in the content can have the focus this can, so that the keys scroll. Not
    # when it all shows, or Tab would stop here for nothing.
    def focusable? : Bool
      @last_scroll > 0
    end

    def draw(painter : Painter) : Nil
      painter = painter.on("scroll-view")
      super(painter)
      return if bounds.width.zero?

      style = painter.style("scroll-view-scrollbar", focused: focused?)
      bar = painter.within(Rect.new(bounds.width - 1, 0, 1, bounds.height))
      Scrollbar.draw(bar, scroll, content.bounds.height, "scroll-view-scrollbar", style)
    end

    # Keys and the wheel are left alone when there is nowhere further to scroll, for a view
    # around this one.
    def handle(event : Event) : Bool
      row = case event
            when Key   then destination(event)
            when Mouse then wheel(event)
            end
      row ? scroll_to(row) : false
    end

    private def destination(key : Key) : Int32?
      return unless key.modifiers.none?

      page = Math.max(bounds.height - 1, 1)
      case key.code
      when Key::Name::Up       then scroll - 1
      when Key::Name::Down     then scroll + 1
      when Key::Name::PageUp   then scroll - page
      when Key::Name::PageDown then scroll + page
      when Key::Name::Home     then 0
      when Key::Name::End      then @last_scroll
      end
    end

    private def wheel(event : Mouse) : Int32?
      case event.button
      when .wheel_up?   then scroll - WHEEL
      when .wheel_down? then scroll + WHEEL
      end
    end

    private def content_width(width : Int32) : Int32
      Math.max(width - 1, 0)
    end

    def input_used : Nil
      @seek = true
    end

    # Bring the focus into sight if another view has it than in the last frame, or it has
    # used a key since. Where it is on the screen says nothing, as text that grows above it
    # moves it too.
    private def show_focus : Nil
      view = root.focus_end
      view = nil unless view.inside?(content)
      seek = @seek || view.try(&.object_id) != @focused.try(&.object_id)
      @focused = view
      @seek = false
      show(view) if view && seek
    end

    # A view that shows in part is left where it is, unless it says which of its rows matters.
    # Otherwise a press on it would move it from under the pointer.
    private def show(view : View) : Nil
      top = view.origin.last - content.origin.last
      bottom = top + view.bounds.height - 1
      if row = view.focus_row
        top = bottom = top + row
      end
      return if bottom >= scroll && top < scroll + bounds.height

      above = top < scroll || bottom - top >= bounds.height
      scroll_to(above ? top : bottom + 1 - bounds.height)
    end
  end
end
