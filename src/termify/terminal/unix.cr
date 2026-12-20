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

    # Temporarily switch input to raw + VT mode, yield, then restore input mode.
    # Output mode is left as-is (already set up by setup_console).
    def with_raw_input(&)
      # A memory or pipe input has no mode to change; run the block as-is
      device = input
      return yield unless device.is_a?(IO::FileDescriptor) && device.tty?

      # Save current terminal settings
      LibC.tcgetattr(device.fd, out old_termios)
      raw = old_termios

      # Disable canonical mode and echo
      raw.c_lflag &= ~(LibC::ICANON | LibC::ECHO)
      raw.c_cc[VMIN] = 1  # read at least 1 char
      raw.c_cc[VTIME] = 0 # no timeout

      LibC.tcsetattr(device.fd, LibC::TCSANOW, pointerof(raw))

      begin
        yield
      ensure
        # Always restore, even on exception
        LibC.tcsetattr(device.fd, LibC::TCSANOW, pointerof(old_termios))
      end
    end
  end
end
{% end %}
