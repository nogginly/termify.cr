require "json"

module Termify::Vision
  # :nodoc:
  # Reads the looks in a theme file, noting every mistake and reading on. Raises
  # `JSON::ParseException` where the file is not JSON. See `Theme#load`.
  class ThemeReader
    private ATTRIBUTES = {"bold", "dim", "italic", "underline", "reverse", "strikethrough"}

    # The most of a wrong value to repeat in a message.
    private QUOTED = 40

    getter problems = [] of Theme::Problem

    # The name, look and states of each section, in the order of the file.
    getter sections = [] of {String, Look, Hash(String, Look)}

    # The section, name and text of each symbol.
    getter symbols = [] of {String, String, String}

    def initialize(@text : String, @invalid : Look?)
      @known = Theme.registry
      @known_symbols = Theme.symbols
    end

    def read : Nil
      pull = JSON::PullParser.new(@text)
      each_property(pull, "a theme file") do |key, line|
        case key
        when "$schema"  then pull.skip
        when "sections" then each_property(pull, key) { |name, place| read_section(pull, name, place) }
        else                 reject(pull, line, "unknown property #{key.inspect}")
        end
      end
    end

    private def read_section(pull : JSON::PullParser, name : String, line : Int32) : Nil
      known = @known[name]?
      return reject(pull, line, "no section named #{name.inspect}") unless known

      states = {} of String => Look
      look = read_look(pull, name) do |key, _|
        if key == "symbols"
          read_symbols(pull, name)
          next true
        end
        next false unless key == "states"
        each_property(pull, "#{name}.states") do |state, place|
          if known.includes?(state)
            states[state] = read_look(pull, "#{name}.states.#{state}") { false }
          else
            reject(pull, place, "section #{name.inspect} has no state #{state.inspect}")
          end
        end
        true
      end
      sections << {name, look, states}
    end

    private def read_symbols(pull : JSON::PullParser, name : String) : Nil
      known = @known_symbols[name]? || [] of String
      each_property(pull, "#{name}.symbols") do |symbol, line|
        next reject(pull, line, "section #{name.inspect} has no symbol #{symbol.inspect}") unless known.includes?(symbol)

        path = "#{name}.symbols.#{symbol}"
        text = read_name(pull, line, path, "a symbol") { |value| value }
        next unless text

        if wrong = Theme.wrong_width(name, symbol, text)
          report(line, "#{path}: #{wrong}")
        else
          symbols << {name, symbol, text}
        end
      end
    end

    # Read the properties of a look. Any other is yielded with its line, to be read
    # by the block, which returns false if it does not know it either.
    private def read_look(pull : JSON::PullParser, path : String, & : String, Int32 -> Bool) : Look
      look = Look.new
      unreadable = false
      each_property(pull, path) do |key, line|
        case key
        when "fg", "bg"
          color = read_name(pull, line, "#{path}.#{key}", "a colour") { |name| ANSI.color?(name) }
          unreadable ||= color.nil?
          look = look.merge(key == "fg" ? Look.new(fg: color) : Look.new(bg: color))
        when "border"
          border = read_name(pull, line, "#{path}.border", "a border") { |name| Painter::Border.parse?(name) }
          look = look.merge(Look.new(border: border))
        when .in?(ATTRIBUTES)
          look = look.merge(read_attribute(pull, line, path, key))
        else
          reject(pull, line, "#{path}: unknown property #{key.inspect}") unless yield key, line
        end
      end
      invalid = @invalid
      unreadable && invalid ? look.merge(invalid) : look
    end

    # Read a string and return what the block makes of it. Reports it, and returns
    # nil, when that is nil or the value is not a string.
    private def read_name(pull : JSON::PullParser, line : Int32, path : String, kind : String, & : String -> T?) : T? forall T
      unless pull.kind.string?
        report(line, "#{path}: #{quoted(pull.read_raw)} is not #{kind}")
        return
      end

      name = pull.read_string
      found = yield name
      report(line, "#{path}: #{quoted(name.inspect)} is not #{kind}") if found.nil?
      found
    end

    private def read_attribute(pull : JSON::PullParser, line : Int32, path : String, key : String) : Look
      unless pull.kind.bool?
        report(line, "#{path}.#{key}: #{quoted(pull.read_raw)} is not true or false")
        return Look.new
      end

      value = pull.read_bool
      case key
      when "bold"      then Look.new(bold: value)
      when "dim"       then Look.new(dim: value)
      when "italic"    then Look.new(italic: value)
      when "underline" then Look.new(underline: value)
      when "reverse"   then Look.new(reverse: value)
      else                  Look.new(strikethrough: value)
      end
    end

    # Yield each property of an object, and the line it is on. Reports a value that
    # is no object.
    private def each_property(pull : JSON::PullParser, path : String, & : String, Int32 ->) : Nil
      line = Math.max(pull.line_number, 1)
      return reject(pull, line, "#{path} must be an object") unless pull.kind.begin_object?

      pull.read_object { |key, location| yield key, location[0].to_i }
    end

    private def reject(pull : JSON::PullParser, line : Int32, message : String) : Nil
      report(line, message)
      pull.skip
    end

    private def report(line : Int32, message : String) : Nil
      problems << Theme::Problem.new(line, message)
    end

    private def quoted(value : String) : String
      value.size > QUOTED ? "#{value[0, QUOTED]}..." : value
    end
  end
end
