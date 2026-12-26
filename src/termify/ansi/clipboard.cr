require "base64"

module Termify::ANSI
  # The clipboard, through OSC 52.
  module Clipboard
    # Ask the terminal to put *text* on the clipboard of whoever is looking at it.
    # A terminal that does not have this, or does not allow it, ignores it, and
    # nothing tells the two apart.
    def self.copy(text : String) : String
      "\e]52;c;#{Base64.strict_encode(text)}\a"
    end
  end
end
