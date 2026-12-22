module Termify::Vision
  # Turns the bytes a terminal sends into events. Reads nothing and keeps no
  # clock: bytes go into `#feed`, events come out, and a sequence cut short by
  # the end of one call is finished by the next.
  #
  # Two situations need the caller's clock, because no byte settles them. After
  # an Escape byte, either a sequence follows at once or the Escape key was
  # pressed (`#ambiguous?`). In a paste, the end marker might never come
  # (`#pasting?`). When nothing has arrived for long enough, call `#resolve`.
  #
  # Sequences that mean nothing here, late replies to queries among them, are
  # dropped whole rather than taken as typing. `Resize` never comes from bytes.
  class Decoder
    private enum State
      Ground
      # After ESC.
      Escape
      # After ESC [, collecting parameters up to a final letter.
      Csi
      # After ESC O, which one more byte completes.
      Ss3
      # Partway through a character of several bytes.
      Utf8
      Paste
    end

    private ESC         = 0x1b_u8
    private REPLACEMENT = '\u{FFFD}'

    # Number, before `~`, that opens a paste, and the bytes that close one.
    private PASTE_START = 200
    private PASTE_END   = "\e[201~".to_slice

    private LINE_ENDING = /\r\n?/

    # Parameters of a key: numbers only, with none of the prefixes that mark
    # replies and private sequences.
    private KEY_PARAMETERS = /\A[\d;:]*\z/

    # Final letter of `ESC [ 1 ; <modifiers> <letter>`. `R` is absent because it
    # also ends a cursor position report.
    private LETTER_KEYS = {
      'A' => Key::Name::Up,
      'B' => Key::Name::Down,
      'C' => Key::Name::Right,
      'D' => Key::Name::Left,
      'F' => Key::Name::End,
      'H' => Key::Name::Home,
      'P' => Key::Name::F1,
      'Q' => Key::Name::F2,
      'S' => Key::Name::F4,
    }

    # Letters after ESC O that `LETTER_KEYS` lacks.
    private SS3_KEYS = {
      'M' => Key::Name::Enter,
      'R' => Key::Name::F3,
    }

    # Letters after `ESC [ [`, sent by the Linux console.
    private CONSOLE_KEYS = {
      'A' => Key::Name::F1,
      'B' => Key::Name::F2,
      'C' => Key::Name::F3,
      'D' => Key::Name::F4,
      'E' => Key::Name::F5,
    }

    # Number of `ESC [ <number> ; <modifiers> ~`.
    private TILDE_KEYS = {
       1 => Key::Name::Home,
       2 => Key::Name::Insert,
       3 => Key::Name::Delete,
       4 => Key::Name::End,
       5 => Key::Name::PageUp,
       6 => Key::Name::PageDown,
       7 => Key::Name::Home,
       8 => Key::Name::End,
      11 => Key::Name::F1,
      12 => Key::Name::F2,
      13 => Key::Name::F3,
      14 => Key::Name::F4,
      15 => Key::Name::F5,
      17 => Key::Name::F6,
      18 => Key::Name::F7,
      19 => Key::Name::F8,
      20 => Key::Name::F9,
      21 => Key::Name::F10,
      23 => Key::Name::F11,
      24 => Key::Name::F12,
    }

    # Number of `ESC [ <number> ; <modifiers> u` where it is not simply the
    # character's code point. Keypad keys count as their ordinary equivalents.
    private CSI_U_KEYS = {
          9 => Key::Name::Tab,
         13 => Key::Name::Enter,
         27 => Key::Name::Escape,
        127 => Key::Name::Backspace,
      57399 => '0',
      57400 => '1',
      57401 => '2',
      57402 => '3',
      57403 => '4',
      57404 => '5',
      57405 => '6',
      57406 => '7',
      57407 => '8',
      57408 => '9',
      57409 => '.',
      57410 => '/',
      57411 => '*',
      57412 => '-',
      57413 => '+',
      57414 => Key::Name::Enter,
      57415 => '=',
      57416 => ',',
      57417 => Key::Name::Left,
      57418 => Key::Name::Right,
      57419 => Key::Name::Up,
      57420 => Key::Name::Down,
      57421 => Key::Name::PageUp,
      57422 => Key::Name::PageDown,
      57423 => Key::Name::Home,
      57424 => Key::Name::End,
      57425 => Key::Name::Insert,
      57426 => Key::Name::Delete,
    }

    # Mouse codes once modifiers and motion are masked off.
    private MOUSE_BUTTONS = {
        0 => Mouse::Button::Left,
        1 => Mouse::Button::Middle,
        2 => Mouse::Button::Right,
        3 => Mouse::Button::None,
       64 => Mouse::Button::WheelUp,
       65 => Mouse::Button::WheelDown,
       66 => Mouse::Button::WheelLeft,
       67 => Mouse::Button::WheelRight,
      128 => Mouse::Button::Back,
      129 => Mouse::Button::Forward,
    }

    private MOUSE_BUTTON_MASK = 0b1100_0011
    private MOUSE_MOTION      = 0b0010_0000
    private MOUSE_WHEEL       = 0b0100_0000

    @state = State::Ground
    @events = [] of Event

    # Bytes collected for the sequence, character or paste under way.
    @bytes = IO::Memory.new

    # Length in bytes of the character under way.
    @utf8_length = 0

    # Alt, when ESC came just before the key being decoded.
    @held = Modifiers::None

    # Decode *bytes* and return the events they complete, in order.
    def feed(bytes : Bytes) : Array(Event)
      bytes.each { |byte| consume(byte) }
      take_events
    end

    # True when the bytes so far are a key press in themselves, or the start of
    # a longer sequence: ESC, `ESC [` or `ESC O`.
    def ambiguous? : Bool
      @state.escape? || @state.ss3? || (@state.csi? && @bytes.size.zero?)
    end

    # True between the start and end markers of a paste.
    def pasting? : Bool
      @state.paste?
    end

    # Stop waiting. Ambiguous bytes become the key press they stand for, and an
    # unfinished paste ends here. Otherwise does nothing.
    def resolve : Array(Event)
      return take_events unless ambiguous? || pasting?

      state = @state
      @state = State::Ground
      case state
      when .escape? then key(Key::Name::Escape)
      when .csi?    then key('[', Modifiers::Alt)
      when .ss3?    then key('o', Modifiers::Alt | Modifiers::Shift)
      else               finish_paste(@bytes.size)
      end
      take_events
    end

    private def take_events : Array(Event)
      taken = @events
      @events = [] of Event
      taken
    end

    private def consume(byte : UInt8) : Nil
      case @state
      in .ground? then ground(byte)
      in .escape? then escape(byte)
      in .csi?    then csi(byte)
      in .ss3?    then ss3(byte)
      in .utf8?   then utf8(byte)
      in .paste?  then paste(byte)
      end
    end

    private def ground(byte : UInt8) : Nil
      @state = State::Ground
      case byte
      when ESC              then @state = State::Escape
      when 0x00..0x1f, 0x7f then control(byte)
      when 0x20..0x7e       then character(byte.unsafe_chr)
      else                       start_utf8(byte)
      end
    end

    # A second ESC is a press of the Escape key followed by a new sequence.
    private def escape(byte : UInt8) : Nil
      case byte
      when ESC then key(Key::Name::Escape)
      when '['.ord
        @bytes.clear
        @state = State::Csi
      when 'O'.ord then @state = State::Ss3
      else
        @held = Modifiers::Alt
        ground(byte)
      end
    end

    # Collect parameters up to the final letter. A `[` straight after `ESC [` is
    # a parameter, not a final. A byte that cannot belong to the sequence means
    # it was cut short: it is dropped, and the byte starts afresh.
    private def csi(byte : UInt8) : Nil
      opening = byte == '['.ord && @bytes.size.zero?
      if opening || (0x20..0x3f).includes?(byte)
        @bytes.write_byte(byte)
      elsif (0x40..0x7e).includes?(byte)
        @state = State::Ground
        finish_csi(@bytes.to_s, byte.unsafe_chr)
      else
        ground(byte)
      end
    end

    private def finish_csi(parameters : String, final : Char) : Nil
      if parameters.starts_with?('<')
        mouse(numbers(parameters.lchop), final)
      elsif parameters == "["
        CONSOLE_KEYS[final]?.try { |name| key(name) }
      elsif parameters.matches?(KEY_PARAMETERS)
        sequence_key(numbers(parameters), final)
      end
    end

    # The first number of each `;` field, or nil where there is none. What
    # follows a `:` is detail that is never asked for.
    private def numbers(parameters : String) : Array(Int32?)
      parameters.split(';').map(&.split(':').first.to_i?)
    end

    private def sequence_key(fields : Array(Int32?), final : Char) : Nil
      number = fields[0]? || 0
      modifiers = modifiers_from(fields[1]? || 1)
      case final
      when 'u' then csi_u_key(number, modifiers)
      when '~' then tilde_key(number, modifiers)
      when 'Z' then key(Key::Name::Tab, modifiers | Modifiers::Shift)
      else          LETTER_KEYS[final]?.try { |name| key(name, modifiers) }
      end
    end

    # Modifiers are sent as their bits plus one. Lock keys are masked off.
    private def modifiers_from(parameter : Int32) : Modifiers
      Modifiers.new(Math.max(parameter - 1, 0) & 0x0f)
    end

    private def tilde_key(number : Int32, modifiers : Modifiers) : Nil
      if number == PASTE_START
        @bytes.clear
        @state = State::Paste
      else
        TILDE_KEYS[number]?.try { |name| key(name, modifiers) }
      end
    end

    private def csi_u_key(number : Int32, modifiers : Modifiers) : Nil
      if code = CSI_U_KEYS[number]?
        key(code, modifiers)
      elsif character_code?(number)
        key(number.unsafe_chr, modifiers)
      end
    end

    # False for control codes, surrogates, and the private-use range in which
    # the protocol numbers keys that have no character.
    private def character_code?(number : Int32) : Bool
      (0x20..0xd7ff).includes?(number) || (0xf900..0x10ffff).includes?(number)
    end

    private def ss3(byte : UInt8) : Nil
      if (0x20..0x7e).includes?(byte)
        @state = State::Ground
        letter = byte.unsafe_chr
        name = LETTER_KEYS[letter]? || SS3_KEYS[letter]?
        key(name) if name
      else
        ground(byte)
      end
    end

    # Column and row are sent from 1. The modifier bits sit two places up, in
    # the order `Modifiers` has them.
    private def mouse(fields : Array(Int32?), final : Char) : Nil
      values = fields.compact
      return unless values.size == 3 && final.in?('M', 'm')

      code, column, row = values
      button = MOUSE_BUTTONS[code & MOUSE_BUTTON_MASK]?
      return unless button

      modifiers = Modifiers.new((code >> 2) & 0b111)
      @events << Mouse.new(mouse_action(code, button, final), button, column - 1, row - 1, modifiers)
    end

    private def mouse_action(code : Int32, button : Mouse::Button, final : Char) : Mouse::Action
      if code.bits_set?(MOUSE_WHEEL)
        Mouse::Action::Scroll
      elsif code.bits_set?(MOUSE_MOTION)
        button.none? ? Mouse::Action::Move : Mouse::Action::Drag
      else
        final == 'm' ? Mouse::Action::Release : Mouse::Action::Press
      end
    end

    private def paste(byte : UInt8) : Nil
      @bytes.write_byte(byte)
      return unless byte == PASTE_END.last

      text_size = @bytes.size - PASTE_END.size
      finish_paste(text_size) if text_size >= 0 && @bytes.to_slice[text_size..] == PASTE_END
    end

    # End the paste, keeping the first *text_size* bytes collected.
    private def finish_paste(text_size : Int32) : Nil
      text = String.new(@bytes.to_slice[0, text_size]).scrub.gsub(LINE_ENDING, "\n")
      @bytes = IO::Memory.new
      @state = State::Ground
      @events << Paste.new(text)
    end

    private def start_utf8(byte : UInt8) : Nil
      @utf8_length = utf8_length(byte)
      return character(REPLACEMENT) if @utf8_length.zero?

      @bytes.clear
      @bytes.write_byte(byte)
      @state = State::Utf8
    end

    # Bytes in the character that starts with *byte*, or 0 if none does.
    private def utf8_length(byte : UInt8) : Int32
      case byte
      when 0xc2..0xdf then 2
      when 0xe0..0xef then 3
      when 0xf0..0xf4 then 4
      else                 0
      end
    end

    # A character cut short becomes U+FFFD, and the byte that cut it starts
    # afresh.
    private def utf8(byte : UInt8) : Nil
      unless (0x80..0xbf).includes?(byte)
        character(REPLACEMENT)
        return ground(byte)
      end

      @bytes.write_byte(byte)
      return if @bytes.size < @utf8_length

      @state = State::Ground
      character(String.new(@bytes.to_slice).scrub[0])
    end

    # A control byte is Ctrl with the character 0x40 above it, apart from the
    # four that have keys of their own.
    private def control(byte : UInt8) : Nil
      case byte
      when 0x00 then key(' ', Modifiers::Ctrl)
      when 0x09 then key(Key::Name::Tab)
      when 0x0d then key(Key::Name::Enter)
      when 0x7f then key(Key::Name::Backspace)
      else           key((byte + 0x40).unsafe_chr.downcase, Modifiers::Ctrl)
      end
    end

    # A capital letter with Alt is reported as CSI u reports it: lowercase, with
    # Shift.
    private def character(char : Char) : Nil
      if @held.alt? && char.ascii_uppercase?
        key(char.downcase, Modifiers::Shift)
      else
        key(char)
      end
    end

    # Record a key press, with Alt if ESC came just before it.
    private def key(code : Char | Key::Name, modifiers : Modifiers = Modifiers::None) : Nil
      @events << Key.new(code, modifiers | @held)
      @held = Modifiers::None
    end
  end
end
