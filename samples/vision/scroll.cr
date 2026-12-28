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
#   F2            hide the form, or show it again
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

class Chat < Column
  getter prompt = TextField.new
  getter conversation = Label.new("Say something.", wrap: true)

  def initialize
    super(gap: 1)
    @view = ScrollView.new(conversation, follow: true)
    add(@view)
    add(prompt, size: :fit)
  end

  def add_text(text : String) : Nil
    conversation.text += text
  end

  # Go to the end, wherever the user had scrolled to.
  def send(text : String) : Nil
    add_text("\n\n> #{text}\n\n")
    @view.scroll_to_end
  end
end

class Form < Column
  def initialize
    super
    (1..5).each do |number|
      add(Label.new("Field #{number}"), size: :fit)
      add(TextField.new, size: :fit)
    end
    add(Label.new("A list of its own"), size: :fit)
    add(List.new((1..9).map { |number| "Choice #{number}" }), size: 4)
    add(CheckBox.new("And a check box"), size: :fit)
  end
end

desktop = Desktop.new
chat = Chat.new
form = Window.new("Form", Rect.new(46, 1, 28, 10), ScrollView.new(Form.new))
desktop.add(form)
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

  app.on_event do |event|
    next unless event.is_a?(Key)
    app.quit if event.name?(:escape)
    form.visible = !form.visible? if event.name?(:f2)
  end
end
puts "Session closed cleanly."
