module Termify
  class Terminal
    # Row reported when the terminal cannot be asked, or answers unintelligibly.
    DEFAULT_CURSOR_ROW = 1

    # How long a query waits for its whole reply by default.
    DEFAULT_QUERY_TIMEOUT = 1.second

    # Default upper bound on characters read for one reply. A cursor position
    # report, "ESC [ <row> ; <col> R", is far shorter than this.
    DEFAULT_READ_LIMIT = 32

    # The row field of a cursor position report.
    private CURSOR_REPORT = /\[(\d+);/

    # Columns and rows of the terminal's visible area.
    record Size, columns : Int32, rows : Int32

    # Where `#size` found its answer.
    enum SizeSource
      # Measured from the output device.
      Device
      # Read from `COLUMNS` and `LINES`.
      Environment
      # Neither was available; `DEFAULT_SIZE` was used.
      Default
    end

    # Size reported when neither the device nor the environment can say.
    DEFAULT_SIZE = Size.new(80, 24)

    # Where queries are written and replies are read. Everything built on
    # `Terminal` writes through `output` rather than reaching for `STDOUT`,
    # so a caller and its terminal cannot address different devices.
    getter input : IO
    getter output : IO

    # How long a query waits for its whole reply before giving up and using its
    # default answer. Applies only when the input is a file descriptor.
    property query_timeout : Time::Span = DEFAULT_QUERY_TIMEOUT

    # True when both ends are a terminal, and so when a query may be asked at
    # all. Overriding this is how a spec reaches the code beyond the gate.
    def interactive? : Bool
      input.tty? && output_tty?
    end

    # True when the output is a terminal, so drawing on it makes sense. Unlike
    # `interactive?`, says nothing about the input.
    def output_tty? : Bool
      output.tty?
    end

    # Return the row number of the cursor's current position.
    #
    # Asking requires a terminal on both ends: the query goes to the output and
    # the reply arrives on the input. Where either is redirected there is nobody
    # to answer, so this returns `DEFAULT_CURSOR_ROW` rather than waiting. It
    # returns the same when no reply arrives within `query_timeout`.
    def cursor_row : Int32
      query("\e[6n", 'R').try(&.match(CURSOR_REPORT)).try(&.[1].to_i?) || DEFAULT_CURSOR_ROW
    end

    # Write *request* and return the reply, up to *terminator* and not including
    # it, reading at most *limit* characters. Returns nil without writing when
    # `interactive?` is false, and nil when the whole reply has not arrived
    # within `query_timeout`. The input is in raw mode while the reply is read.
    def query(request : String, terminator : Char, limit : Int32 = DEFAULT_READ_LIMIT) : String?
      return unless interactive?

      with_raw_input do
        output << request
        output.flush
        read_reply(terminator, limit)
      end
    end

    # Restores the input's settings from before `#enter_raw_input`. Restoring
    # twice is harmless, so a signal handler and an `ensure` may both call it.
    class RawInput
      @restored = false

      def initialize(&@restore : ->)
      end

      def restore : Nil
        return if @restored
        @restored = true
        @restore.call
      end
    end

    # Run the block with the input in raw mode: no line buffering, no echo.
    # Signal keys such as Ctrl-C still raise signals. The previous settings are
    # restored afterwards, even on exception. An input that is not a terminal
    # is left alone. Returns the block's value.
    def with_raw_input(&)
      raw = enter_raw_input
      begin
        yield
      ensure
        raw.restore
      end
    end

    # Read a reply up to *terminator*, which is not included. Stops early at
    # the end of input or after *limit* characters, returning what came.
    # Returns nil when the whole reply has not arrived within `query_timeout`.
    # The input's own read timeout is restored afterwards.
    private def read_reply(terminator : Char, limit : Int32) : String?
      device = input
      timed = device.as?(IO::FileDescriptor)
      previous = timed.try(&.read_timeout)
      deadline = Time.instant + query_timeout
      begin
        String.build do |reply|
          limit.times do
            timed.try { |descriptor| descriptor.read_timeout = {deadline - Time.instant, 1.millisecond}.max }
            char = device.read_char
            break if char.nil? || char == terminator
            reply << char
          end
        end
      rescue IO::TimeoutError
        nil
      ensure
        timed.try(&.read_timeout=(previous))
      end
    end

    # Return the size of the terminal's visible area. Never raises.
    #
    # Measures the output device when it is a terminal, and otherwise falls back
    # to `COLUMNS` and `LINES`, then to `DEFAULT_SIZE`. Only the output is
    # consulted, so this answers even when the input is redirected.
    def size : Size
      measure[0]
    end

    # Return where `#size` finds its answer, for diagnostics.
    def size_source : SizeSource
      measure[1]
    end

    private def measure : {Size, SizeSource}
      if found = device_size
        {found, SizeSource::Device}
      elsif found = environment_size
        {found, SizeSource::Environment}
      else
        {DEFAULT_SIZE, SizeSource::Default}
      end
    end

    # The size the output device reports, or nil when the output is not a
    # terminal or reports nothing usable. Each platform file implements this.
    private def device_size : Size?
      nil
    end

    private def environment_size : Size?
      columns = ENV["COLUMNS"]?.try(&.to_i?)
      rows = ENV["LINES"]?.try(&.to_i?)
      return unless columns && rows
      usable_size(columns, rows)
    end

    # A `Size`, or nil unless both dimensions are positive.
    private def usable_size(columns : Int32, rows : Int32) : Size?
      Size.new(columns, rows) if columns.positive? && rows.positive?
    end

    # Returns true if the terminal is likely to support ANSI color output.
    # Does not change the console; use `#setup_console` for that.
    def color_supported? : Bool
      return false if ENV.has_key?("NO_COLOR")
      return false if ENV["TERM"]? == "dumb"
      return true if ENV.has_key?("COLORTERM")

      # Linux / macOS / BSD -- ANSI is safe by default
      true
    end

    # Returns true if the terminal advertises truecolor support.
    # Callers should fall back to 256-color or 8/16 if this returns false.
    def truecolor_supported? : Bool
      return false unless color_supported?
      ENV["COLORTERM"]?.try { |value| value == "truecolor" || value == "24bit" } || false
    end

    def initialize(@input : IO = STDIN, @output : IO = STDOUT)
    end
  end
end

# Select the platform-specific terminal at compile-time
{% if flag?(:linux) || flag?(:darwin) %}
  require "./terminal/unix.cr"
{% elsif flag?(:windows) %}
  require "./terminal/windows.cr"
{% else %}
  # Compile-time error: no Terminal implementation exists for this target.
  {% raise "Terminal unsupported; requires Linux, macOS, or Windows." %}
{% end %}
