---
name: termify-vision
description: Build full-screen terminal apps (TUIs) and custom terminal components in Crystal with Termify Vision. Use this whenever the user is working in Crystal and wants a TUI, a full-screen or interactive terminal app, windows, dialogs, forms, lists, text fields, buttons, mouse support or themes in a terminal, or when code contains `require "termify/vision"` or `Termify::Vision`, even if they do not name Vision. Not for rendering Markdown with Termify, and not for plain command-line output.
---

# Termify Vision

Vision is a Crystal library for full-screen terminal apps. An app is a tree of views.
Each view draws itself and may handle events. Use only the names shown in these files:
Vision is not modelled on another library, and guessed names will not compile.

## Which file to read

| Task | Read |
|---|---|
| A small app with a few controls | This file is enough |
| Windows, dialogs, forms, background work, themes, theme files, copying | `references/app.md` |
| A view of your own: a gauge, a table, a new control | `references/component.md` |
| Specs for views, without a terminal | `references/testing.md` |

The blocks of Crystal in each file, read from top to bottom, are one program that compiles.

## A complete app

A to-do list: type a task and press Enter, Tab to the list, Delete to remove, Escape to
quit.

```crystal
require "termify/vision"

include Termify::Vision

class TodoScreen < Column
  def initialize
    super(gap: 1) # an empty row between one child and the next
    @tasks = ["Buy tea", "Call Ada"]
    @field = TextField.new
    @list = List(String).new(@tasks)
    @help = Label.new("Enter: add  Tab: move  Delete: remove  Escape: quit")

    add(@field, size: 1) # the first view that can have the focus gets it
    add(@list)           # gets the rows that are left
    add(@help, size: 1)

    @field.on_submit do |text|
      next if text.blank?
      @tasks << text
      @list.items = @tasks # assign again after changing the array
      @field.text = ""
    end
  end

  # Gets the keys that the focused view left alone.
  def handle(event : Event) : Bool
    return false unless event.is_a?(Key) && event.name?(:delete)
    index = @list.selected_index
    return false unless index
    confirm("Remove #{@tasks[index]}?") do
      @tasks.delete_at(index)
      @list.items = @tasks
    end
    true
  end

  private def confirm(question : String, &yes : ->) : Nil
    box = Rect.new((bounds.width - 40) // 2, (bounds.height - 5) // 2, 40, 5)
    dialog = Dialog(Bool).new("Confirm", box, Label.new(question)) do |answer|
      yes.call if answer # nil when cancelled with Escape
    end
    dialog.button("Yes") { true }
    dialog.button("No", default: true) { false }
    add(dialog) # opens it; it removes itself when it closes
  end
end

App.run(TodoScreen.new) do |app|
  # Gets every event that no view handled.
  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
```

## How it works

1. **State, then drawing.** Change a view's fields and stop there. Every view is drawn
   again after each batch of events, and only the cells that differ are sent. There is no
   `invalidate`, `refresh` or `render` to call.
2. **Coordinates are local.** In `draw` and for the mouse, (0, 0) is the view's own
   top-left cell. `Rect.new(x, y, width, height)` places a child in its parent.
3. **The parent sets sizes.** A `Row` or a `Column` does it for you, and a `Group` in `layout`. A
   view with no bounds has no size, and shows nothing.
4. **A key goes** to the focused view, then to its parents, then Tab moves the focus, then
   to every view's `shortcut`, then to `App#on_event`. Return true to stop it.
5. **Never write to the terminal while the app runs**: no `puts`, `print`, `gets` or `p`.
   Draw it, or log to a file. `puts` before and after `App.run` is fine.
6. **Views change only on the app's fiber.** From another fiber use `app.post { ... }`.

## Layout

Put `Row` and `Column` inside each other. The sizes in a `Row` are widths, and in a `Column` heights.

