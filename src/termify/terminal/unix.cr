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

    # Put the input in raw mode and return the `RawInput` that undoes it. An
    # input that is not a terminal is left alone.
    def enter_raw_input : RawInput
      # A memory or pipe input has no mode to change
      device = input
      return RawInput.new { } unless device.is_a?(IO::FileDescriptor) && device.tty?

      fd = device.fd
      LibC.tcgetattr(fd, out saved)
      raw = saved

      # Disable canonical mode and echo; signal keys still raise signals
      raw.c_lflag &= ~(LibC::ICANON | LibC::ECHO)
      raw.c_cc[VMIN] = 1  # read at least 1 char
      raw.c_cc[VTIME] = 0 # no timeout; replies are bounded by read_timeout

      LibC.tcsetattr(fd, LibC::TCSANOW, pointerof(raw))
      RawInput.new do
        restored = saved
        LibC.tcsetattr(fd, LibC::TCSANOW, pointerof(restored))
      end
    end
  end
end
{% end %}
