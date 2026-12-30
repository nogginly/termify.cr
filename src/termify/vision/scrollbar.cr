module Termify::Vision
  # :nodoc:
  # The bar beside something that scrolls: a track, with a thumb that shows which part is
  # in view.
  module Scrollbar
    # What a section for one registers.
    SYMBOLS = {track: "│", thumb: "█"}

    # Draw it over the painter's whole area. *offset* rows of *total* are above the part in
    # view. The thumb is at an end only when that is, if it has anywhere else to go. The
    # symbols are those of *section*.
    def self.draw(painter : Painter, offset : Int32, total : Int32, section : String, style : Style) : Nil
      height = painter.bounds.height
      last = total - height
      return unless last > 0 && height > 0

      thumb = Math.max((height.to_i64 * height // total).to_i, 1)
      room = height - thumb
      top = (offset.to_i64 * room // last).to_i
      top = top.clamp(1, room - 1) if room > 1 && offset.in?(1...last)
      track = painter.theme.symbol(section, "track")
      symbol = painter.theme.symbol(section, "thumb")
      height.times { |row| painter.text(0, row, row.in?(top...top + thumb) ? symbol : track, style) }
    end
  end
end
