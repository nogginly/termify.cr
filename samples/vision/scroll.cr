require "../../src/termify/vision"

include Termify::Vision

# Two views that scroll: a conversation that is streamed in, and a form that is higher than
# its window.
#
#   Enter         send the text. An answer comes, a word at a time
#   wheel         scroll what is under the pointer. Scrolled up, the conversation stays
#                 there as text arrives. Back at the end, it follows again
#   F6            go to the other window
#   Tab           move between the fields of the form, which brings them into sight
#   Escape        quit
#
# In the form, the wheel over the list scrolls the list, then the form once the list has
# nowhere further to go. Resize a window to see the text wrap again.
#
#   ops run samples/vision/scroll.cr
ANSWER = "This answer arrives one word at a time, as it would from a model. Scroll up while it \
          does, and the text you are reading stays where it is. Return to the end, and the view \
          follows again. 漢字 wrap too, 折り返しも正しく動きます, though there are no spaces \
          to break them at."

class Chat < Group
  getter prompt = TextField.new
  getter conversation = Label.new("Say something.", wrap: true)

  def initialize
    @view = ScrollView.new(conversation, follow: true)
    add(prompt)
    add(@view)
  end

  def add_text(text : String) : Nil
    conversation.text += text
  end

  # Go to the end, wherever the user had scrolled to.
  def send(text : String) : Nil
    add_text("\n\n> #{text}\n\n")
    @view.scroll_to_end
  end

  def layout : Nil
    @view.bounds = Rect.new(0, 0, bounds.width, bounds.height - 2)
    prompt.bounds = Rect.new(0, bounds.height - 1, bounds.width, 1)
  end
end

# A label above each field, and a list among them.
class Form < Group
  LIST_HEIGHT = 4

  def initialize
    (1..5).each do |number|
      add(Label.new("Field #{number}"))
      add(TextField.new)
    end
    add(Label.new("A list of its own"))
    add(List.new((1..9).map { |number| "Choice #{number}" }))
    add(CheckBox.new("And a check box"))
  end

  def layout : Nil
    row = 0
    children.each do |child|
      height = child.height_for(bounds.width) || LIST_HEIGHT
      child.bounds = Rect.new(0, row, bounds.width, height)
      row += height
    end
  end

  def height_for(width : Int32) : Int32?
    children.sum { |child| child.height_for(width) || LIST_HEIGHT }
  end
end

desktop = Desktop.new
chat = Chat.new
desktop.add(Window.new("Form", Rect.new(46, 1, 28, 10), ScrollView.new(Form.new)))
desktop.add(Window.new("Conversation", Rect.new(2, 1, 42, 10), chat))

App.run(desktop) do |app|
  chat.prompt.on_submit do |text|
    next if text.blank?
    chat.prompt.text = ""
    chat.send(text)
    spawn do
      ANSWER.split(' ').each do |word|
        sleep 60.milliseconds
        app.post { chat.add_text("#{word} ") }
      end
    end
  end

  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
puts "Session closed cleanly."
