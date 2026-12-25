require "../../src/termify/vision"

include Termify::Vision

# A list of files, which holds `Path`s and shows their names.
#
#   up, down, Page Up, Page Down, Home, End   select a file
#   click, drag   select too; dragging past the top or bottom scrolls
#   wheel         scroll, leaving the selection alone
#   Enter         open the selected directory. A click never does
#   g             pick a directory to go to from a list in a dialog. That list has no
#                 `on_choose`, so Enter presses the default button
#   q             quit
#
# The line at the bottom is updated by `on_select`, for keys and clicks alike.
#
#   ops run samples/vision/files.cr
#   crystal run samples/vision/files.cr -- some/directory
class Label < View
  property text = ""

  def draw(painter : Painter) : Nil
    painter.text(0, 0, text)
  end
end

# The parent directory, then what is in this one, directories first.
def entries(directory : Path) : Array(Path)
  inside = Dir.children(directory).map { |name| directory / name }
  directories, files = inside.partition { |path| File.directory?(path) }
  [directory / ".."] + directories.sort + files.sort
end

def describe(path : Path) : String
  info = File.info?(path)
  return "cannot be read" unless info
  info.directory? ? "directory" : "#{info.size.humanize_bytes}, #{info.modification_time.to_s("%F")}"
end

class Browser < Group
  getter files : List(Path)
  getter directory : Path

  def initialize(@directory : Path)
    @details = Label.new
    @files = List.new(entries(directory)) do |path|
      File.directory?(path) ? "#{path.basename}/" : path.basename
    end
    add(files)
    add(@details)
    files.on_select { |path| @details.text = describe(path) }
    files.on_choose { |path| go(path) if File.directory?(path) }
  end

  def go(path : Path) : Nil
    inside = entries(path.normalize)
    @directory = path.normalize
    files.items = inside
    files.select_row(0)
    @details.text = directory.to_s
  rescue error : File::Error
    @details.text = error.message || "cannot be read"
  end

  def layout : Nil
    files.bounds = Rect.new(0, 0, bounds.width, bounds.height - 1)
    @details.bounds = Rect.new(0, bounds.height - 1, bounds.width, 1)
  end
end

browser = Browser.new(Path[ARGV.first? || "."].expand)
desktop = Desktop.new
desktop.add(Window.new("Files", Rect.new(4, 1, 40, 14), browser))

App.run(desktop) do |app|
  app.on_event do |event|
    next unless event.is_a?(Key)
    app.quit if event.char?('q')
    next unless event.char?('g')

    places = List.new([browser.directory] + browser.directory.parents.reverse)
    dialog = Dialog(Path).new("Go to", desktop.centered(36, 8), places) { |path| browser.go(path) if path }
    dialog.button("Go", default: true) { places.selected }
    dialog.button("Cancel") { dialog.cancel }
    desktop.add(dialog)
  end
end
puts "Session closed cleanly."
