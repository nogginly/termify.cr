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
  #
  # A section can start from another, for a component made of others whose parts should be
  # set apart only where a theme says so:
  #
  # ```
  # Termify::Vision::Theme.register("volume-panel-button", like: "button")
  # ```
  #
  # A section can also name the symbols that its component draws, such as the tick of a check
  # box, so that a theme can choose others of the same width:
  #
  # ```
  # Termify::Vision::Theme.register("volume", symbols: {full: "#", empty: "-"})
  # theme.replace_symbols("volume", full: "█")
  # painter.theme.symbol("volume", "full") # => "█"
  # ```
  class Theme
    # A section's look, those of its states by name, the section it starts from, and its symbols
    # by name.
    private record Section, look : Look, states : Hash(String, Look), like : String? = nil,
      symbols : Hash(String, String) = {} of String => String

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

    # Something wrong in a theme file. `to_s` gives the line and what it is.
    record Problem, line : Int32, message : String do
      def to_s(io : IO) : Nil
        io << "line " << line << ": " << message
      end
    end

    # What `#load` puts in place of colours it cannot read: hard to miss, and
    # readable.
    INVALID = Look.new(fg: Colorize::ColorANSI::White, bg: Colorize::ColorANSI::Magenta)

    # Some editors put this at the start of a file. It is not part of the JSON.
    private BYTE_ORDER_MARK = '\uFEFF'

    # The looks that components register, and nothing else.
    DEFAULT = new

    @@registered = {} of String => Section

    @sections = {} of String => Section

    # The symbols that this theme gives a section, by their names.
    @symbols = {} of String => Hash(String, String)

    # Declare section *name*, with its default look and one for every state it can
    # be in. Raises `ArgumentError` if the name is taken.
    #
    # With *like* it starts from that section, which must be registered. It has the same
    # states and any that are given here. What neither these looks nor a theme set for it is as
    # it is for the other section, in that theme.
    #
    # The *symbols* are those its component draws, by name. With *like* it has those of the other
    # section too.
    def self.register(name : String, look : Look = Look.new, *, like : String? = nil,
                      symbols : NamedTuple = NamedTuple.new, **states) : Nil
      raise ArgumentError.new("Section '#{name}' is already registered") if @@registered.has_key?(name)
      looks = like ? registered(like).states.transform_values { Look.new } : {} of String => Look
      own = section(look, states)
      @@registered[name] = Section.new(look, looks.merge(own.states), like, by_name(symbols))
    end

    private def self.by_name(symbols : NamedTuple) : Hash(String, String)
      named = {} of String => String
      symbols.each { |symbol, text| named[symbol.to_s] = text }
      named
    end

    # Give section *name* these looks, in place of any this theme gave it before.
    # What they leave unset stays as registered. Raises `ArgumentError` if the
    # section, or a state, is not registered.
    def set(name : String, look : Look = Look.new, **states) : Nil
      registered = Theme.registered(name)
      states.each_key { |state| Theme.check_state(name, registered, state.to_s) }
      @sections[name] = Theme.section(look, states)
    end

    # Draw these symbols in section *name*, and leave its others as they are. Each must take up
    # as many columns as the one that is registered, so that another theme changes no layout.
    # Raises `ArgumentError` if one does not, or if the section or the symbol is not registered.
    #
    # ```
    # theme.replace_symbols("fold", closed: "▸", open: "▾")
    # ```
    #
    # Some terminals draw some symbols two columns wide where Vision counts one, which
    # `samples/vision/widths` shows.
    def replace_symbols(name : String, **symbols) : Nil
      symbols.each { |symbol, text| replace_symbol(name, symbol.to_s, text) }
    end

    private def replace_symbol(name : String, symbol : String, text : String) : Nil
      if wrong = Theme.wrong_width(name, symbol, text)
        raise ArgumentError.new("Symbol '#{symbol}' of section '#{name}': #{wrong}")
      end
      (@symbols[name] ||= {} of String => String)[symbol] = text
    end

    # Symbol *symbol* of section *name*, in this theme. Raises `ArgumentError` if either is not
    # registered.
    def symbol(name : String, symbol : String) : String
      found = nil
      Theme.lineage(name).each do |section|
        found = @symbols[section]?.try(&.[symbol]?) || Theme.registered(section).symbols[symbol]? || found
      end
      found || raise ArgumentError.new("Section '#{name}' has no symbol '#{symbol}'")
    end

    # What is wrong with *text* in place of a symbol, or nil.
    protected def self.wrong_width(name : String, symbol : String, text : String) : String?
      return "#{text.inspect} has a control character" if text.each_char.any?(&.control?)

      wanted = Glyph.width_of(DEFAULT.symbol(name, symbol))
      width = Glyph.width_of(text)
      "#{text.inspect} takes up #{width}, not #{wanted}" unless width == wanted
    end

    # Every registered section that has symbols, with their names.
    def self.symbols : Hash(String, Array(String))
      @@registered.keys.to_h { |name| {name, lineage(name).flat_map { |section| registered(section).symbols.keys }.uniq!} }.reject { |_, names| names.empty? }
    end

    # Every registered section, with the names of its states.
    def self.registry : Hash(String, Array(String))
      @@registered.transform_values(&.states.keys)
    end

    # Lay a theme file over this theme, property by property, and return what was
    # wrong with it. The file is JSON, as described by `schema/vision-theme.json`.
    #
    # ```
    # problems = File.open("theme.json") { |file| theme.load(file) }
    # problems.each { |problem| STDERR.puts problem }
    # ```
    #
    # Report the problems before `App.run` or after it, since the screen belongs to
    # the application in between.
    #
    # What cannot be used is left out, and the rest applies. But a look with a
    # colour that cannot be read is given *invalid* too, so that the mistake shows
    # on the screen; nil leaves out only that colour. A file that is not valid JSON,
    # in UTF-8, changes nothing.
    def load(file : IO, invalid : Look? = INVALID) : Array(Problem)
      text = file.gets_to_end.lchop(BYTE_ORDER_MARK)
      garbled = text.each_line.index { |line| !line.valid_encoding? }
      return [Problem.new(garbled + 1, "not valid UTF-8, so nothing in it was used")] if garbled

      reader = ThemeReader.new(text, invalid)
      reader.read
      reader.sections.each { |name, look, states| lay(name, look, states) }
      reader.symbols.each { |name, symbol, drawn| replace_symbol(name, symbol, drawn) }
      reader.problems
    rescue error : JSON::ParseException
      [Problem.new(error.line_number.to_i, "not valid JSON, so nothing in it was used: #{error.message}")]
    end

    # The style for section *name* drawn on *base*, with the states whose value is
    # true:
    #
    # ```
    # theme.style("button", base, focused: focused?)
    # ```
    #
    # For each property, a later state wins over an earlier one, any state over
    # the section, and within each this theme over what was registered. Where a section
    # starts from another, each of these comes from the other first. A colour
    # set by none of them is that of *base*, and an attribute is off.
    #
    # Raises `ArgumentError` if the section, or a state, is not registered, even
    # for a state that is false.
    def style(name : String, base : Style, **states) : Style
      compose(name, base, Style::Attr::None, states)
    end

    # *style* with section *name* laid over it. Its colours and attributes stay, except those
    # that the section sets.
    def over(name : String, style : Style, **states) : Style
      compose(name, style, style.attrs & ~Style::Attr::Reverse, states)
    end

    private def compose(name : String, base : Style, attrs : Style::Attr, states : NamedTuple) : Style
      seen = Seen.of(base)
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

    # Lay looks over those this theme already gives section *name*.
    private def lay(name : String, look : Look, states : Hash(String, Look)) : Nil
      if own = @sections[name]?
        look = own.look.merge(look)
        states = own.states.merge(states) { |_, mine, theirs| mine.merge(theirs) }
      end
      @sections[name] = Section.new(look, states)
    end

    # Yield the looks that apply, each to be laid over the ones before.
    private def each_look(name : String, states : NamedTuple, & : Look ->) : Nil
      registered = Theme.registered(name)
      names = Theme.lineage(name)
      names.each { |section| each_own(section) { |own| yield own.look } }
      states.each do |key, applies|
        state = key.to_s
        Theme.check_state(name, registered, state)
        next unless applies

        names.each { |section| each_own(section) { |own| own.states[state]?.try { |look| yield look } } }
      end
    end

    # Yield section *name* as registered, and then as this theme has it.
    private def each_own(name : String, & : Section ->) : Nil
      yield Theme.registered(name)
      @sections[name]?.try { |own| yield own }
    end

    # The section that *name* starts from, the one that starts from, and so on, furthest
    # first, and *name* itself last.
    protected def self.lineage(name : String) : Array(String)
      names = [name]
      while like = registered(names.last).like
        names << like
      end
      names.reverse!
    end
  end
end
