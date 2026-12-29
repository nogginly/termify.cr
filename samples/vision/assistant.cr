require "../../src/termify/vision"

include Termify::Vision

# The shape of an assistant: a list of sessions, and the one that is open. Nothing here is
# intelligent. The answers are made up, a word at a time.
#
#   Enter         send the prompt. Shift-Enter, Alt-Enter or Ctrl-J starts a new line
#   agent         sent as a prompt, starts a session beside this one that works on its own.
#                 A session in the list with a star has something you have not seen
#   run           sent as a prompt, asks for permission in place of the prompt. The other
#                 sessions can still be used meanwhile
#   Ctrl-N        a new session
#   F2            hide the list, or show it again
#   F4            to the list, or back to the prompt. In the list, the arrows open a session
#                 and Enter goes to its prompt
#   F8            close the session that is open
#   Ctrl-Q        quit
#
#   ops run samples/vision/assistant.cr
WORDS = "Reading the parser first. The tests that fail all have a table in them, so the " \
        "columns are the place to look. 表の列を確認します。 One of them is measured before " \
        "its text has wrapped.".split(' ')

# A conversation and its prompt.
class Session < Column
  getter name : String
  getter prompt = TextArea.new
  property? unread = false

  # The prompt, and in front of it any question that waits for an answer.
  @input = Deck.new

  @text = Label.new("Say something.", wrap: true)

  def initialize(@name : String)
    super(gap: 1)
    @conversation = ScrollView.new(@text, follow: true)
    add(@conversation)
    @input.add(ScrollView.new(prompt, max_height: 6))
    add(@input, size: :fit)
    @input.focus
  end

  def write(text : String) : Nil
    @text.text += text
    @unread = !shown?
  end

  # Go to the end, wherever the user had scrolled to.
  def ask(text : String) : Nil
    write("\n\n> #{text}\n\n")
    @conversation.scroll_to_end
  end

  # Not a `Dialog`, which would take all input, and keep the user from other sessions.
  def ask_permission(question : String, &answered : Bool ->) : Nil
    panel = Column.new
    buttons = Row.new(gap: 2)
    {"Yes" => true, "No" => false}.each do |label, answer|
      button = Button.new(label)
      button.on_press do
        @input.remove(panel)
        answered.call(answer)
      end
      buttons.add(button, size: :fit)
    end
    panel.add(Label.new(question), size: :fit)
    panel.add(buttons, size: :fit)
    @input.add(panel)
    @input.show(panel)
    @unread = !shown?
  end

  def title : String
    "#{unread? ? '*' : ' '} #{name}"
  end
end

class Screen < Column
  getter sessions = [] of Session
  getter deck = Deck.new
  getter list : List(Session)

  @count = 0
  @body = Row.new(gap: 1)

  def initialize
    super(gap: 1)
    @list = List(Session).new(sessions) { |session| session.title }
    list.on_select { |session| open(session) }
    list.on_choose { deck.focus }

    @body.add(list, size: 25.percent, min: 16)
    @body.add(deck)
    add(@body)
    add(Label.new("Ctrl-N new  F2 list  F4 go to list  F8 close  Ctrl-Q quit"), size: 1)
  end

  def start(name : String = "Session #{@count += 1}") : Session
    session = Session.new(name)
    sessions << session
    deck.add(session)
    list.items = sessions
    session
  end

  # The deck then shows another, which the list has to follow.
  def close : Nil
    return unless card = deck.card

    deck.remove(card)
    sessions.reject!(&.same?(card))
    list.items = sessions
    sessions.find(&.shown?).try { |session| open(session) }
  end

  def open(session : Session) : Nil
    deck.show(session)
    session.unread = false
    list.items = sessions
    sessions.index(&.same?(session)).try { |index| list.select_row(index) }
  end

  def toggle_list : Nil
    list.visible = !list.visible?
  end

  def switch_focus : Nil
    list.focused? ? deck.focus : list.focus
  end
end

# Write an answer from a fiber of its own, as one from a model would come.
def answer(app : App, session : Session, words : Array(String) = WORDS) : Nil
  spawn do
    words.each do |word|
      sleep 60.milliseconds
      app.post { session.write("#{word} ") }
    end
  end
end

def ask_permission(app : App, session : Session) : Nil
  session.ask_permission("Run the tests?") do |allowed|
    session.write(allowed ? "Running them.\n" : "Then I will not.\n")
    answer(app, session) if allowed
  end
end

def respond(app : App, screen : Screen, session : Session, text : String) : Nil
  case text.strip
  when "agent"
    agent = start(app, screen, "#{session.name} agent")
    session.write("Started #{agent.name}.")
    agent.ask("A task from #{session.name}")
    answer(app, agent, WORDS * 5)
  when "run"
    ask_permission(app, session)
  else
    answer(app, session)
  end
end

def start(app : App, screen : Screen, *name) : Session
  session = screen.start(*name)
  session.prompt.on_submit do |text|
    next if text.blank?
    session.prompt.text = ""
    session.ask(text)
    respond(app, screen, session, text)
  end
  session
end

screen = Screen.new
App.run(screen) do |app|
  2.times { start(app, screen) }
  screen.deck.focus

  app.on_event do |event|
    next unless event.is_a?(Key)
    app.quit if event.char?('q', :ctrl)
    screen.toggle_list if event.name?(:f2)
    screen.switch_focus if event.name?(:f4)
    screen.close if event.name?(:f8)
    if event.char?('n', :ctrl)
      screen.open(start(app, screen))
      screen.deck.focus
    end
  end
end
puts "Session closed cleanly."
