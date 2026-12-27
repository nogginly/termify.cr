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
# The other keys are those of samples/vision/fields.cr.
#
#   ops run samples/vision/prompt.cr

# Goes through the texts sent before. It gets the keys that the prompt has no use for.
class History < Group
  @entries = [] of String
  @draft = ""
  @index = 0

  def initialize(@prompt : TextArea, view : View)
    add(view)
  end

  def add_entry(text : String) : Nil
    @entries << text
    @index = @entries.size
  end

  def layout : Nil
    children.each(&.bounds = Rect.new(0, 0, bounds.width, bounds.height))
  end

  def height_for(width : Int32) : Int32?
    children.first.height_for(width)
  end

  def handle(event : Event) : Bool
    return false unless event.is_a?(Key)
    case event
    when .name?(:up)   then go(@index - 1)
    when .name?(:down) then go(@index + 1)
    else                    false
    end
  end

  private def go(index : Int32) : Bool
    return false unless index.in?(0..@entries.size)
    @draft = @prompt.text if @index == @entries.size
    @index = index
    @prompt.text = @entries[index]? || @draft
    true
  end
end

class Chat < Group
  HIGHEST = 6

  getter prompt = TextArea.new
  getter history : History

  @conversation = Label.new("Say something, on several lines if you like.", wrap: true)

  def initialize
    @history = History.new(prompt, ScrollView.new(prompt, max_height: HIGHEST))
    @view = ScrollView.new(@conversation, follow: true)
    add(@history)
    add(@view)
  end

  def send(text : String) : Nil
    @conversation.text += "\n\n#{text}\n\n  #{text.lines.size} lines, #{text.size} characters."
    @view.scroll_to_end
  end

  def layout : Nil
    rows = Math.min(@history.height_for(bounds.width) || 1, bounds.height)
    @history.bounds = Rect.new(0, bounds.height - rows, bounds.width, rows)
    @view.bounds = Rect.new(0, 0, bounds.width, Math.max(bounds.height - rows - 1, 0))
  end
end

desktop = Desktop.new
chat = Chat.new
desktop.add(Window.new("Prompt", Rect.new(2, 1, 60, 18), chat))

App.run(desktop) do |app|
  chat.prompt.on_submit do |text|
    next if text.blank?
    chat.prompt.text = ""
    chat.history.add_entry(text)
    chat.send(text)
  end

  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
puts "Session closed cleanly."
