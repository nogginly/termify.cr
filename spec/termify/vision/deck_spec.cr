require "../../spec_helper"
require "../../../src/termify/vision"

private alias Column = Termify::Vision::Column
private alias Deck = Termify::Vision::Deck
private alias Dialog = Termify::Vision::Dialog
private alias EventRouter = Termify::Vision::EventRouter
private alias Key = Termify::Vision::Key
private alias Label = Termify::Vision::Label
private alias Painter = Termify::Vision::Painter
private alias Rect = Termify::Vision::Rect
private alias ScrollView = Termify::Vision::ScrollView
private alias Surface = Termify::Vision::Surface
private alias TextField = Termify::Vision::TextField
private alias View = Termify::Vision::View

private def drawn(view : View, width : Int32, height : Int32) : Array(String)
  view.bounds = Rect.new(0, 0, width, height)
  view.update_layout
  surface = Surface.new(width, height)
  view.draw(Painter.new(surface))
  surface.to_s.lines
end

private def deck(*cards : View) : Deck
  deck = Deck.new
  deck.bounds = Rect.new(0, 0, 8, 1)
  cards.each { |card| deck.add(card) }
  deck
end

# Counts how often it is measured, placed and drawn.
private class Probe < View
  getter measured = 0
  getter placed = 0
  getter drawn = 0

  def height_for(width : Int32) : Int32?
    @measured += 1
    1
  end

  def layout : Nil
    @placed += 1
  end

  def draw(painter : Painter) : Nil
    @drawn += 1
  end
end

Spectator.describe Deck do
  let(one) { Label.new("one") }
  let(two) { Label.new("two") }
  let(three) { Label.new("three") }

  it "shows its first card to begin with" do
    deck = deck(one, two)
    expect(deck.card).to eq(one)
    expect(drawn(deck, 5, 1)).to eq(["one  "])
  end

  it "shows another in its place, in all of its room" do
    deck = deck(one, two)
    drawn(deck, 5, 2)
    deck.show(two)
    expect(two.bounds).to eq(Rect.new(0, 0, 5, 2))
    expect(drawn(deck, 5, 2)).to eq(["two  ", "     "])
  end

  it "shows only cards of its own" do
    deck = deck(one)
    expect { deck.show(two) }.to raise_error(ArgumentError, /not a card/)
    expect(deck.card).to eq(one)
  end

  it "is empty without cards" do
    deck = deck(one)
    deck.remove(one)
    expect(deck.card).to be_nil
    expect(drawn(deck, 3, 1)).to eq(["   "])
    deck.add(two)
    expect(deck.card).to eq(two)
  end

  describe "#remove" do
    it "shows the next card when the one that shows goes" do
      deck = deck(one, two, three)
      deck.show(two)
      deck.remove(two)
      expect(deck.card).to eq(three)
    end

    it "shows the one before when there is none after it" do
      deck = deck(one, two, three)
      deck.show(three)
      deck.remove(three)
      expect(deck.card).to eq(two)
    end

    it "leaves the card that shows when another goes" do
      deck = deck(one, two, three)
      deck.show(two)
      deck.remove(one)
      expect(deck.card).to eq(two)
    end

    it "leaves the view fit for use elsewhere" do
      deck = deck(one, two)
      deck.remove(two)
      expect(two.visible?).to be_true
    end
  end

  it "costs nothing for a card that does not show" do
    probe = Probe.new
    deck = deck(one, probe)
    3.times { drawn(deck, 9, 2) }
    expect({probe.measured, probe.placed, probe.drawn}).to eq({0, 0, 0})
    deck.show(probe)
    drawn(deck, 9, 2)
    expect({probe.placed, probe.drawn}).to eq({1, 1})
  end

  it "shows what a card received while it waited" do
    log = Label.new("1", wrap: true)
    view = ScrollView.new(log, follow: true)
    deck = deck(one, view)
    drawn(deck, 3, 2)
    log.text = "1\n2\n3"
    drawn(deck, 3, 2)
    deck.show(view)
    expect(drawn(deck, 3, 2).map(&.[0])).to eq(['2', '3'])
  end

  it "would like what the card that shows would" do
    deck = deck(one, Label.new("more\nrows"))
    expect({deck.width, deck.height_for(9)}).to eq({3, 1})
    deck.show(deck.cards.last)
    expect({deck.width, deck.height_for(9)}).to eq({4, 2})
  end

  describe "the focus" do
    let(first) { TextField.new("first") }
    let(second) { TextField.new("second") }

    it "goes to the card that shows if it was in the other" do
      deck = deck(first, second)
      deck.show(second)
      expect(second.focused?).to be_true
      deck.show(first)
      expect(first.focused?).to be_true
    end

    it "stays where it is outside the deck, until the deck is given it" do
      list = TextField.new
      deck = deck(first, second)
      screen = Column.new
      screen.add(list)
      screen.add(deck)
      deck.show(second)
      expect(list.focused?).to be_true
      deck.focus
      expect(second.focused?).to be_true
    end

    it "returns to where it was in each card" do
      card = Column.new
      name = TextField.new
      place = TextField.new
      card.add(name)
      card.add(place)
      deck = deck(card, second)
      place.focus
      deck.show(second)
      deck.show(card)
      expect(place.focused?).to be_true
    end
  end

  describe "a dialog" do
    let(field) { TextField.new }
    let(session) { Column.new.tap(&.add(TextField.new)) }
    let(dialog) { Dialog(Bool).new("Run?", Rect.new(0, 0, 8, 3), Label.new("x")) { } }

    it "in a card takes input only while that card shows" do
      deck = deck(session, field)
      session.add(dialog)
      deck.show(field)
      EventRouter.new(deck).route(Key.new('a'))
      expect(field.text).to eq("a")
      deck.show(session)
      expect(deck.top_modal).to eq(dialog)
    end

    it "in the deck is not a card" do
      deck = deck(session, field)
      deck.add(dialog)
      expect(deck.cards).to eq([session, field] of View)
      deck.show(field)
      expect({dialog.visible?, deck.top_modal}).to eq({true, dialog})
      deck.remove(dialog)
      expect(deck.card).to eq(field)
    end
  end
end
