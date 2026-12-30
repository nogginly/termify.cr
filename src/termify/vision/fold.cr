require "./group"
require "./pressable"

module Termify::Vision
  Theme.register("fold", symbols: {open: "v", closed: ">"}, open: Look.new, focused: Look.new(reverse: true), pressed: Look.new(reverse: false))
  Theme.register("fold-note", Look.new(dim: true))

  # A title that opens and closes what is beneath it.
  #
  # ```
  # thinking = Termify::Vision::Fold.new("Thinking", Termify::Vision::Label.new(wrap: true))
  # thinking.note = "12 s"
  # thinking.on_toggle { |open| status.text = open ? "Opened" : "Closed" }
  # ```
  #
  # A click on the title or Enter or Space toggles it, Right opens it, and Left closes it. While
  # it is closed the body is hidden: it can go on changing, and costs nothing.
  #
  # Add it to a `Column` with the size `:fit`, so that it gets more rows as it opens.
  #
  # The theme's section `fold` is for the title, with the states `open`, `focused` and `pressed`,
  # and the symbols `open` and `closed`. `fold-note` is for the note.
  class Fold < Group
    # How far in the body is: beneath the title, and not the mark before it.
    private INDENT = 2

    # What is beneath the title. Its `visible?` is for this view to set.
    getter body : View

    @title : Title
    @on_toggle : (Bool ->)? = nil

    delegate title, :title=, note, :note=, to: @title

    def initialize(title : String, @body : View, *, open : Bool = false, note : String = "")
      @title = Title.new(title, note)
      add(@title)
      add(body)
      body.visible = open
      @title.on_open { |wanted| toggle if wanted != open? }
    end

    def open? : Bool
      body.visible?
    end

    # Setting this does not call `#on_toggle`.
    def open=(open : Bool) : Bool
      body.visible = open
    end

    # Call the block, with whether it is now open, each time the user opens or closes it.
    def on_toggle(&block : Bool ->) : Nil
      @on_toggle = block
    end

    # The groups around it are told, so that a `ScrollView` keeps the title in sight, also when
    # it was at the end and follows that.
    private def toggle : Nil
      self.open = !open?
      group = parent
      while group
        group.input_used
        group = group.parent
      end
      @on_toggle.try(&.call(open?))
    end

    def width : Int32?
      inside = open? ? body.width : 0
      Math.max(@title.width, inside + INDENT) if inside
    end

    def height_for(width : Int32) : Int32?
      return 1 unless open?
      body.height_for(Math.max(width - INDENT, 0)).try(&.+(1))
    end

    def layout : Nil
      @title.bounds = Rect.new(0, 0, bounds.width, 1)
      body.bounds = Rect.new(INDENT, 1, Math.max(bounds.width - INDENT, 0), Math.max(bounds.height - 1, 0))
    end

    # The row with the mark, the title and the note.
    private class Title < Pressable
      # Free columns between the title and the note, at least.
      private GAP = 2

      property title : String
      property note : String

      @on_open : (Bool ->)? = nil

      def initialize(@title : String, @note : String)
      end

      # Called with whether the fold should be open.
      def on_open(&block : Bool ->) : Nil
        @on_open = block
      end

      def press : Nil
        @on_open.try(&.call(!open?))
      end

      def pressed_by?(key : Key) : Bool
        super || key.name?(:enter) || key.name?(open? ? Key::Name::Left : Key::Name::Right)
      end

      def width : Int32
        note = Glyph.width_of(self.note)
        Glyph.width_of(caption(Theme::DEFAULT)) + (note > 0 ? note + GAP : 0)
      end

      def height_for(width : Int32) : Int32?
        1
      end

      # A title that is too long is cut off, and not the note, which may say how it went. Only
      # a note that would take more than half of the row is left out.
      def draw(painter : Painter) : Nil
        note = Glyph.width_of(self.note)
        note = 0 if note + GAP > bounds.width // 2
        style = painter.style("fold", open: open?, focused: focused?, pressed: pressed?)
        room = note > 0 ? bounds.width - note - GAP : bounds.width
        painter.within(Rect.new(0, 0, room, 1)).text(0, 0, caption(painter.theme), style)
        painter.text(bounds.width - note, 0, self.note, painter.style("fold-note")) if note > 0
      end

      private def caption(theme : Theme) : String
        "#{theme.symbol("fold", open? ? "open" : "closed")} #{title}"
      end

      private def open? : Bool
        parent.as(Fold).open?
      end
    end
  end
end
