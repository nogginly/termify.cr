require "../../src/termify/vision"

include Termify::Vision

# A prompt of several lines below a conversation, as in a chat with a model. It grows
# upwards with its text, to six rows, and then scrolls.
#
#   Enter                       send the text
#   Shift-Enter, Alt-Enter,     start a new line. Many terminals send a plain Enter for
#   Ctrl-J                      Shift-Enter. Ctrl-J works in all of them
#   Up, Down                    move by the rows seen. In the first row and the last, go
#                               through what was sent. What was being typed comes back
#   Ctrl-Home, Ctrl-End         go to the ends of the text
#   Shift, or drag              select. Drag past the edge to scroll
#   Escape                      quit
#
# A path that starts with ./ is cyan, and bold when it exists. A command is green, and one
# that does not exist is red. Try /help and /hlep.
#
# The other keys are those of samples/vision/fields.cr.
#
# What was sent is forgotten on quitting, unless there is a file to keep it in:
#
#   ops run samples/vision/prompt.cr
#   crystal run samples/vision/prompt.cr -- /tmp/prompt-history

COMMANDS = {"/help", "/history", "/quit"}

Theme.register("prompt-command", Look.new(fg: :green, bold: true))
Theme.register("prompt-mistake", Look.new(fg: :red))
Theme.register("prompt-path", Look.new(fg: :cyan))
Theme.register("prompt-file", Look.new(fg: :cyan, bold: true))

class Chat < Group
  HIGHEST = 6

  getter prompt = TextArea.new

  @conversation = Label.new("Say something, on several lines if you like.", wrap: true)

  def initialize
    @input = ScrollView.new(prompt, max_height: HIGHEST)
    @view = ScrollView.new(@conversation, follow: true)
    add(@input)
    add(@view)
  end

  def send(text : String) : Nil
    @conversation.text += "\n\n#{text}\n\n  #{text.lines.size} lines, #{text.size} characters."
    @view.scroll_to_end
  end

  def layout : Nil
    rows = Math.min(@input.height_for(bounds.width) || 1, bounds.height)
    @input.bounds = Rect.new(0, bounds.height - rows, bounds.width, rows)
    @view.bounds = Rect.new(0, 0, bounds.width, Math.max(bounds.height - rows - 1, 0))
  end
end

path = ARGV.first?
history = History.new
history.load(path) if path

desktop = Desktop.new
chat = Chat.new
chat.prompt.history = history
chat.prompt.highlight(/\A\/\S*/) { |name| COMMANDS.includes?(name) ? "prompt-command" : "prompt-mistake" }
chat.prompt.highlight(/(?<!\S)\.\/\S*/) { |path| File.exists?(path) ? "prompt-file" : "prompt-path" }
desktop.add(Window.new("Prompt", Rect.new(2, 1, 60, 18), chat))

App.run(desktop) do |app|
  chat.prompt.on_submit do |text|
    next if text.blank?
    chat.prompt.text = ""
    history.add(text)
    history.save(path) if path
    chat.send(text)
  end

  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
puts "Session closed cleanly."
