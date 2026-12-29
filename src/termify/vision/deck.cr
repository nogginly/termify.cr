require "./group"

module Termify::Vision
  # Shows one of its children at a time, in all of its room. The others are its cards that wait:
  # they keep all they have, and cost nothing until they show.
  #
  # ```
  # deck = Termify::Vision::Deck.new
  # deck.add(parser)
  # deck.add(notes)
  # deck.show(notes)
  # ```
  #
  # The first card shows to begin with. When the one that shows is removed, the next one does,
  # or the last if there is none after it.
  #
  # It hides and shows its cards by `View#visible?`, so leave that alone. A dialog added to a
  # deck is not a card, and opens over whichever shows. One added to a card shows with that card
  # only.
  class Deck < Group
    # The card that shows, or nil when there are none.
    getter card : View? = nil

    # The cards, in the order they were added.
    def cards : Array(View)
      children.reject(&.modal?)
    end

    # Put *view* after the other cards. It shows only if it is the first.
    def add(view : View, bounds : Rect = view.bounds) : View
      super
      return view if view.modal?

      view.visible = false
      show(view) unless card
      view
    end

    # Show *view* instead of the card that does now. The focus goes to it if it was in the
    # other, and otherwise stays: call `#focus` to move it. Raises `ArgumentError` if *view* is
    # not a card of this deck.
    def show(view : View) : Nil
      raise ArgumentError.new("The view is not a card of this deck") unless cards.any?(&.same?(view))

      @card.try(&.visible=(false))
      @card = view
      view.visible = true
      layout
    end

    # Take *view* out. It is visible afterwards, for use somewhere else.
    def remove(view : View) : Nil
      index = cards.index(&.same?(view))
      super
      return unless index

      view.visible = true
      return unless @card.try(&.same?(view))

      @card = nil
      (cards[index]? || cards.last?).try { |card| show(card) }
    end

    def layout : Nil
      card.try(&.bounds=(Rect.new(0, 0, bounds.width, bounds.height)))
    end

    # What the card that shows would like. The others are not asked, as that can be slow.
    def width : Int32?
      card.try(&.width)
    end

    def height_for(width : Int32) : Int32?
      card.try(&.height_for(width))
    end
  end
end
