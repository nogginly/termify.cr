module Termify::Vision
  # What the terminal was found to support when a session opened.
  struct Capabilities
    # Characters read for the negotiation reply: a mode report and a device
    # attributes reply, which on some terminals is longer than 32 characters.
    private REPLY_LIMIT = 96

    # A mode report for mode 2026, capturing its state.
    private SYNCHRONIZED_REPORT = /\[\?2026;(\d)\$y/

    # States of a mode report that mean the mode is supported: set, reset, or
    # permanently set. 0 is "not recognised" and 4 is "permanently reset".
    private SUPPORTED_STATES = {"1", "2", "3"}

    # Frames may be wrapped in DEC mode 2026, so the terminal shows each whole.
    getter? synchronized_output : Bool

    # Colours may be sent as RGB. When false, RGB is reduced to 256 colours.
    getter? truecolor : Bool

    def initialize(@synchronized_output : Bool = false, @truecolor : Bool = false)
    end

    # Ask *terminal* what it supports. Truecolor comes from the environment.
    # Synchronized output is queried, followed by a device attributes request
    # that every terminal answers: if that reply comes with no mode report
    # before it, the mode is unsupported, with no wait for a timeout. A
    # terminal that cannot be asked, or does not answer, supports nothing.
    def self.negotiate(terminal : Terminal) : Capabilities
      request = ANSI::Screen.request_synchronized_update_mode + ANSI::DEVICE_ATTRIBUTES_REQUEST
      reply = terminal.query(request, 'c', REPLY_LIMIT)
      new(synchronized_output: reply ? synchronized?(reply) : false, truecolor: terminal.truecolor_supported?)
    end

    private def self.synchronized?(reply : String) : Bool
      state = reply.match(SYNCHRONIZED_REPORT).try(&.[1])
      state ? SUPPORTED_STATES.includes?(state) : false
    end
  end
end
