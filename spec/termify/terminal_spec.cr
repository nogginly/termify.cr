require "../spec_helper"

# A terminal whose ends are in memory but which answers queries anyway.
private class ScriptedTerminal < Termify::Terminal
  def interactive? : Bool
    true
  end
end

# A terminal that counts how often raw input is entered and restored.
private class CountingRawTerminal < Termify::Terminal
  getter entered = 0
  getter restored = 0

  def enter_raw_input : Termify::Terminal::RawInput
    @entered += 1
    Termify::Terminal::RawInput.new { @restored += 1 }
  end
end

# A terminal whose output device reports a fixed size, or nothing.
private class MeasuredTerminal < Termify::Terminal
  def initialize(@reported : Termify::Terminal::Size?)
    super(IO::Memory.new, IO::Memory.new)
  end

  private def device_size : Termify::Terminal::Size?
    @reported
  end
end

Spectator.describe Termify::Terminal do
  describe "#size" do
    let(no_env) { {"COLUMNS" => nil, "LINES" => nil} of String => String? }

    it "prefers what the device reports over the environment" do
      with_env({"COLUMNS" => "100", "LINES" => "30"} of String => String?) do
        term = MeasuredTerminal.new(Termify::Terminal::Size.new(132, 43))
        expect({term.size, term.size_source}).to eq({Termify::Terminal::Size.new(132, 43), Termify::Terminal::SizeSource::Device})
      end
    end

    it "falls back to COLUMNS and LINES when the device reports nothing" do
      with_env({"COLUMNS" => "100", "LINES" => "30"} of String => String?) do
        term = MeasuredTerminal.new(nil)
        expect({term.size, term.size_source}).to eq({Termify::Terminal::Size.new(100, 30), Termify::Terminal::SizeSource::Environment})
      end
    end

    it "falls back to the default when neither can say" do
      with_env(no_env) do
        term = MeasuredTerminal.new(nil)
        expect({term.size, term.size_source}).to eq({Termify::Terminal::DEFAULT_SIZE, Termify::Terminal::SizeSource::Default})
      end
    end

    it "ignores the environment unless both values are positive numbers" do
      [{"COLUMNS" => "100", "LINES" => nil}, {"COLUMNS" => "wide", "LINES" => "30"},
       {"COLUMNS" => "0", "LINES" => "30"}, {"COLUMNS" => "100", "LINES" => "-1"}].each do |vars|
        with_env(vars.transform_values(&.as(String?))) do
          expect(MeasuredTerminal.new(nil).size_source).to eq(Termify::Terminal::SizeSource::Default)
        end
      end
    end

    it "does not measure an output that is not a terminal" do
      with_env(no_env) do
        term = Termify::Terminal.new(IO::Memory.new, IO::Memory.new)
        expect(term.size_source).to eq(Termify::Terminal::SizeSource::Default)
      end
    end

    it "writes nothing to the output" do
      written = IO::Memory.new
      Termify::Terminal.new(IO::Memory.new, written).size
      expect(written.to_s).to be_empty
    end
  end

  describe ".color_supported?" do
    context "when NO_COLOR is set" do
      it "returns false" do
        with_env({"NO_COLOR" => ""}) do
          expect(Termify.terminal.color_supported?).to be_false
        end
      end
    end

    context "when TERM=dumb" do
      it "returns false" do
        with_env({"TERM" => "dumb"}) do
          expect(Termify.terminal.color_supported?).to be_false
        end
      end
    end

    context "when COLORTERM is set" do
      it "returns true" do
        with_env({"COLORTERM" => "truecolor"}) do
          expect(Termify.terminal.color_supported?).to be_true
        end
      end
    end

    context "when no suppressing env vars are set" do
      it "returns true by default" do
        with_env({"NO_COLOR" => nil, "TERM" => nil, "COLORTERM" => nil}) do
          expect(Termify.terminal.color_supported?).to be_true
        end
      end
    end
  end

  describe "#interactive?" do
    it "is false when the ends are not a terminal" do
      term = Termify::Terminal.new(IO::Memory.new, IO::Memory.new)
      expect(term.interactive?).to be_false
    end
  end

  describe "#query" do
    it "returns nil without writing when the terminal is not interactive" do
      written = IO::Memory.new
      term = Termify::Terminal.new(IO::Memory.new("reply;"), written)
      expect({term.query("ask", ';'), written.to_s}).to eq({nil, ""})
    end

    it "writes the request and returns the reply up to the terminator" do
      written = IO::Memory.new
      term = ScriptedTerminal.new(IO::Memory.new("\e[?62;22c rest"), written)
      expect({term.query("\e[c", 'c'), written.to_s}).to eq({"\e[?62;22", "\e[c"})
    end

    it "reads no more than the limit given" do
      input = IO::Memory.new("x" * 50 + "c")
      term = ScriptedTerminal.new(input, IO::Memory.new)
      expect({term.query("ask", 'c', 40), input.pos}).to eq({"x" * 40, 40})
    end
  end

  describe "#duplicate_input" do
    it "reads what follows a reply, and leaves the input open when closed" do
      reader, writer = IO.pipe
      writer.print "\e[12;1Rnext"
      term = ScriptedTerminal.new(reader, IO::Memory.new)
      row = term.cursor_row

      copy = term.duplicate_input
      bytes = Bytes.new(16)
      count = copy.read(bytes)
      copy.close
      writer.print "z"
      expect({row, String.new(bytes[0, count]), reader.read_char}).to eq({12, "next", 'z'})
    ensure
      reader.try(&.close)
      writer.try(&.close)
    end

    it "is the input itself when that is not a file descriptor" do
      input = IO::Memory.new
      expect(Termify::Terminal.new(input, IO::Memory.new).duplicate_input).to be(input)
    end
  end

  describe "#with_raw_input" do
    it "returns the block's value and restores raw input once" do
      term = CountingRawTerminal.new(IO::Memory.new, IO::Memory.new)
      expect({term.with_raw_input { 42 }, term.entered, term.restored}).to eq({42, 1, 1})
    end

    it "restores raw input when the block raises" do
      term = CountingRawTerminal.new(IO::Memory.new, IO::Memory.new)
      expect { term.with_raw_input { raise "boom" } }.to raise_error(Exception, "boom")
      expect(term.restored).to eq(1)
    end
  end

  describe Termify::Terminal::RawInput do
    it "restores only once, however often it is asked" do
      count = 0
      raw = Termify::Terminal::RawInput.new { count += 1 }
      2.times { raw.restore }
      expect(count).to eq(1)
    end
  end

  describe "#cursor_row" do
    context "when the ends are not a terminal" do
      it "returns the default row without asking" do
        written = IO::Memory.new
        term = Termify::Terminal.new(IO::Memory.new("\e[12;1R"), written)

        expect(term.cursor_row).to eq(Termify::Terminal::DEFAULT_CURSOR_ROW)
        expect(written.to_s).to be_empty
      end
    end

    context "when the terminal answers" do
      it "writes the query and reports the row" do
        written = IO::Memory.new
        term = ScriptedTerminal.new(IO::Memory.new("\e[12;40R"), written)

        expect(term.cursor_row).to eq(12)
        expect(written.to_s).to eq("\e[6n")
      end

      it "reports a row of more than one digit" do
        term = ScriptedTerminal.new(IO::Memory.new("\e[137;2R"), IO::Memory.new)
        expect(term.cursor_row).to eq(137)
      end
    end

    context "when the terminal answers badly" do
      it "returns the default row for a reply with no row field" do
        term = ScriptedTerminal.new(IO::Memory.new("\e[R"), IO::Memory.new)
        expect(term.cursor_row).to eq(Termify::Terminal::DEFAULT_CURSOR_ROW)
      end

      it "returns the default row when the input ends first" do
        term = ScriptedTerminal.new(IO::Memory.new(""), IO::Memory.new)
        expect(term.cursor_row).to eq(Termify::Terminal::DEFAULT_CURSOR_ROW)
      end

      it "stops reading at the limit rather than consuming everything" do
        input = IO::Memory.new("x" * 100 + "\e[12;1R")
        term = ScriptedTerminal.new(input, IO::Memory.new)

        expect(term.cursor_row).to eq(Termify::Terminal::DEFAULT_CURSOR_ROW)
        expect(input.pos).to eq(32)
      end
    end

    context "when the terminal does not answer in time" do
      it "gives up after the query timeout and returns the default row" do
        reader, writer = IO.pipe
        term = ScriptedTerminal.new(reader, IO::Memory.new)
        term.query_timeout = 50.milliseconds

        started = Time.instant
        row = term.cursor_row
        expect({row, Time.instant - started < 1.second}).to eq({Termify::Terminal::DEFAULT_CURSOR_ROW, true})
      ensure
        reader.try(&.close)
        writer.try(&.close)
      end

      it "returns the default row for a reply cut off by the timeout" do
        reader, writer = IO.pipe
        writer.print "\e[12;"
        term = ScriptedTerminal.new(reader, IO::Memory.new)
        term.query_timeout = 50.milliseconds

        expect(term.cursor_row).to eq(Termify::Terminal::DEFAULT_CURSOR_ROW)
      ensure
        reader.try(&.close)
        writer.try(&.close)
      end

      it "restores the input's own read timeout and buffering" do
        reader, writer = IO.pipe
        reader.read_timeout = 5.seconds
        term = ScriptedTerminal.new(reader, IO::Memory.new)
        term.query_timeout = 50.milliseconds

        term.cursor_row
        expect({reader.read_timeout, reader.read_buffering?}).to eq({5.seconds, true})
      ensure
        reader.try(&.close)
        writer.try(&.close)
      end
    end
  end

  describe ".truecolor_supported?" do
    context "when COLORTERM=truecolor" do
      it "returns true" do
        with_env({"COLORTERM" => "truecolor"}) do
          expect(Termify.terminal.truecolor_supported?).to be_true
        end
      end
    end

    context "when COLORTERM=24bit" do
      it "returns true" do
        with_env({"COLORTERM" => "24bit"}) do
          expect(Termify.terminal.truecolor_supported?).to be_true
        end
      end
    end

    context "when COLORTERM is absent" do
      it "returns false" do
        with_env({"COLORTERM" => nil}) do
          expect(Termify.terminal.truecolor_supported?).to be_false
        end
      end
    end

    context "when color is not supported (NO_COLOR set)" do
      it "returns false even if COLORTERM is set" do
        with_env({"NO_COLOR" => "", "COLORTERM" => "truecolor"}) do
          expect(Termify.terminal.truecolor_supported?).to be_false
        end
      end
    end
  end
end

# Minimal ENV helper — saves/restores vars around a block.
private def with_env(vars : Hash(String, String?), &)
  saved = {} of String => String?
  begin
    vars.each do |key, val|
      saved[key] = ENV[key]?
      if val
        ENV[key] = val
      else
        ENV.delete(key)
      end
    end
    yield
  ensure
    saved.each do |key, val|
      if val
        ENV[key] = val
      else
        ENV.delete(key)
      end
    end
  end
end
