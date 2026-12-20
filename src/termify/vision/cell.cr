module Termify::Vision
  # One position in the grid: a glyph, its style, and how it occupies columns.
  struct Cell
    # How a cell relates to the columns around it.
    enum Occupancy : UInt8
      # A glyph of width 1 in its own column.
      Narrow
      # The left half of a glyph of width 2. Always followed by a Continuation.
      Lead
      # The right half of a Lead. Holds no glyph of its own.
      Continuation
    end

    getter glyph : Glyph
    getter style : Style
    getter occupancy : Occupancy

    # A cell for *glyph*. Occupancy follows the glyph's width unless given.
    def initialize(@glyph : Glyph, @style : Style = Style::DEFAULT,
                   @occupancy : Occupancy = glyph.width == 2 ? Occupancy::Lead : Occupancy::Narrow)
    end

    # A space in *style*; what clearing and orphan repair leave behind.
    def self.blank(style : Style = Style::DEFAULT) : Cell
      new(Glyph::SPACE, style, Occupancy::Narrow)
    end

    # The right half of a wide glyph drawn in *style*.
    def self.continuation(style : Style = Style::DEFAULT) : Cell
      new(Glyph::SPACE, style, Occupancy::Continuation)
    end

    def narrow? : Bool
      occupancy.narrow?
    end

    def lead? : Bool
      occupancy.lead?
    end

    def continuation? : Bool
      occupancy.continuation?
    end
  end
end