```crystal
sessions = List(String).new(["Fix the parser", "Release notes"])
conversation = Label.new("Hello", wrap: true)
prompt = TextArea.new

chat = Column.new(gap: 1)
chat.add(ScrollView.new(conversation, follow: true))
chat.add(ScrollView.new(prompt, max_height: 6), size: :fit) # grows with its text

body = Row.new(gap: 1)
body.add(sessions, size: 25.percent, min: 16)
body.add(chat)
```

| `size:` | The child gets |
|---|---|
| `3` | That many columns or rows |
| `25.percent` | That share of the whole |
| `:fit` | What it would like. A `List` and a text field in a `Row` have no wish, and fill |
| `:fill`, or left out | An equal share of what is left |

For a form, use a `Grid`. Its columns line up, and take the same sizes:

```crystal
name = TextField.new
notes = TextArea.new
subscribed = CheckBox.new("Send news")

form = Grid.new(:fit, :fill, gap: 1, row_gap: 1)
form.add_row(Label.new("Name"), name)
form.add_row(Label.new("Notes"), notes, size: 4) # four rows high. Left out, it is :fit
form.add_row(nil, subscribed)                    # nothing in the first column
```

- `min: 16` keeps a child from getting less.
- When there is not room for all, the first are served first and the last are cut off.
- In a `ScrollView`, give each child of a `Column` the size `:fit`, and a `List` a number.
- `sessions.visible = false` hides a view, and gives its room to the others. Set it back to `true`, and
  the view is where and as it was. Any view has it.
- `form.enabled = false` fades a view and everything in it, and Tab, keys and clicks pass it over. A
  child disabled by itself stays so when the group is enabled again. A component of your own needs no
  code for this.
- A dialog added to a `Row` or `Column` keeps its own place, on top.
- `Deck` shows one of several views, such as sessions or pages. `deck.add(view)` adds a card, `deck.show(view)`
  shows it, `deck.card` is the one that shows, and `deck.focus` gives it the focus. The others keep their
  state, and can go on receiving text.
- For anything else, extend `Group` and write `layout`: see `references/component.md`.

## Controls

| Control | Make it | Callbacks | Read or set |
|---|---|---|---|
| `Label` | `Label.new("one\ntwo")`, `Label.new(long, wrap: true)` | | `text`, `width`, `height` |
| `TextField` | `TextField.new("text")` | `on_change { \|text\| }`, `on_submit { \|text\| }` | `text`, `keys`, `history`, `completion` |
| `TextArea` | `ScrollView.new(TextArea.new, max_height: 6)` | as `TextField` | as `TextField`. Several lines, as high as its text |
| `Button` | `Button.new("Save")` | `on_press { }` | `label`, `width` |
| `CheckBox` | `CheckBox.new("Wrap", ticked: true)` | `on_change { \|ticked\| }` | `ticked?`, `ticked=`, `width` |
| `List(T)` | `List(Item).new(items) { \|item\| item.name }` | `on_select { \|item\| }`, `on_choose { \|item\| }` | `items`, `selected`, `selected_index`, `select_row(index)` |
| `PullDown(T)` | `PullDown(Item).new(items) { \|item\| item.name }` | `on_change { \|item\| }` | `selected`, `selected_index`, `select_row(index)`, `width` |
| `ScrollView` | `ScrollView.new(content)`, with `min_height:`, `max_height:`, `follow: true` | | `scroll`, `scroll_to(row)`, `scroll_to_end` |
| `Window` | `Window.new("Title", rect, content)` | | `title`, `content` |
| `Dialog(T)` | `Dialog(T).new("Title", rect, content) { \|answer\| }` | the block of `new` | `button`, `close(answer)`, `cancel` |

- Write the type of the items, as in `List(String).new`. Crystal cannot work it out for an
  instance variable.
- Setting a value from code does not call its callback. Only the user's changes do.
- Arrows and clicks in a `List` select, and call `on_select`. Only Enter chooses.
- A `ScrollView` scrolls anything that defines `height_for`, as `Label` does. So does a
  `Column` of such views. A `List` scrolls by itself.
