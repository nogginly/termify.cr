# Building an app with Vision

Read `SKILL.md` first. The Crystal here, from top to bottom, is one program.

1. [A screen with windows](#1-a-screen-with-windows)
2. [Dialogs](#2-dialogs)
3. [Work in the background](#3-work-in-the-background)
4. [Themes](#4-themes)
5. [Copy to the clipboard](#5-copy-to-the-clipboard)
6. [A prompt with history](#6-a-prompt-with-history)
7. [Colour parts of what is typed](#7-colour-parts-of-what-is-typed)
8. [Completion](#8-completion)
9. [A conversation](#9-a-conversation)
10. [Running it](#10-running-it)

## 1. A screen with windows

`Desktop` holds windows that overlap. The user can drag them by the title, resize them by the
bottom right corner, and switch with F6. The usual screen is a group with a desktop and a
status line beneath it.

```crystal
require "termify/vision"

include Termify::Vision

class Screen < Column
  getter desktop = Desktop.new
  getter status = Label.new("F6: next window  Ctrl-N: new  Ctrl-Q: quit")

  def initialize
    super
    add(desktop)
    add(status, size: 1)
  end
end

screen = Screen.new
notes = Label.new("One view fills a window.\nUse a Column for several.")
screen.desktop.add(Window.new("Notes", Rect.new(2, 1, 34, 6), notes))
```

- The rectangle includes the frame. The content is given the inside, two smaller each way.
- `desktop.add(window)` opens it on top, in focus. `desktop.remove(window)` closes it. There
  is no close button.
- `window.focus` brings it to the front. `desktop.windows` lists them, the top one last.
- A plain view added to a desktop stays behind the windows, as a background. To give it a size,
  extend `Desktop`, override `layout`, set its bounds and call `super`.

For text longer than a window, wrap it and let it scroll. With `follow: true` the view stays at
the end as text is added, unless the user has scrolled up:

```crystal
log = Label.new("Started.", wrap: true)
screen.desktop.add(Window.new("Log", Rect.new(38, 1, 30, 8), ScrollView.new(log, follow: true)))
```

An app without windows needs no `Desktop`. Use a `Column` as the root, as in `SKILL.md`.

## 2. Dialogs

A `Dialog(T)` takes all input until it closes. `T` is the type of its answer. Its content can
be any view, so there is one class for questions, input and forms.

**The rule for buttons:** the block returns the answer and the dialog closes. If it returns nil,
the dialog stays open.

```crystal
def ask_name(desktop : Desktop, name : String, &answered : String ->) : Nil
  field = TextField.new(name)
  dialog = Dialog(String).new("Name", desktop.centered(40, 4), field) do |answer|
    answered.call(answer) if answer # nil when cancelled
  end
  # An empty name returns nil, so the dialog stays open.
  dialog.button("OK", default: true) { field.text unless field.text.blank? }
  dialog.button("Cancel") { dialog.cancel }
  desktop.add(dialog)
end
```

Enter presses the default button, even from the text field. Escape cancels, unless
`dialog.escape_cancels = false`.

The height is 2 for the frame, 1 for the buttons, and the rest for the content.

A form is a group of fields, with a record as the answer:

```crystal
record Person, name : String, subscribed : Bool

class PersonForm < Grid
  def initialize
    super(:fit, :fill, gap: 1, row_gap: 1)
    @name = TextField.new
    @subscribed = CheckBox.new("Send news")
    add_row(Label.new("Name"), @name)
    add_row(nil, @subscribed)
  end

  # Nil until the form is filled in.
  def person : Person?
    Person.new(@name.text, @subscribed.ticked?) unless @name.text.blank?
  end
end

def ask_person(desktop : Desktop, &answered : Person ->) : Nil
  form = PersonForm.new
  dialog = Dialog(Person).new("New person", desktop.centered(40, 7), form) do |answer|
    answered.call(answer) if answer
  end
  dialog.button("Add", default: true) { form.person }
  dialog.button("Cancel") { dialog.cancel }
  desktop.add(dialog)
end
```

`desktop.centered` needs the desktop to have its size, which it has once the app runs. To
open a dialog at the start, do it in `app.post { ... }`.

Opening a dialog returns at once. Code after `desktop.add(dialog)` runs before the answer,
so put what depends on the answer in the block.

## 3. Work in the background

Anything slow blocks the screen if it runs in a callback. Run it in another fiber, and change
views only inside `app.post`:

```crystal
def count(app : App, label : Label) : Nil
  spawn do
    10.times do |step|
      sleep 200.milliseconds # the slow work
      app.post { label.text = "Step #{step + 1} of 10" }
    end
  end
end
```

`app.post` returns at once and the screen is drawn after the block. This is also how to make a
clock or an animation. For something that happens once, `app.after(3.seconds) { status.text = "" }` runs a
block after a time. An exception in the fiber does not reach the app: rescue it there and
post a message.

## 4. Themes

A theme gives a look to named **sections**. Set only what should differ from the defaults.

```crystal
def ocean : Theme
  theme = Theme.new
  theme.set("window", Look.new(fg: :white, bg: :blue))
  theme.set("window-frame", active: Look.new(border: Painter::Border::Rounded, bold: true))
  theme.set("dialog", Look.new(fg: :black, bg: :light_gray))
  theme.set("button", Look.new(fg: :black, bg: "#50a070"),
    focused: Look.new(reverse: false, fg: :white, bold: true))
  theme
end
```

| Section | States |
|---|---|
| `window`, `dialog` | |
| `window-frame`, `dialog-frame` | `active`, `arranging` |
| `window-title`, `dialog-title` | `active` |
| `label` | |
| `completion`, `completion-frame`, `completion-list`, `completion-list-scrollbar`, `completion-about` | |
| `completion-list-row` | `selected`, `focused` |
| `history-search`, `history-search-frame`, `history-search-list`, `history-search-list-scrollbar`, `history-search-about` | |
| `history-search-field` | `focused` |
| `history-search-list-row` | `selected`, `focused` |
| `text-area` | `focused` |
| `text-field` | `focused` |
| `text-selection` | |
| `disabled` | |
| `markdown`, `markdown-heading`, `markdown-heading-1`, `markdown-heading-2`, `markdown-heading-3`, `markdown-strong`, `markdown-emphasis`, `markdown-strikethrough`, `markdown-link-address`, `markdown-html`, `markdown-marker`, `markdown-quote`, `markdown-quote-bar`, `markdown-rule`, `markdown-table-header`, `markdown-table-rule` | |
| `markdown-link` | `pointed`, `focused` |
| `markdown-button` | `pointed`, `copied`, `focused` |
| `markdown-code-span`, `markdown-code`, `markdown-code-language`, `markdown-code-comment`, `markdown-code-string`, `markdown-code-number`, `markdown-code-keyword`, `markdown-code-name`, `markdown-code-inserted`, `markdown-code-deleted`, `markdown-code-heading` | |
| `button` | `default`, `focused`, `pressed` |
| `check-box` | `ticked`, `focused`, `pressed` |
| `fold` | `open`, `focused`, `pressed` |
| `fold-note` | |
| `list` | |
| `list-row` | `selected`, `focused` |
| `list-scrollbar` | |
| `popup`, `popup-frame` | |
| `pull-down` | `focused`, `open` |
| `scroll-view` | |
| `scroll-view-scrollbar` | `focused` |

- `Look.new` takes `fg`, `bg`, `bold`, `dim`, `italic`, `underline`, `reverse`,
  `strikethrough` and `border`. Leave out what should not change; `false` turns off.
- A colour is a symbol or a string: `:blue`, `:light_gray`, `:navy_blue`, `"#205080"`. The 16
  terminal colours and the 256 xterm names work, and `:default` is the terminal's own. A name
  that is no colour raises `ArgumentError` when the look is made.
- Set `fg` and `bg` together for `window` and `dialog`, or the text may be unreadable on some
  terminals.
- What has the focus is reversed by default. To give it colours instead, add `reverse: false`.
- `app.theme = other` switches at any time.

Users can have a theme file. `load` lays it over the theme and returns the mistakes in it:

```crystal
def load_theme(path : String) : Theme
  theme = ocean
  if File.exists?(path)
    problems = File.open(path) { |file| theme.load(file) }
    problems.each { |problem| STDERR.puts "#{path}, #{problem}" } # before App.run
  end
  theme
end
```

```json
{
  "$schema": "https://raw.githubusercontent.com/nogginly/termify.cr/main/schema/vision-theme.json",
  "sections": {
    "button": { "fg": "white", "bg": "#205080", "states": { "focused": { "bold": true } } }
  }
}
```

Some sections also have symbols that a theme can replace, each by one of the same width. In code it is
`theme.replace_symbols("fold", closed: "▸", open: "▾")`, and in a file:

```json
{ "sections": { "check-box": { "symbols": { "ticked": "✓" } } } }
```

| Section | Symbols |
|---|---|
| `check-box` | `ticked`, `unticked` |
| `fold` | `open`, `closed` |
| `pull-down` | `mark` |
| `scroll-view-scrollbar`, `list-scrollbar`, `completion-list-scrollbar`, `history-search-list-scrollbar` | `track`, `thumb` |
| `markdown-marker` | `first`, `second`, `third` |
| `markdown-quote-bar` | `bar` |
| `markdown-rule` | `line` |
| `markdown-table-rule` | `line`, `cut` |

## 5. Copy to the clipboard

`app.copy(text)` works on this machine, over SSH and in tmux:

```crystal
def copy_button(app : App, status : Label, text : String) : Button
  button = Button.new("Copy")
  button.on_press do
    status.text = app.copy(text).none? ? "Not copied" : "Sent to the clipboard"
  end
  button
end
```

Say "sent", not "copied": some terminals ignore the request and nothing reports it. Do not run
`pbcopy` or `xclip` yourself. Pasting needs no code: it arrives as a `Paste` event, and a
`TextField` takes it.

## 6. A prompt with history

A prompt that grows to six rows. Up and Down go through what was sent, also in an earlier run:

```crystal
def prompt_view(path : Path, &send : String ->) : View
  history = History.new
  history.load(path)
  prompt = TextArea.new
  prompt.history = history
  prompt.on_submit do |text|
    history.add(text)
    history.save(path)
    prompt.text = ""
    send.call(text)
  end
  ScrollView.new(prompt, max_height: 6)
end
```

Ctrl-R searches it, with nothing more to write. `prompt.history_search.list_percent = 30` makes its
list narrower.

Add it to a `Column` with `size: :fit`, or it does not grow. Give each prompt a
`History` of its own.

## 7. Colour parts of what is typed

In a `TextArea` or a `TextField`. Register a section for each look, so that a theme can change it.
The text itself stays plain:

```crystal
Theme.register("prompt-path", Look.new(fg: :cyan))
Theme.register("prompt-command", Look.new(fg: :green, bold: true))
Theme.register("prompt-mistake", Look.new(fg: :red))

def highlight(prompt : TextInput, commands : Array(String)) : Nil
  prompt.highlight(/(?<!\S)\.\/\S+/, "prompt-path")
  prompt.highlight(/\A\/\w+/) do |name|
    commands.includes?(name) ? "prompt-command" : "prompt-mistake"
  end
end
```

The block gets what matched, and returns a section, or nil for none. It runs whenever the text
changes, so do nothing slow in it. For anything a pattern cannot find, `highlight` with only a
block gets the whole text, and returns an `Array({Range(Int32, Int32), String})`.

## 8. Completion

For a `TextArea` or a `TextField`. Each source gets the text before the cursor. It returns nil when
that is not its business, or else how many characters an entry replaces, and the entries:

```crystal
def complete(prompt : TextInput, commands : Hash(String, String)) : Nil
  completion = Completion.new
  completion.source(as_typed: true) do |before|
    next unless before.starts_with?('/') && !before.includes?(' ')
    found = commands.select { |name, _| name.starts_with?(before) }
    entries = found.map { |name, help| Completion::Entry.new(name, about: help) }
    Completion::Offer.new(before.size, entries)
  end
  completion.source(&Completion.files)
  prompt.completion = completion
end
```

With `as_typed` the list opens as the user types, and otherwise on Tab. `Completion.files` offers
files and folders for `./`, `../`, `~/` and `/`. Filter the entries in the source: the list shows all
it is given. A source must be fast. When nothing is offered, Tab moves the focus as usual.

Put the source for `/` commands before the one for files, as both begin with a slash.

## 9. A conversation

For a chat or an assistant. Each question and its answer is a `Column`, and these are the children of
one `Column` in a `ScrollView`. Give every child the size `:fit`.

```crystal
require "termify/vision/markdown"

# One question, and what came of it.
class Turn < Column
  @thought = Label.new(wrap: true)
  @answer = MarkdownView.new

  def initialize(question : String)
    @thinking = Fold.new("Thinking", @thought, note: "...") # closed until the user opens it
    @thinking.visible = false
    super(gap: 1)
    add(Label.new(question, wrap: true), size: :fit)
    add(@thinking, size: :fit)
    add(@answer, size: :fit)
  end

  def think(text : String) : Nil
    @thinking.visible = true
    @thought.text += text
  end

  # The text can stop anywhere, also within a word or a mark.
  def answer(text : String) : Nil
    @thinking.title = "Thought"
    @thinking.note = ""
    @answer.append(text)
  end
end

class Chat < Column
  getter prompt = TextArea.new

  def initialize
    super(gap: 1)
    @turns = Column.new(gap: 1)
    @scroll = ScrollView.new(@turns, follow: true)
    add(@scroll)
    add(ScrollView.new(prompt, max_height: 6), size: :fit)
    prompt.focus
  end

  def ask(question : String) : Turn
    turn = Turn.new(question)
    @turns.add(turn, size: :fit)
    @scroll.scroll_to_end # wherever the user had scrolled to
    turn
  end
end

# Show an answer as it comes. The block does the slow work, and is given what to call with each piece.
def stream(app : App, turn : Turn, &work : (String ->) ->) : Nil
  spawn do
    work.call(->(piece : String) { app.post { turn.answer(piece) } })
  rescue error
    app.post { turn.answer("\n\n**Failed:** #{error.message}") }
  end
end

def chat(app : App) : Chat
  chat = Chat.new
  chat.prompt.on_submit do |text|
    next if text.blank?
    chat.prompt.text = ""
    stream(app, chat.ask(text)) do |show|
      # Call the model here, and `show` with each piece that arrives.
      "You said: *#{text}*".each_char { |char| show.call(char.to_s) }
    end
  end
  chat
end
```

About `MarkdownView`:

- `append(text)` adds to the end, and `source = text` replaces everything. `source` is the Markdown, for
  `app.copy`. There is nothing to call when an answer is finished.
- Code and tables have a button that copies them. Enter or a click presses it.
- The terminal can open links to the web by itself, by a Cmd or Ctrl click. For the app to open links, by a
  click or Enter, set `view.on_link { |url| ... }`. Check `url` first: a model wrote it, and it can be anything.
- `view.on_point_link { |url| status.text = url || "" }` shows where a link goes. With
  `mouse: MouseTracking::Motion` in `App.run`, also under the pointer.

**Several sessions:** one `Chat` for each, in a `Deck`. Those that do not show can go on receiving text, at no
cost. Ask `chat.shown?` to mark a session that has something new. `deck.show(chat)`, then `deck.focus`.

**A question from the assistant**, such as whether it may run a command, should not be a `Dialog`. That takes all
input while it shows, so the user could not go to another session first. Put the prompt in a small
`Deck`, add a view with the question and its buttons as a second card, `show` it, and `remove` it when answered.

`samples/vision/assistant.cr`, in the shard, is a whole app with sessions, folds and such questions.

## 10. Running it

```crystal
App.run(screen, theme: load_theme("theme.json")) do |app|
  count(app, notes)

  app.on_event do |event|
    next unless event.is_a?(Key)
    if event.char?('q', :ctrl)
      app.quit
    elsif event.char?('n', :ctrl)
      ask_person(screen.desktop) do |person|
        text = "#{person.name}#{person.subscribed ? ", subscribed" : ""}"
        screen.desktop.add(Window.new(person.name, screen.desktop.centered(30, 4), Label.new(text)))
      end
    elsif event.char?('r', :ctrl)
      window = screen.desktop.windows.last?
      ask_name(screen.desktop, window.title) { |name| window.title = name } if window
    end
  end
end
puts "Goodbye."
```

The block sets the app up and returns, and only then does the app run. `App.run` returns after
`app.quit`, with the terminal restored. The mouse is on by default. `mouse: MouseTracking::None`
turns it off and gives the user back the terminal's own text selection. `mouse: MouseTracking::Motion` also
reports the pointer as it moves with no button held, for views that light up under it. The cursor is a
bar while the app runs. `cursor: :terminal` keeps the shape the user has set.

Ctrl-C quits by itself. Only when the user wants something else for it, such as copying what is
selected, take it over with `control_keys: false`. The app must then quit by itself:

```crystal
Editor::KEYS[Key.new('c', :ctrl)] = Editing::Copy

App.run(TextField.new("Select me"), control_keys: false) do |app|
  app.on_event { |event| app.quit if event.is_a?(Key) && event.char?('c', :ctrl) }
end
```

A field with nothing selected leaves Ctrl-C alone, and it reaches `on_event` even while a dialog
is open. Ctrl-Z arrives as a key as well, and no longer suspends.
