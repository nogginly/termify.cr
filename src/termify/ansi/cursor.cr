module Termify::ANSI
  module Cursor
    # What the cursor looks like. A bar stands between two characters, and the others
    # on one.
    enum Shape
      # As the user has set the terminal.
      Terminal          = 0
      BlinkingBlock     = 1
      Block             = 2
      BlinkingUnderline = 3
      Underline         = 4
      BlinkingBar       = 5
      Bar               = 6
    end

    # Move the cursor up n lines. 0 is the same as 1.
    def self.up(n = 0) : String
      n <= 1 ? "\e[A" : "\e[#{n}A"
    end

    # Move the cursor down n lines. 0 is the same as 1.
    def self.down(n = 0) : String
      n <= 1 ? "\e[B" : "\e[#{n}B"
    end

    # Move the cursor right n columns. 0 is the same as 1.
    def self.right(n = 0) : String
      n <= 1 ? "\e[C" : "\e[#{n}C"
    end

    # Move the cursor left n columns. 0 is the same as 1.
    def self.left(n = 0) : String
      n <= 1 ? "\e[D" : "\e[#{n}D"
    end

    # Move the cursor to line y, column x. 0 is the same as 1.
    # This indexes from the top left corner of the screen.
    def self.to(x = 0, y = 0) : String
      (x <= 1 && y <= 1) ? "\e[H" : "\e[#{y};#{x}H"
    end

    def self.save : String
      "\e7"
    end

    def self.restore : String
      "\e8"
    end

    def self.hide : String
      "\e[?25l"
    end

    def self.show : String
      "\e[?25h"
    end

    # Give the cursor *shape*. A terminal without this ignores it. `Shape::Terminal`
    # gives back the user's own, though xterm goes to a blinking block instead.
    def self.shape(shape : Shape) : String
      "\e[#{shape.value} q"
    end
  end
end