- `MarkdownView` shows Markdown, with code highlighted. It needs `require "termify/vision/markdown"` as well.
  Make it with `MarkdownView.new(source)`, and add text as it arrives with `append(text)`. `source` is all
  of it, for `app.copy`. Code and tables have a button that copies them. `on_copy { |text, route| ... }` is
  told, for a status line. The terminal can open web links by itself. To open links in the app, by a click or
  Enter, set `on_link { |url| ... }`, and check `url` first, since the text may come from anybody.
  `on_point_link { |url| ... }` is told where the link under the pointer goes, or nil. Put it in a `ScrollView`, with `follow: true` for text that arrives.
- `Fold` has a title that opens and closes a view beneath it: `Fold.new("Thinking", body)`. `title` and
  `note`, a short text at the right end, can change at any time. Set `open`, and `on_toggle { |open| ... }`
  is told when the user changes it. In a `Column` give it the size `:fit`.
- `Group` holds other views. `Desktop` is a group for windows that overlap.
- There is no menu, tab bar or table. Build those as views: see `references/component.md`.

## Keys and mouse

```crystal
def describe(event : Event) : String
  case event
  in Key
    return "quit" if event.char?('q')          # a character, no modifiers
    return "save" if event.char?('s', :ctrl)   # letters with Ctrl are lowercase
    return "back" if event.name?(:tab, :shift) # a named key
    "key #{event.code}"
  in Mouse  then "#{event.action} #{event.button} at #{event.x}, #{event.y}"
  in Paste  then event.text
  in Resize then "#{event.width} by #{event.height}"
  end
end
```

Names: `escape enter tab backspace insert delete home end page_up page_down up down left
right f1` to `f12`. Modifiers: `shift alt ctrl super`.

Ctrl-I is Tab and Ctrl-M is Enter on most terminals. macOS takes Ctrl with arrows, so offer
another key. Plain letters are typed into a focused `TextField`: in an app that has
one, use Ctrl or function keys for commands. A focused `TextField` also takes Ctrl with
`a b d e f h k u w y`, Ctrl-X while text is selected, and Alt with `b d f w`: avoid those, or
free one with `field.keys.delete(Key.new('d', :ctrl))`. Ctrl-C quits and Ctrl-Z suspends by
themselves. Selecting, copying and pasting in a `TextField` need no code. A `TextArea` takes
Ctrl with `j n p` as well. With a `history`, both take Ctrl-R. In one, Enter submits, and Shift-Enter, Alt-Enter or Ctrl-J starts a
new line.

## Mistakes that are easy to make

| Symptom | Cause |
|---|---|
| Nothing shows | No `bounds` were set. Set them in the parent's `layout` |
| A child has no size, though `initialize` set it from `bounds` | A view has no size until it is in a running app. Use `layout` |
| "can't infer the type of instance variable" | Give the type of the items: `List(String).new`. Or declare it, as in `@rows : Array(Button)`, when it is set from `map` or a block |
| "can't infer the type parameter T" for `Dialog` | Give the answer's type: `Dialog(Bool).new` |
| "No section 'x' is registered" | `Theme.register("x")` for your own component |
| Enter in a dialog does not press its default button | The focused `TextField` has `on_submit`, or the `List` has `on_choose`. Leave them out in a dialog |
| A list ignores a change to its array | Assign `list.items = array` again |
| The screen is garbled | Something wrote to the terminal: see rule 5 |

## Check your work

- `crystal build --no-codegen app.cr` finds errors in a few seconds. Do it after each edit.
- **Do not run the app from a tool or a script.** It waits for keys for ever, and without a
  terminal it raises `Session::NotATerminal`. Ask the user to run it.
- To see what a view draws, write a spec: `references/testing.md`.
- `include Termify::Vision` brings in short names such as `List`, `Key` and `Group`. If the
  app has its own, leave the `include` out and write `Termify::Vision::List`.
