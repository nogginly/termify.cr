require "../../src/termify/vision"

# Print each glyph of a string with its width and the columns it occupies.
#
#   ops run samples/vision/widths.cr
#   ops run samples/vision/widths.cr -- "your text"
text = ARGV[0]? || "ae\u0301漢字q\u0301\u{1F468}\u200D\u{1F469}!"

puts "Text:   #{text.inspect} (#{text.chars.size} code points)"
puts "Glyphs: Unicode #{Termify::Vision::WidthTable::UNICODE_VERSION} widths"
puts

column = 0
Termify::Vision::Glyph.each(text) do |glyph|
  width = glyph.width
  columns = width == 1 ? column.to_s : "#{column}-#{column + width - 1}"
  puts "  #{glyph.char}  U+#{glyph.char.ord.to_s(16).upcase.rjust(4, '0')}  width #{width}  columns #{columns}"
  column += width
end
puts
puts "#{column} columns"
