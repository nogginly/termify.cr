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
#   Ctrl-R                      search what was sent. Enter puts it in, and does not send it
#   Ctrl-Home, Ctrl-End         go to the ends of the text
#   Shift, or drag              select. Drag past the edge to scroll
#   Escape                      quit
#
# Type / for a list of commands. Tab offers what a path goes on with, such as ./s, and what a
# macro does, after !. In a list: Up and Down select, Enter and Tab take, Escape closes.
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
#
# A theme can follow the file:
#
#   crystal run samples/vision/prompt.cr -- /tmp/prompt-history samples/vision/night.json

COMMANDS = {
  "/help"    => "Say which commands there are.",
  "/history" => "List what was sent. With a file, also in earlier runs.",
  "/quit"    => "Leave. So does Escape, once no list is open.",
}
MACROS = {"!deploy-all" => "Every service, one after another.", "!deploy-one" => "Just this one.", "!undo" => nil}

def offer(typed : String, found : Hash(String, String?)) : Completion::Offer
  entries = found.map { |name, about| Completion::Entry.new(name, about: about) }
  Completion::Offer.new(typed.size, entries)
end

def completion : Completion
  completion = Completion.new
  completion.source(as_typed: true) do |before|
    next unless before.starts_with?('/') && !before.includes?(' ')
    offer(before, COMMANDS.select { |name, _| name.starts_with?(before) }.transform_values(&.as(String?)))
  end
  completion.source do |before|
    next unless macro_name = before[/(?<!\S)!\S*\z/]?
    offer(macro_name, MACROS.select { |name, _| name.starts_with?(macro_name) })
  end
  completion.source(&Completion.files)
  completion
end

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
theme = Theme.new
problems = ARGV[1]?.try { |name| File.open(name) { |file| theme.load(file) } }
history = History.new
history.load(path) if path

desktop = Desktop.new
chat = Chat.new
chat.prompt.history = history
chat.prompt.completion = completion
chat.prompt.history_search.list_percent = 40
chat.prompt.highlight(/\A\/\S*/) { |name| COMMANDS.has_key?(name) ? "prompt-command" : "prompt-mistake" }
chat.prompt.highlight(/(?<!\S)\.\/\S*/) { |path| File.exists?(path) ? "prompt-file" : "prompt-path" }
desktop.add(Window.new("Prompt", Rect.new(2, 1, 60, 18), chat))

App.run(desktop, theme: theme) do |app|
  chat.prompt.on_submit do |text|
    next if text.blank?
    chat.prompt.text = ""
    history.add(text)
    history.save(path) if path
    chat.send(text)
    app.quit if text == "/quit"
  end

  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
problems.try(&.each { |problem| STDERR.puts problem })
puts "Session closed cleanly."
