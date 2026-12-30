require "../../src/termify/vision/markdown"

include Termify::Vision

# The shape of an assistant: a list of sessions, and the one that is open. Nothing here is
# intelligent. The answers are made up, a word at a time.
#
#   Enter         send the prompt. Shift-Enter, Alt-Enter or Ctrl-J starts a new line
#   agent         sent as a prompt, starts a session beside this one that works on its own.
#                 A session in the list with a star has something you have not seen
#   run           sent as a prompt, asks for permission in place of the prompt. The other
#                 sessions can still be used meanwhile
#   Shift-Tab     from the prompt up to what can be opened or copied. Tab goes back
#   Ctrl-N        a new session
#   F2            hide the list, or show it again
#   F4            to the list, or back to the prompt. In the list, the arrows open a session
#                 and Enter goes to its prompt
#   F8            close the session that is open
#   Ctrl-Q        quit
#
# With a theme file as argument, it uses that.
#
#   ops run samples/vision/assistant.cr
#   crystal run samples/vision/assistant.cr -- samples/vision/night.json
THOUGHT = "The tests that fail all have a table in them, so the columns are the place to look. " \
          "表の列を確認します。 One of them may be measured before its text has wrapped. "
ANSWER = <<-MD
  The columns of a table are measured **before** their text has wrapped. This measures them after:

  ```crystal
  def width(cell : String, room : Int32) : Int32
    Wrap.rows(cell, room).max_of { |row| Glyph.width_of(row) }
  end
  ```

  | Test | Before | After |
  |------|--------|-------|
  | wraps a long cell | fails | passes |
  | cuts a wide table | fails | passes |
  MD

# What was asked, and what came of it: the thinking, the tools that were used, and the answer.
# The first two are closed until they are opened.
class Turn < Column
  # Each part shows once there is something in it.
  @thought = Label.new(wrap: true)
  getter answer = MarkdownView.new
  getter tools = Column.new

  def initialize(question : String)
    @thinking = Fold.new("Thinking", @thought, note: "...")
    @thinking.visible = false
    @used = Fold.new("Tools", tools)
    @used.visible = false
    super(gap: 1)
    add(Label.new("You: #{question}", wrap: true), size: :fit)
    add(@thinking, size: :fit)
    add(@used, size: :fit)
    add(answer, size: :fit)
  end

  def think(text : String) : Nil
    @thinking.visible = true
    @thought.text += text
  end

  def thought_for(time : Time::Span) : Nil
    @thinking.title = "Thought"
    @thinking.note = "#{time.total_seconds.round(1)} s"
  end

  # Each tool can be opened by itself, to see what it said.
  def use(tool : String, output : String, note : String) : Nil
    tools.add(Fold.new(tool, Label.new(output, wrap: true), note: note), size: :fit)
    @used.visible = true
    @used.note = "#{tools.children.size}"
  end
end

# A conversation and its prompt.
class Session < Column
  getter name : String
  getter prompt = TextArea.new
  property? unread = false

  # The prompt, and in front of it any question that waits for an answer.
  @input = Deck.new

  # The turns, one beneath another.
  @turns = Column.new(gap: 1)

  def initialize(@name : String)
    super(gap: 1)
    @conversation = ScrollView.new(@turns, follow: true)
    add(@conversation)
    @input.add(ScrollView.new(prompt, max_height: 6))
    add(@input, size: :fit)
    @input.focus
  end

  # Begin a turn, and go to the end, wherever the user had scrolled to.
  def ask(question : String) : Turn
    turn = Turn.new(question)
    @turns.add(turn, size: :fit)
    @conversation.scroll_to_end
    turn
  end

  # Call this with every change to a turn.
  def changed : Nil
    @unread = !shown?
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

# Fill in a turn from a fiber of its own, as an answer from a model would come.
def answer(app : App, session : Session, turn : Turn, times : Int32 = 1) : Nil
  spawn do
    began = Time.instant
    stream(app, session, THOUGHT * times) { |text| turn.think(text) }
    app.post { turn.thought_for(Time.instant - began) }
    {"Read table.cr" => "118 lines", "Run the tests" => "2 of 1,285 fail"}.each do |tool, output|
      sleep 400.milliseconds
      app.post { turn.use(tool, output, "ok") }
    end
    stream(app, session, ANSWER) { |text| turn.answer.append(text) }
  end
end

# Yield *text* a few characters at a time, where views may be changed.
def stream(app : App, session : Session, text : String, &block : String ->) : Nil
  text.each_char.each_slice(5) do |chars|
    sleep 30.milliseconds
    app.post do
      block.call(chars.join)
      session.changed
    end
  end
end

def ask_permission(app : App, session : Session, turn : Turn) : Nil
  session.ask_permission("Run the tests?") do |allowed|
    allowed ? answer(app, session, turn) : turn.answer.append("Then I will not.")
  end
end

def respond(app : App, screen : Screen, session : Session, text : String) : Nil
  turn = session.ask(text)
  case text.strip
  when "agent"
    agent = start(app, screen, "#{session.name} agent")
    turn.answer.append("Started **#{agent.name}**.")
    answer(app, agent, agent.ask("A task from #{session.name}"), times: 5)
  when "run"
    ask_permission(app, session, turn)
  else
    answer(app, session, turn)
  end
end

def start(app : App, screen : Screen, *name) : Session
  session = screen.start(*name)
  session.prompt.on_submit do |text|
    next if text.blank?
    session.prompt.text = ""
    respond(app, screen, session, text)
  end
  session
end

theme = Theme.new
if path = ARGV.first?
  File.open(path) { |file| theme.load(file) }.each { |problem| STDERR.puts problem }
end

screen = Screen.new
App.run(screen, theme: theme, mouse: MouseTracking::Motion) do |app|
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
