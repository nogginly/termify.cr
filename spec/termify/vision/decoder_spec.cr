require "../../spec_helper"
require "../../../src/termify/vision"

private alias Decoder = Termify::Vision::Decoder
private alias Event = Termify::Vision::Event
private alias Key = Termify::Vision::Key
private alias Modifiers = Termify::Vision::Modifiers
private alias Mouse = Termify::Vision::Mouse
private alias Paste = Termify::Vision::Paste

# Every event from feeding *chunks* to one decoder, in order.
private def decode(*chunks : String) : Array(Event)
  decoder = Decoder.new
  events = [] of Event
  chunks.each { |chunk| events.concat(decoder.feed(chunk.to_slice)) }
  events
end

private def decode_bytes(*bytes : Int32) : Array(Event)
  Decoder.new.feed(Slice.new(bytes.size) { |index| bytes[index].to_u8 })
end

private def key(code : Char | Key::Name, modifiers : Modifiers = Modifiers::None) : Key
  Key.new(code, modifiers)
end

private def keys(*codes : Char | Key::Name) : Array(Key)
  codes.map { |code| key(code) }.to_a
end

private NOTHING = [] of Event

private ALT        = Modifiers::Alt
private CTRL       = Modifiers::Ctrl
private SHIFT      = Modifiers::Shift
private ALT_SHIFT  = Modifiers::Alt | Modifiers::Shift
private CTRL_SHIFT = Modifiers::Ctrl | Modifiers::Shift

