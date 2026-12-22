module Termify::ANSI
  module Screen
    def self.switch_to_alternate : String
      "\e[?1049h"
    end

    def self.switch_to_default : String
      "\e[?1049l"
    end

    # Confine scrolling to rows top..bottom inclusive, indexed from 1.
    # Output outside the region no longer scrolls the screen.
    def self.scroll_region(top : Int32, bottom : Int32) : String
      "\e[#{top};#{bottom}r"
    end

    # Restore scrolling to the whole screen.
    def self.reset_scroll_region : String
      "\e[r"
    end

    # Hold drawing until `end_synchronized_update`, so a frame appears whole
    # (DEC private mode 2026). Terminals without it ignore the sequence.
    def self.begin_synchronized_update : String
      "\e[?2026h"
    end

    def self.end_synchronized_update : String
      "\e[?2026l"
    end

    # Ask whether mode 2026 is supported (DECRQM). A terminal that knows the
    # request replies `ESC [ ? 2026 ; <state> $ y`; one that does not, ignores it.
    def self.request_synchronized_update_mode : String
      "\e[?2026$p"
    end
  end
end
