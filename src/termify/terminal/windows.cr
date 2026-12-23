{% if flag?(:windows) %}
  lib WinCon
    # Console mode (VT processing, raw input)
    fun GetConsoleMode(hConsoleHandle : Void*, lpMode : UInt32*) : Int32
    fun SetConsoleMode(hConsoleHandle : Void*, dwMode : UInt32) : Int32

    # Flush input queue (so \e[6n response isn't mixed with queued input)
    fun FlushConsoleInputBuffer(hConsoleInput : Void*) : Int32

    # Console size; the visible window is `srWindow`, inclusive on both ends
    struct Coord
      x : Int16
      y : Int16
    end

    struct SmallRect
      left : Int16
      top : Int16
      right : Int16
      bottom : Int16
    end

    struct ConsoleScreenBufferInfo
      size : Coord
      cursor_position : Coord
      attributes : UInt16
      window : SmallRect
      maximum_window_size : Coord
    end

    fun GetConsoleScreenBufferInfo(hConsoleOutput : Void*, lpConsoleScreenBufferInfo : ConsoleScreenBufferInfo*) : Int32
  end

  module Termify
    # Add Windows characteristics
    class Terminal
      # Console mode flags
      private ENABLE_VIRTUAL_TERMINAL_PROCESSING = 0x0004_u32 # output: enable ANSI escapes
      private ENABLE_PROCESSED_OUTPUT            = 0x0001_u32 # output: required companion flag
      private ENABLE_LINE_INPUT                  = 0x0002_u32 # input: line-buffered (canonical)
      private ENABLE_ECHO_INPUT                  = 0x0004_u32 # input: echo keystrokes
      private ENABLE_VIRTUAL_TERMINAL_INPUT      = 0x0200_u32 # input: receive VT sequences (e.g. \e[6n response)

      # Output mode saved by `#setup_console`, for `#restore_console`
      @orig_out_mode : UInt32? = nil

      # Enable ANSI escape processing on the output console. Does nothing when
      # the output is not a console.
      def setup_console
        handle = console_handle(output)
        return unless handle

        WinCon.GetConsoleMode(handle, out mode)
        @orig_out_mode = mode
        WinCon.SetConsoleMode(handle, ENABLE_PROCESSED_OUTPUT | ENABLE_VIRTUAL_TERMINAL_PROCESSING)
      end

      # Restore the output console mode saved by `#setup_console`, if any.
      def restore_console
        handle = console_handle(output)
        mode = @orig_out_mode
        return unless handle && mode

        WinCon.SetConsoleMode(handle, mode)
        @orig_out_mode = nil
      end

      # Put the input in raw mode and return the `RawInput` that undoes it. An
      # input that is not a console is left alone. Output mode is left as-is
      # (already set up by setup_console). Signal keys arrive as input whether or
      # not *all_keys* is true.
      def enter_raw_input(all_keys : Bool = false) : RawInput
        # A memory or pipe input has no console mode to change
        handle = console_handle(input)
        return RawInput.new { } unless handle

        WinCon.GetConsoleMode(handle, out old_mode)
        raw_in = ENABLE_VIRTUAL_TERMINAL_INPUT # no line buffering, no echo, VT responses pass through
        WinCon.SetConsoleMode(handle, raw_in)
        WinCon.FlushConsoleInputBuffer(handle)
        RawInput.new { WinCon.SetConsoleMode(handle, old_mode) }
      end

      def color_supported? : Bool
        # Windows Terminal sets WT_SESSION
        ENV.has_key?("WT_SESSION") || previous_def
      end

      private def device_size : Size?
        handle = console_handle(output)
        return nil unless handle
        return nil if WinCon.GetConsoleScreenBufferInfo(handle, out info) == 0

        window = info.window
        usable_size(window.right.to_i32 - window.left + 1, window.bottom.to_i32 - window.top + 1)
      end

      # The console handle behind *io*, or nil when *io* is not a console.
      # Always derived from the IO this terminal was given, never from the
      # process's standard handles, so a terminal addresses its own device.
      private def console_handle(io : IO) : Void*?
        return nil unless io.is_a?(IO::FileDescriptor) && io.tty?
        Pointer(Void).new(io.fd)
      end
    end
  end
{% end %}
