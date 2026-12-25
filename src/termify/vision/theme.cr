module Termify::Vision
  # How each kind of component looks. A theme maps the name of a section, such as
  # `button`, to a `Look`, with one more for each state it can be in, such as
  # focused.
  #
  # A component registers its section with the looks it has by default, and asks
  # `Painter#style` for a style as it draws. An application's theme then holds
  # only what differs from the defaults:
  #
  # ```
  # class Button < Termify::Vision::View
  #   Termify::Vision::Theme.register("button", focused: Termify::Vision::Look.new(reverse: true))
  # end
  #
  # theme = Termify::Vision::Theme.new
  # theme.set("button", Termify::Vision::Look.new(fg: white, bg: green))
  # ```
  #
  # A part of a component that needs a look of its own has its own section, named
  # with a hyphen: `window`, `window-frame`.
  class Theme
    # A section's look, and those of its states by name.
    private record Section, look : Look, states : Hash(String, Look)

    # The two colours seen, whichever way round the terminal is asked for them.
    # They have to be tracked apart from `Style`, because the terminal's own text
    # colour can be seen as a background only by asking for reverse.
    private struct Seen
      # A colour, and whether it is the default of the other of the two: the
      # terminal's background seen as text, or its text colour as a background.
      private record Ink, color : ANSI::Color, crossed : Bool = false do
        def cross : Ink
          color == Style::DEFAULT_COLOR ? Ink.new(color, !crossed) : self
        end
      end

      def initialize(@text : Ink, @ground : Ink)
      end

      def self.of(style : Style) : Seen
        seen = new(Ink.new(style.fg), Ink.new(style.bg))
        style.attrs.reverse? ? seen.exchange : seen
      end

      def exchange : Seen
        Seen.new(@ground.cross, @text.cross)
      end

      def with(fg : ANSI::Color?, bg : ANSI::Color?) : Seen
        Seen.new(fg ? Ink.new(fg) : @text, bg ? Ink.new(bg) : @ground)
      end

      # A style that shows these colours, with reverse only where nothing else
      # would do.
      def style(attrs : Style::Attr) : Style
        if @text.crossed || @ground.crossed
          Style.new(@ground.color, @text.color, attrs | Style::Attr::Reverse)
        else
          Style.new(@text.color, @ground.color, attrs)
        end
      end
    end

    # The looks that components register, and nothing else.
    DEFAULT = new

    @@registered = {} of String => Section

    @sections = {} of String => Section

    # Declare section *name*, with its default look and one for every state it can
    # be in. Raises `ArgumentError` if the name is taken.
    def self.register(name : String, look : Look = Look.new, **states) : Nil
      raise ArgumentError.new("Section '#{name}' is already registered") if @@registered.has_key?(name)
      @@registered[name] = section(look, states)
    end

    # Give section *name* these looks, in place of any this theme gave it before.
    # What they leave unset stays as registered. Raises `ArgumentError` if the
    # section, or a state, is not registered.
    def set(name : String, look : Look = Look.new, **states) : Nil
      registered = Theme.registered(name)
      states.each_key { |state| Theme.check_state(name, registered, state.to_s) }
      @sections[name] = Theme.section(look, states)
    end

    # The style for section *name* drawn on *base*, with the states whose value is
    # true:
    #
    # ```
    # theme.style("button", base, focused: focused?)
    # ```
    #
    # For each property, a later state wins over an earlier one, any state over
    # the section, and within each this theme over what was registered. A colour
    # set by none of them is that of *base*, and an attribute is off.
    #
    # Raises `ArgumentError` if the section, or a state, is not registered, even
    # for a state that is false.
    def style(name : String, base : Style, **states) : Style
      seen = Seen.of(base)
      attrs = Style::Attr::None
      reversed = false
      each_look(name, states) do |look|
        flip = look.reverse
        unless flip.nil? || flip == reversed
          seen = seen.exchange
          reversed = flip
        end
        seen = seen.with(look.fg, look.bg)
        attrs = look.apply(attrs)
      end
      seen.style(attrs)
    end

    # The line style of section *name* in the given states, found as for `#style`.
    # Single when none is set.
    def border(name : String, **states) : Painter::Border
      kind = Painter::Border::Single
      each_look(name, states) { |look| kind = look.border || kind }
      kind
    end

    protected def self.registered(name : String) : Section
      @@registered[name]? || raise ArgumentError.new("No section '#{name}' is registered")
    end

    protected def self.check_state(name : String, section : Section, state : String) : Nil
      return if section.states.has_key?(state)
      raise ArgumentError.new("Section '#{name}' has no state '#{state}'")
    end

    protected def self.section(look : Look, states : NamedTuple) : Section
      looks = {} of String => Look
      states.each { |state, state_look| looks[state.to_s] = state_look }
      Section.new(look, looks)
    end

    # Yield the looks that apply, each to be laid over the ones before.
    private def each_look(name : String, states : NamedTuple, & : Look ->) : Nil
      registered = Theme.registered(name)
      own = @sections[name]?
      yield registered.look
      yield own.look if own
      states.each do |key, applies|
        state = key.to_s
        Theme.check_state(name, registered, state)
        next unless applies

        yield registered.states[state]
        look = own.try(&.states[state]?)
        yield look if look
      end
    end
  end
end
