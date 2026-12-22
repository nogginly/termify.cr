module Termify::ANSI
  # The CSI u keyboard protocol, in which keys that share a byte in the older
  # encoding, such as Escape and the start of an arrow key, become distinct.
  module Keyboard
    # Turn on unambiguous keys, saving the current setting on the terminal's own
    # stack. The main and alternate screens each have a stack, so pop on the
    # screen that was pushed on. Ctrl-C then arrives as input, not as SIGINT.
    def self.push_csi_u : String
      "\e[>1u"
    end

    # Return to the setting before `push_csi_u`.
    def self.pop_csi_u : String
      "\e[<u"
    end

    # Ask for the current setting. A terminal with the protocol replies
    # `ESC [ ? <flags> u`; one without it ignores the request.
    def self.request_csi_u : String
      "\e[?u"
    end
  end
end
