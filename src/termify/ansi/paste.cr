module Termify::ANSI
  # Bracketed paste (DEC private mode 2004): the terminal wraps pasted text in
  # `ESC [ 200 ~` and `ESC [ 201 ~`, so it can be told apart from typing.
  module Paste
    def self.enable : String
      "\e[?2004h"
    end

    def self.disable : String
      "\e[?2004l"
    end
  end
end
