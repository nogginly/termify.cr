module Termify::Vision
  # A share of the room in a `Row` or a `Column`, written as `25.percent`.
  struct Percent
    getter value : Int32

    # Raises `ArgumentError` unless *value* is from 0 to 100.
    def initialize(@value : Int32)
      raise ArgumentError.new("Not from 0 to 100 percent: #{value}") unless 0 <= value <= 100
    end

    # This share of *room*, rounded down.
    def of(room : Int32) : Int32
      (room.to_i64 * value // 100).to_i
    end
  end
end

struct Int32
  # This many percent of the room in a `Termify::Vision::Row` or `Termify::Vision::Column`.
  def percent : Termify::Vision::Percent
    Termify::Vision::Percent.new(self)
  end
end
