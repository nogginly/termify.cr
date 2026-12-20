{% if flag?(:windows) %}
  lib WinCon
    # Console mode (VT processing, raw input)
    fun GetConsoleMode(hConsoleHandle : Void*, lpMode : UInt32*) : Int32
    fun SetConsoleMode(hConsoleHandle : Void*, dwMode : UInt32) : Int32

    # Flush input queue (so \e[6n response isn't mixed with queued input)
    fun FlushConsoleInputBuffer(hConsoleInput : Void*) : Int32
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

      # Temporarily switch input to raw + VT mode, yield, then restore input mode.
      # Output mode is left as-is (already set up by setup_console).
      def with_raw_input(&)
        # A memory or pipe input has no console mode to change; run the block as-is
        handle = console_handle(input)
        return yield unless handle

        WinCon.GetConsoleMode(handle, out old_mode)
        raw_in = ENABLE_VIRTUAL_TERMINAL_INPUT # no line buffering, no echo, VT responses pass through
        WinCon.SetConsoleMode(handle, raw_in)
        WinCon.FlushConsoleInputBuffer(handle)
        begin
          yield
        ensure
          WinCon.SetConsoleMode(handle, old_mode)
        end
      end

      def color_supported? : Bool
        # Windows Terminal sets WT_SESSION
        ENV.has_key?("WT_SESSION") || previous_def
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