Spectator.describe Termify::Vision::Decoder do
  describe "characters" do
    it "decodes one key per character, capitals without a modifier" do
      expect(decode("aA 漢😀")).to eq(keys('a', 'A', ' ', '漢', '😀'))
    end

    it "finishes a character split between reads" do
      decoder = Decoder.new
      first = decoder.feed("漢".to_slice[0, 2])
      expect({first, decoder.ambiguous?, decoder.feed("漢".to_slice[2, 1])})
        .to eq({NOTHING, false, keys('漢')})
    end

    it "replaces a character cut short, keeping the byte that cut it" do
      expect(decode_bytes(0xe6, 0x61)).to eq(keys('\u{FFFD}', 'a'))
    end

    it "replaces bytes that cannot start a character" do
      expect(decode_bytes(0x80, 0xff, 0x61)).to eq(keys('\u{FFFD}', '\u{FFFD}', 'a'))
    end
  end

  describe "control bytes" do
    it "names the keys that have names" do
      expect(decode("\t\r\u007f")).to eq(keys(Key::Name::Tab, Key::Name::Enter, Key::Name::Backspace))
    end

    it "decodes the rest as Ctrl and a character" do
      expect(decode("\u0000\u0001\n\u0003\u001a\u001c"))
        .to eq([key(' ', CTRL), key('a', CTRL), key('j', CTRL), key('c', CTRL), key('z', CTRL), key('\\', CTRL)])
    end
  end

  describe "named keys" do
    it "decodes arrows, Home and End in both encodings" do
      names = keys(Key::Name::Up, Key::Name::Down, Key::Name::Right, Key::Name::Left, Key::Name::Home, Key::Name::End)
      expect({decode("\e[A\e[B\e[C\e[D\e[H\e[F"), decode("\eOA\eOB\eOC\eOD\eOH\eOF")}).to eq({names, names})
    end

    it "decodes the numbered keys" do
      expect(decode("\e[2~\e[3~\e[5~\e[6~\e[1~\e[4~"))
        .to eq(keys(Key::Name::Insert, Key::Name::Delete, Key::Name::PageUp, Key::Name::PageDown, Key::Name::Home, Key::Name::End))
    end

    it "decodes F1 to F12" do
      expect(decode("\eOP\eOQ\eOR\eOS\e[15~\e[17~\e[18~\e[19~\e[20~\e[21~\e[23~\e[24~"))
        .to eq(keys(Key::Name::F1, Key::Name::F2, Key::Name::F3, Key::Name::F4, Key::Name::F5, Key::Name::F6,
          Key::Name::F7, Key::Name::F8, Key::Name::F9, Key::Name::F10, Key::Name::F11, Key::Name::F12))
    end

    it "decodes the Linux console's F1 to F5" do
      expect(decode("\e[[A\e[[B\e[[C\e[[D\e[[E"))
        .to eq(keys(Key::Name::F1, Key::Name::F2, Key::Name::F3, Key::Name::F4, Key::Name::F5))
    end

    it "decodes modifiers, ignoring Num Lock" do
      expect(decode("\e[1;5D\e[3;2~\e[1;6P\e[Z\e[1;133D"))
        .to eq([key(Key::Name::Left, CTRL), key(Key::Name::Delete, SHIFT), key(Key::Name::F1, CTRL_SHIFT),
                key(Key::Name::Tab, SHIFT), key(Key::Name::Left, CTRL)])
    end

    it "decodes a sequence split at any point" do
      sequence = "\e[1;5D"
      splits = (1...sequence.size).map { |index| decode(sequence[0, index], sequence[index..]) }
      expect(splits).to eq(Array.new(sequence.size - 1) { [key(Key::Name::Left, CTRL)] })
    end
  end

  describe "Alt" do
    it "is ESC before a key" do
      expect(decode("\ex\eX\e\r\e\u0001\eé"))
        .to eq([key('x', ALT), key('x', ALT_SHIFT), key(Key::Name::Enter, ALT), key('a', ALT | CTRL), key('é', ALT)])
    end

    it "does not carry over to the next key" do
      expect(decode("\exy")).to eq([key('x', ALT), key('y')])
    end
  end

  describe "CSI u" do
    it "decodes characters with modifiers" do
      expect(decode("\e[99;5u\e[97;6u\e[97;4u"))
        .to eq([key('c', CTRL), key('a', CTRL_SHIFT), key('a', ALT_SHIFT)])
    end

    it "decodes the keys that share a byte in the older encoding" do
      expect(decode("\e[27u\e[105;5u\e[13;5u\e[127;3u"))
        .to eq([key(Key::Name::Escape), key('i', CTRL), key(Key::Name::Enter, CTRL), key(Key::Name::Backspace, ALT)])
    end

    it "decodes keypad keys as their ordinary equivalents" do
      expect(decode("\e[57400u\e[57414u\e[57419u")).to eq(keys('1', Key::Name::Enter, Key::Name::Up))
    end

    it "drops keys with no equivalent" do
      expect(decode("\e[57358u\e[57428ua")).to eq(keys('a'))
    end
  end

  describe "a lone Escape" do
    it "is ambiguous until resolved" do
      decoder = Decoder.new
      before = {decoder.feed("\e".to_slice), decoder.ambiguous?}
      expect({before, decoder.resolve, decoder.ambiguous?})
        .to eq({ { NOTHING, true }, keys(Key::Name::Escape), false })
    end

    it "is one key for each ESC but the last, which may begin a sequence" do
      expect(decode("\e\e[A")).to eq(keys(Key::Name::Escape, Key::Name::Up))
    end

    it "resolves ESC [ and ESC O as Alt and a character" do
      resolved = {"\e[", "\eO"}.map do |bytes|
        decoder = Decoder.new
        decoder.feed(bytes.to_slice)
        decoder.resolve
      end
      expect(resolved).to eq({[key('[', ALT)], [key('o', ALT_SHIFT)]})
    end

    it "leaves a sequence that has parameters waiting for its end" do
      decoder = Decoder.new
      decoder.feed("\e[1;5".to_slice)
      expect({decoder.ambiguous?, decoder.resolve, decoder.feed("D".to_slice)})
        .to eq({false, NOTHING, [key(Key::Name::Left, CTRL)]})
    end
  end

  describe "the mouse" do
    it "decodes press, drag and release, counting from 0" do
      expect(decode("\e[<0;1;1M\e[<32;5;2M\e[<0;5;2m")).to eq([
        Mouse.new(Mouse::Action::Press, Mouse::Button::Left, 0, 0),
        Mouse.new(Mouse::Action::Drag, Mouse::Button::Left, 4, 1),
        Mouse.new(Mouse::Action::Release, Mouse::Button::Left, 4, 1),
      ])
    end

    it "decodes movement with no button, and the wheel" do
      expect(decode("\e[<35;3;4M\e[<64;3;4M\e[<65;3;4M")).to eq([
        Mouse.new(Mouse::Action::Move, Mouse::Button::None, 2, 3),
        Mouse.new(Mouse::Action::Scroll, Mouse::Button::WheelUp, 2, 3),
        Mouse.new(Mouse::Action::Scroll, Mouse::Button::WheelDown, 2, 3),
      ])
    end

    it "decodes modifiers" do
      expect(decode("\e[<18;1;1M\e[<12;1;1M")).to eq([
        Mouse.new(Mouse::Action::Press, Mouse::Button::Right, 0, 0, CTRL),
        Mouse.new(Mouse::Action::Press, Mouse::Button::Left, 0, 0, ALT_SHIFT),
      ])
    end

    it "drops an incomplete report" do
      expect(decode("\e[<0;5Ma")).to eq(keys('a'))
    end
  end

  describe "paste" do
    it "is one event, with every line ending as a newline" do
      expect(decode("\e[200~one\rtwo\r\nthree\nfour\e[201~x"))
        .to eq([Paste.new("one\ntwo\nthree\nfour"), key('x')])
    end

    it "keeps sequences inside the text" do
      expect(decode("\e[200~a\e[A~b\e[201~")).to eq([Paste.new("a\e[A~b")])
    end

    it "finds an end marker split between reads" do
      expect(decode("\e[200~漢\e[20", "1~")).to eq([Paste.new("漢")])
    end

    it "may be empty" do
      expect(decode("\e[200~\e[201~")).to eq([Paste.new("")])
    end

    it "ends when resolved, if its end marker never comes" do
      decoder = Decoder.new
      before = {decoder.feed("\e[200~lost".to_slice), decoder.pasting?}
      expect({before, decoder.resolve, decoder.pasting?, decoder.feed("a".to_slice)})
        .to eq({ { NOTHING, true }, [Paste.new("lost")], false, keys('a') })
    end
  end

  describe "sequences that are not input" do
    it "drops late replies to queries" do
      expect(decode("\e[?62;22c\e[12;1R\e[?2026;2$y\e[?1ua")).to eq(keys('a'))
    end

    it "drops unknown sequences and a stray end of paste" do
      expect(decode("\e[I\e[99~\eOz\e[201~\e[5:3xa")).to eq(keys('a'))
    end

    it "drops a sequence cut short, keeping what cut it" do
      expect(decode("\e[1;\e[A\e[1\ra")).to eq(keys(Key::Name::Up, Key::Name::Enter, 'a'))
    end
  end
end
