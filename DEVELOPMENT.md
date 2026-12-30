# Termify Development

## Dependencies

1. Make sure you have `ops` installed, in one of the following ways:
 - as a gem via `gem install ops_team` or
 - as a tool via `brew tap nickthecook/crops && brew install ops`
2. If you not using macOS, or a Linux that uses `apt`, please [install Crystal](https://crystal-lang.org/install/)

## Getting started

Command                             |Description                                                                       
------------------------------------|----------------------------------------------------------------------------------
`ops up`                            |Gets everything setup including `crystal` via `apt` or `brew` if applicable.      
`ops build-debug` (or `build`, `bd`)|Make a debug build of `benchmark` sample, in `bin/debug` folder.                  
`ops build-release` (or `br`)       |Make a release / production build of `benchmark` sample,  in `bin/release` folder.
`ops lint`                          |Run `ameba` on the source code                                                    
`ops test`                          |Run `crystal spec`, check the Vision skill, lint, and build the samples           
`ops test_skill`                    |Check that the examples in the Vision skill compile                               
`ops clean`                         |Remove debug and release build files                                              
`ops wipe`                          |In addition to cleaning, remove all compiler caches                               

### Build and run for development

Use `ops run samples/<SOURCEFILE>` to compile and run the specific source.

### Build to run later

Run `ops build-release` to make a release build in the `bin/release/` folder

Run `ops build-debug` to make a debug build in the `bin/debug/` folder

## Samples

### `samples/md2term`

This is a simple test app that reads a given Markdown file and renders it using Termify.

```sh
crystal run samples/md2term.cr -- YOURMARKDOWNFILE.md
```

### `samples/scrollcat`

This is a simple test app that reads a given Markdown file and renders it within a mini scroll region. The following command uses a 10-line scrol region.

```sh
crystal run samples/scrollcat.cr -- README.md 10
```

### `samples/vision/size`

Prints the terminal's size and which source answered: the device, `COLUMNS` and
`LINES`, or the default. Piping the output shows the fallbacks.

```sh
crystal run samples/vision/size.cr
crystal run samples/vision/size.cr | cat
```

### `samples/vision/widths`

Splits a string into glyphs and prints each with its width and the columns it
occupies. The default string shows a combining accent folded into one glyph, one
that cannot be folded, wide characters, and a ZWJ emoji sequence cut to its first
emoji.

```sh
crystal run samples/vision/widths.cr
crystal run samples/vision/widths.cr -- "your text"
```

### `samples/vision/paint`

Paints overlapping bordered boxes into a surface and prints it as plain text: CJK
text cut at a box's edge, and a wide glyph half-overwritten. Each repair shows as
a blank where half a glyph would have been, and every line stays the full width.
Then the same box twice on a narrow surface, hanging off its left and right edges:
it must be cut off, not slide or shrink.

```sh
crystal run samples/vision/paint.cr
```

### `samples/vision/frames`

Presents three frames: a full first frame, a one-cell change, and no change. It
shows each frame's bytes escaped, then plays the same frames on the terminal. The
unchanged frame must write 0 bytes.

```sh
crystal run samples/vision/frames.cr
```

### `samples/vision/bounce`

Bounces a box around the alternate screen at about 30 frames a second, showing
the last frame's size in bytes. `q` quits, `x` raises an exception, and Ctrl-C
interrupts; each must leave a clean shell that echoes normally. Ctrl-Z suspends
to a clean shell too, and `fg` carries on. Resizing keeps the box inside.

```sh
crystal run samples/vision/bounce.cr
```

### `samples/vision/events`

Shows the latest events, decoded, as they arrive: type, click, drag, use the
wheel, paste several lines, resize the window. Ctrl-Z and `fg` must bring back a
complete picture. With `motion`, every mouse movement is reported.

```sh
crystal run samples/vision/events.cr
crystal run samples/vision/events.cr -- motion
```

### `samples/vision/views`

A full-screen application of three counters, with no windows. Tab and clicks move the
focus, shown by a double border; the arrows change the focused counter, and the wheel
the one under the pointer. Clicking the label must focus the counter beneath it.

```sh
crystal run samples/vision/views.cr
```

### `samples/vision/windows`

Four overlapping windows above a status bar. Clicking a window raises it, and F6 and
Shift-F6 visit them in turn. With click-through off (`c`), the click that raises a
window must not also tick a box in it. With the focus on the status bar's button no
window has a double frame, and F6 returns to the last that did.

Dragging a title moves a window. Half off the left edge its text must be cut off, not
slide, and some of the title must stay in sight at every edge. Shrinking the terminal
moves windows into reach, and enlarging it puts back those not dragged meanwhile.

Dragging the bottom right corner resizes a window. `m`, pressed once, gives it a heavy
frame: arrows then move it and Shift with arrows resizes it, until Enter accepts or
Escape puts it back.

A button acts when the mouse is released, and not at all if the pointer has slid off.

`q` opens a dialog. Nothing behind it may react to clicks or keys, F6 included. Its
"about" button opens another on top, which Escape must not close; each one closed gives
the focus back to what had it, the button on the status bar too.

`t` switches between three themes. In turbo, no text may have the terminal's own
background behind it, and the focused button is white on green. Mono uses no colours: its
dialogs are reversed, and the focused button in one shows as normal text.

Given a theme file, it starts with that. Copy `night.json` and misspell the window's
background: every window must turn white on magenta, and the mistake must be listed, with
its line, once the sample has quit.

The text in the window with 漢字 must wrap again as that window is resized, and never
through a wide character.

The Download bar is moved by another fiber. It must keep moving behind a dialog, during
a drag, and while a window is being arranged.

```sh
crystal run samples/vision/windows.cr
crystal run samples/vision/windows.cr -- samples/vision/night.json
```

### `samples/vision/fields`

Three text fields in a window. The terminal's cursor must be a bar, and as it was before once the
program has quit, or is stopped with Ctrl-Z. It must be in the focused one, move by
whole characters over the wide text and the combined emoji, and follow the window as it is
dragged. Enter opens a dialog, which must hide the cursor until it closes. The narrow
field must scroll. The fields must begin in the same column, and the wide ones follow the width of the
window.

Alt-B, Alt-F and the arrows with Alt or Ctrl must move by words in the narrow field,
Alt-Backspace and Ctrl-W delete them, and Ctrl-Y put them back, in another field too. On macOS
the terminal must be set to send Option as Alt or Esc.

Shift with the arrows, and with Alt or Ctrl as well, must select in the narrow field, and so must
dragging, past its edge too. Either way, dragging takes the characters at both ends. The cursor
must be hidden while text is selected. Alt-W and releasing the button must copy, and Ctrl-X cut. Tab must
end the selection, and Ctrl-C the program.

The list of sizes must open over what is beneath it, and above its field once the window has
been dragged to the bottom. A press elsewhere closes it, and returning does not open it.

Ticking Fixed must fade the size and its label, and Tab must pass over them. F2 must fade the whole
form, which then takes neither keys nor clicks, while the window can still be moved. F2 again must
bring all of it back but the size.

Ctrl-T asks for a title. Enter in the field must press OK, except when the field is
empty. OK is bold until Cancel has the focus, when Enter must press that instead.

```sh
crystal run samples/vision/fields.cr
```

### `samples/vision/files`

Lists the files in a directory. Arrows and clicks must both change the line at the bottom,
and only Enter must open a directory. The wheel scrolls away from the selected row, and
the next arrow key returns to it. `g` opens a list in a dialog, where Enter must press Go.

```sh
crystal run samples/vision/files.cr
crystal run samples/vision/files.cr -- some/directory
```

### `samples/vision/scroll`

A conversation that is streamed in, and a form higher than its window. The conversation must
follow the new text, stay put once scrolled up, and follow again at the end. In the form, Tab
must bring each field into sight, and the wheel must go on to the form when the list in it
has reached its end.

F2 hides the form and shows it again, as it was. Hidden while a field in it has the focus, it must
give that to the conversation, and have it again when it returns.

```sh
crystal run samples/vision/scroll.cr
```

### `samples/vision/assistant`

The shape of an assistant, with made-up answers: sessions in a list, and one that is open.
With `samples/vision/night.json` as its argument, the marks of what opens must be triangles.

Send anything. `Thinking` must appear closed, with its note changing from `...` to a time, then `Tools`, then the
answer. Open `Thinking` while it is still arriving, with a click, or Shift-Tab and Enter: its title must stay in sight,
until the text that follows fills the view and moves it up.
Open `Tools`, and each tool in it.

Send `agent`. A session with a star must appear in the list and go on writing while another is open. Once
opened, it must show the end of what it has written, and lose its star. Type half a prompt, open another
session and return: the prompt must be as it was.

Send `run`. The question must take the place of the prompt in that session, and the others must still
work. It must be there on returning.

F2 must give the room of the list to the session, and F8 close the one that is open and open the next. Make
the terminal narrow and wide again: the list must stay at least 16 columns wide.

```sh
crystal run samples/vision/assistant.cr
```

### `samples/vision/markdown`

Markdown that arrives a few characters at a time. A block must show from its first character on, code must have
its colours as it comes, and nothing above the last block may move. `t` changes the theme, also halfway.
Scrolled up, the text must stay where it is as more arrives. Resize the terminal: long lines of code must wrap
within their background, and rows of a list and a quote stay lined up. The table must
wrap its middle column, and below about 20 columns be cut off with a mark.

Move the pointer over a block of code: its button must light up. Click it, and paste somewhere: only the code must
arrive, without its fences or the indent of the list around it. The button must say `Copied` for two seconds, also
while text arrives, and then look as before. With Down, the links and buttons that show must light up in turn, and then the text
must scroll. The last row must say where the link under the pointer goes. The dishonest link must be followed by
`(example.com)`. Cmd-click or Ctrl-click on the schema: a terminal that can open links must show the page. With a file as argument, it shows that.

```sh
crystal run samples/vision/markdown.cr
```

### `samples/vision/prompt`

A prompt that grows upwards to six rows, and then scrolls. The cursor must always be in sight,
with a wrapped line, when what was sent comes back with Up, and when a drag goes past the edge.
Up again must go on to the one before, however many rows that has.
Down after that must bring back what was being typed. Given a file, it must know what was sent
the time before. Widen and narrow the window with
Ctrl-F5 or its corner: the text must wrap again, and the cursor stay at the same character.

Ctrl-R must open a search with the cursor in its field, and pick a message sent some time ago. Down,
once for each message since, must lead back to what was being typed. Escape must change nothing.
With `samples/vision/night.json` as its theme, the search must be purple, and the list of commands not.

Type `/`: a list must open above or below the prompt, wherever there is more room, with help beside
it. `./s` and Tab must offer files, and Tab again go down through the folders. `/quit` must need
one Enter.

Type `/hlep`, then correct it: it must go from red to green. A long path must stay cyan where it goes
on in the next row, and turn bold once it names a file.

Try Shift-Enter in each terminal. Where it submits, Alt-Enter or Ctrl-J must start a new line.

```sh
crystal run samples/vision/prompt.cr -- /tmp/prompt-history
```

### `samples/vision/clipboard`

Three texts to copy, and a field to paste them into. Each must arrive whole, the wide characters
too, and still be there to paste after the program has quit. The status line says how each was sent.

Try it in more than one terminal, on this machine and over SSH, and in tmux. Where the text does not
arrive, [the traps](./design/vision/clipboard.md#appendix-b----traps) say what to look at.

```sh
crystal run samples/vision/clipboard.cr
```

### `samples/test01`

This is a test app that has a Markdown string that it renders. I've been tweaking the Markdown to test aspects of the rendering.

```sh
crystal run samples/test01.cr
```

## Adding a component to Vision

How to write a component is in [the skill](./skills/termify-vision/references/component.md),
and is the same here as in an application. One that comes with Vision also needs:

1. **A file of its own** in `src/termify/vision/`. Add it to the list in
   `vision.cr`, or a spec fails. It must `require` the file of the class it extends, such as `./view`
   or `./pressable`.
2. **Its sections in the theme**, registered in that file, with defaults that use attributes
   and not colours, and any symbols it draws, one column wide and found in every font. Add them to `schema/vision-theme.json`, or a spec fails, and to the
   tables in `design/vision/theming.md` and the skill's `app.md`, which `ops test_skill`
   checks.
3. **Callbacks that report only what the user does**, and not what code sets.
4. **Every key it has no use for left alone**, so that Tab, Escape, default buttons and
   shortcuts still work.
5. **Specs that need no terminal**, comparing the whole of what is drawn, with wide
   characters among it.
6. **A demo** in `samples/vision/`, or a place in one, with a target in `shard.yml` and an
   entry above that says what must be seen.
7. **Its reasons in `design/vision/controls.md`**: what was decided, what was rejected, and any
   trap found on the way.
8. **A row in the table of controls** in the skill's `SKILL.md`.

If it is generic and directly beneath an abstract class, see the trap about `same?` in
`controls.md`.

## The skill for building with Vision

`skills/termify-vision` is for people who *use* the shard. It says how, and leaves the reasons
to `design/`. Smaller models read it too, so it names everything exactly, repeats what matters,
and does not send the reader through several files for one task.

The blocks of Crystal in each of its files are one program, from top to bottom. `ops test_skill`
compiles them, so a change to the API that breaks one is noticed. An error gives the line in
the Markdown.

## Contributions

See [README](./README.md)
