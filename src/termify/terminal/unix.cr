{% if flag?(:linux) || flag?(:darwin) %}
require "lib_c"

lib LibTermifyTTY
  # Window size as reported by the TIOCGWINSZ ioctl
  struct Winsize
    ws_row : UInt16
    ws_col : UInt16
    ws_xpixel : UInt16
    ws_ypixel : UInt16
  end

  {% if flag?(:linux) %}
    TIOCGWINSZ = 0x5413_u64
  {% elsif flag?(:darwin) %}
    TIOCGWINSZ = 0x40087468_u64
  {% end %}

  fun ioctl(fd : Int32, request : UInt64, ...) : Int32
  fun dup(fd : Int32) : Int32
end

module Termify
  # Add UNIX characteristics
  class Terminal
    {% if flag?(:linux) %}
      VMIN  = 6
      VTIME = 5
    {% elsif flag?(:darwin) %}
      VMIN  = 16
      VTIME = 17
    {% end %}

    private def device_size : Size?
      device = output
      return nil unless device.is_a?(IO::FileDescriptor) && device.tty?

      winsize = uninitialized LibTermifyTTY::Winsize
      return nil if LibTermifyTTY.ioctl(device.fd, LibTermifyTTY::TIOCGWINSZ, pointerof(winsize)) < 0
      usable_size(winsize.ws_col.to_i32, winsize.ws_row.to_i32)
    end

    # Setup console terminal mode; does nothing on *nix platforms
    # but is needed for Windows
    def setup_console; end

    # Restore console (after setup); does nothing on *nix platforms
    # but is needed for Windows
    def restore_console; end

    # Put the input in raw mode and return the `RawInput` that undoes it. An
    # input that is not a terminal is left alone.
    #
    # Signal keys still raise signals unless *all_keys* is true. Then Ctrl-C,
    # Ctrl-Z, Ctrl-S and the like arrive as input, and Enter arrives as a
    # carriage return, distinct from Ctrl-J.
    def enter_raw_input(all_keys : Bool = false) : RawInput
      # A memory or pipe input has no mode to change
      device = input
      return RawInput.new { } unless device.is_a?(IO::FileDescriptor) && device.tty?

      fd = device.fd
      LibC.tcgetattr(fd, out saved)
      raw = saved

      # Disable canonical mode and echo; signal keys still raise signals
      raw.c_lflag &= ~(LibC::ICANON | LibC::ECHO)
      if all_keys
        raw.c_lflag &= ~(LibC::ISIG | LibC::IEXTEN)
        raw.c_iflag &= ~(LibC::IXON | LibC::ICRNL)
      end
      raw.c_cc[VMIN] = 1  # read at least 1 char
      raw.c_cc[VTIME] = 0 # no timeout; replies are bounded by read_timeout

      LibC.tcsetattr(fd, LibC::TCSANOW, pointerof(raw))
      RawInput.new do
        restored = saved
        LibC.tcsetattr(fd, LibC::TCSANOW, pointerof(restored))
      end
    end

    def duplicate_input : IO
      device = input
      return device unless device.is_a?(IO::FileDescriptor)

      fd = LibTermifyTTY.dup(device.fd)
      raise IO::Error.from_errno("Could not duplicate the input") if fd < 0
      IO::FileDescriptor.new(fd).tap(&.close_on_exec=(true))
    end

    # Signalling the whole group matters when a program such as `crystal run`
    # started this one: the shell watches that program, and takes the terminal
    # back only when it stops too.
    def suspend_process : Nil
      handler = Signal::TSTP.trap_handler?
      Signal::TSTP.reset
      Process.signal(Signal::TSTP, 0)
    ensure
      handler.try { |previous| Signal::TSTP.trap(&previous) }
    end

    def interrupt_process : Bool
      Process.signal(Signal::INT, 0)
      true
    end
  end
end
{% end %}
