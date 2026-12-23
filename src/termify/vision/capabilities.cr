module Termify::Vision
  # What the terminal was found to support when a session opened.
  struct Capabilities
    # Bytes read for the negotiation reply: a mode report, a keyboard report and
    # a device attributes reply, which alone can be longer than 32 bytes.
    private REPLY_LIMIT = 96

    # A mode report for mode 2026, capturing its state.
    private SYNCHRONIZED_REPORT = /\[\?2026;(\d)\$y/

    # A report of the CSI u keyboard setting.
    private CSI_U_REPORT = /\[\?\d+u/

    # States of a mode report that mean the mode is supported: set, reset, or
    # permanently set. 0 is "not recognised" and 4 is "permanently reset".
    private SUPPORTED_STATES = {"1", "2", "3"}

    # Frames may be wrapped in DEC mode 2026, so the terminal shows each whole.
    getter? synchronized_output : Bool

    # Colours may be sent as RGB. When false, RGB is reduced to 256 colours.
    getter? truecolor : Bool

    # Keys may be sent unambiguously, with the CSI u protocol.
    getter? csi_u : Bool

    def initialize(@synchronized_output : Bool = false, @truecolor : Bool = false, @csi_u : Bool = false)
    end

    # Ask *terminal* what it supports. Truecolor comes from the environment.
    # Synchronized output and CSI u are queried together, followed by a device
    # attributes request that every terminal answers: whatever has not been
    # reported before that reply is unsupported, with no wait for a timeout. A
    # terminal that cannot be asked, or does not answer, supports neither.
    def self.negotiate(terminal : Terminal) : Capabilities
      features = ANSI::Screen.request_synchronized_update_mode + ANSI::Keyboard.request_csi_u
      reply = terminal.query(features + ANSI::DEVICE_ATTRIBUTES_REQUEST, 'c', REPLY_LIMIT) || ""
      new(
        synchronized_output: synchronized?(reply),
        truecolor: terminal.truecolor_supported?,
        csi_u: reply.matches?(CSI_U_REPORT)
      )
    end

    private def self.synchronized?(reply : String) : Bool
      state = reply.match(SYNCHRONIZED_REPORT).try(&.[1])
      state ? SUPPORTED_STATES.includes?(state) : false
    end
  end
end
