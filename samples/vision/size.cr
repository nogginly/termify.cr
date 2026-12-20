require "../../src/termify"

# Print the terminal's size and where the answer came from. Resize the window
# and run it again, or redirect the output to see the fallbacks:
#
#   ops run samples/vision/size.cr
#   ops run samples/vision/size.cr | cat
#   COLUMNS=100 LINES=30 ops run samples/vision/size.cr | cat
term = Termify.terminal
size = term.size
puts "#{size.columns} columns x #{size.rows} rows (#{term.size_source})"
