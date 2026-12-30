require "./pressable"

module Termify::Vision
  Theme.register("check-box", symbols: {ticked: "x", unticked: " "}, ticked: Look.new, focused: Look.new(reverse: true),
    pressed: Look.new(reverse: false))

  # A choice between yes and no. A click or the space bar changes it.
  #
  # ```
  # wrap = Termify::Vision::CheckBox.new("Wrap lines", ticked: true)
  # wrap.on_change { |ticked| editor.wrap = ticked }
  # ```
  #
  # Its looks are the theme's section `check-box`, with the states `ticked`, `focused`
  # and `pressed`, and the symbols `ticked` and `unticked`.
  class CheckBox < Pressable
    property label : String

    # Setting this does not call `#on_change`.
    property? ticked : Bool

    @on_change : Proc(Bool, Nil)? = nil

    def initialize(@label : String, @ticked : Bool = false)
    end

    # Call the block, with whether it is now ticked, each time the user changes it.
    def on_change(&block : Bool ->) : Nil
      @on_change = block
    end

    def press : Nil
      @ticked = !ticked?
      @on_change.try(&.call(ticked?))
    end

    # The columns it needs to show all of its label.
    def width : Int32
      Glyph.width_of(caption(Theme::DEFAULT))
    end

    def height_for(width : Int32) : Int32?
      1
    end

    def draw(painter : Painter) : Nil
      style = painter.style("check-box", ticked: ticked?, focused: focused?, pressed: pressed?)
      painter.text(0, 0, caption(painter.theme), style)
    end

    private def caption(theme : Theme) : String
      "[#{theme.symbol("check-box", ticked? ? "ticked" : "unticked")}] #{label}"
    end
  end
end
