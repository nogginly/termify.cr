require "./pressable"

module Termify::Vision
  Theme.register("button", default: Look.new(bold: true), focused: Look.new(reverse: true),
    pressed: Look.new(reverse: false))

  # Runs a block when it is clicked, or when Enter or the space bar is pressed on it.
  #
  # ```
  # save = Termify::Vision::Button.new("Save")
  # save.on_press { document.save }
  # ```
  #
  # For the buttons of a dialog, see `Dialog#button`.
  #
  # Its looks are the theme's section `button`, with the states `default`, `focused`
  # and `pressed`.
  class Button < Pressable
    property label : String

    # Whether this is the button that Enter presses from anywhere in its dialog. Set by
    # `Dialog#button`.
    property? default = false

    @on_press : Proc(Nil)? = nil

    def initialize(@label : String)
    end

    def on_press(&block : ->) : Nil
      @on_press = block
    end

    def press : Nil
      @on_press.try(&.call)
    end

    def pressed_by?(key : Key) : Bool
      super || key.name?(:enter)
    end

    # The columns it needs to show all of its label.
    def width : Int32
      Glyph.width_of(caption)
    end

    def height_for(width : Int32) : Int32?
      1
    end

    def draw(painter : Painter) : Nil
      style = painter.style("button", default: default? && gets_enter?, focused: focused?, pressed: pressed?)
      painter.text(0, 0, caption, style)
    end

    private def caption : String
      "[ #{label} ]"
    end

    # A button that has the focus takes Enter itself, so that no other is then the
    # default.
    private def gets_enter? : Bool
      holder = root.focus_end
      holder.same?(self) || !holder.is_a?(Button)
    end
  end
end
