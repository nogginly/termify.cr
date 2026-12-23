module Termify::Vision
  # :nodoc:
  # Reads a terminal's input on a fiber of its own and queues what it decodes.
  #
  # It reads a duplicate of the input. A fiber blocked reading the input itself
  # could not be stopped, and would take whatever was typed after the session.
  # Closing the duplicate ends the read and leaves the input open.
  class InputReader
    # How long a paste may pause before it is taken to have ended.
    PASTE_TIMEOUT = 1.second

    private BUFFER_SIZE = 4096

    # How long after ESC to wait for the rest of a sequence.
    property escape_timeout : Time::Span = 50.milliseconds

    @input : IO? = nil
    @decoder = Decoder.new

    def initialize(@terminal : Terminal, @queue : EventQueue)
    end

    # Start reading. Each event is shown to *intercept* first, on the reader's
    # fiber, and queued unless that returns true.
    def start(&intercept : Event -> Bool) : Nil
      input = @terminal.duplicate_input
      @input = input
      spawn(name: "termify-input") { run(input, intercept) }
    end

    # Stop reading. Does nothing when not started. An input that could not be
    # duplicated is left open, and its reader ends with it.
    def stop : Nil
      input = @input
      return unless input
      @input = nil
      input.close unless input.same?(@terminal.input)
    rescue IO::Error
      # Already unusable; giving the terminal back must go on.
    end

    private def run(input : IO, intercept : Event -> Bool) : Nil
      buffer = Bytes.new(BUFFER_SIZE)
      loop do
        count = read(input, buffer)
        events = count && count > 0 ? @decoder.feed(buffer[0, count]) : @decoder.resolve
        events.each { |event| @queue.push(event) unless intercept.call(event) }
        break if count == 0
      end
    rescue IO::Error
      # Closed by `#stop`, or the terminal is gone.
    ensure
      @queue.finish
    end

    # Bytes read, 0 at the end of the input, or nil when the decoder has waited
    # long enough for the rest of something.
    private def read(input : IO, buffer : Bytes) : Int32?
      input.read_timeout = patience if input.is_a?(IO::FileDescriptor)
      input.read(buffer)
    rescue IO::TimeoutError
      nil
    end

    private def patience : Time::Span?
      if @decoder.ambiguous?
        escape_timeout
      elsif @decoder.pasting?
        PASTE_TIMEOUT
      end
    end
  end
end
