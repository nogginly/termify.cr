# Vision -- Implementation plan

Work under way, not design: updated as milestones finish, deleted when the last
one does. The design lives in the other documents in this folder.

Each milestone adds a demonstration, so that progress can be seen as well as
tested.

## Status

Milestone    |State     
-------------|----------
M0 Groundwork|Done      
M1 Cells     |Done      
M2 Painting  |Done      
M3 Emission  |Done      
M4 Session   |Done      
M5 Input     |Done      
M6 Windowing |Done      
M7 Controls  |Skill next

## The rule for demonstrations

Each milestone ends with a sample under `samples/vision/`, run as
`ops run samples/vision/<name>.cr`, and an entry in `DEVELOPMENT.md`. A demo shows
what specs cannot: that it looks right on a real terminal. Specs remain the proof;
demos are the evidence a person can see.

Until a backend exists, demos print a surface as **plain text**. That is not a
stopgap: the same text dump is what specs compare against, whole, so that
assertions are about the entire grid rather than one cell of it.

```mermaid
graph TD
    M0["M0 Groundwork<br/>naming, layout, Terminal#size"]
    M1["M1 Cells<br/>Rect, Style, Glyph, Cell, width table"]
    M2["M2 Painting<br/>Surface, Painter, orphan repair"]
    M3["M3 Emission<br/>scan, Span, SGR state, Backend"]
    T{{"Query timeout settled?"}}
    M4["M4 Session<br/>teardown stack, alt screen, sync output"]
    M5["M5 Input<br/>keys, mouse, resize, paste"]
    M6["M6 Windowing<br/>App, views, focus, windows, modals"]
    M7["M7 Controls<br/>text cursor, field, button, list"]

    M0 --> M1 --> M2 --> M3 --> T
    T -->|yes| M4 --> M5 --> M6 --> M7

    classDef seam stroke:#c47f00,stroke-width:3px
    class M2,M4 seam
```

The two bordered milestones contain the design's two seams, `Surface` and
`Session`. They are where review effort goes.

---

## Milestones

### M0. Groundwork

1. Settle naming and file layout (decision 1 below).
2. Add `Terminal#size`, gated on the output alone, with environment and default
   fallbacks and `size_source` to say which answered.
3. Derive Windows console handles from the terminal's own IO, so `size` measures
   the right device.

**Demo:** `size.cr` prints columns, rows and source; resize the window and run it
again, or pipe it through `cat` to see the fallbacks.

### M1. Cells

`Rect` (half-open), `Style`, `Glyph` with its width table, `Cell` with occupancy.
Pure values, all in memory.

**Demo:** `widths.cr` takes a string and prints each glyph with its width and the
columns it occupies -- `aé漢字` and a combining mark make the point.

### M2. Painting

`Surface` (cells, `put_glyph` with orphan repair, a text dump) and `Painter`
(an area of the surface; text advancing by width, fills, borders, `within`).
`prev` and `full_repaint!` move to M3, where `present` first reads them.
A plain-text dump of the surface for specs and demos.

**Demo:** `paint.cr` paints overlapping bordered boxes, writes CJK across a clip
edge and over the halves of wide glyphs, and prints the grid. The repairs are
visible as blanks where half a glyph would have been.

### M3. Emission

`prev`, `full_repaint!` and `present` on `Surface`: scan against `prev`, coalesce
into `Span`s, write nothing for an unchanged frame. `SgrState` emits one combined
sequence per change, attributes off as well as on. `Backend` assembles a frame in
memory and writes and flushes it once. Writes to any `IO`. Reducing RGB to 256
colours moves to M4, where `Capabilities` can say whether it is needed.

**Demo:** `frames.cr` presents three frames to a memory `IO` and prints each
frame's bytes escaped and counted: a full first frame, a one-cell change, and an
unchanged frame that must show **0 bytes**. Then it presents the same frames to
the real terminal, so the result can be compared by eye.

### M4. Session

`Terminal#query` and `enter_raw_input`. `Capabilities` negotiates synchronized
output, ended by DA1, and takes truecolor from the environment; without it, RGB
is reduced to the 256-colour palette. `Session.open` takes a block, records raw
input, the alternate screen and the hidden cursor on an undo stack, and undoes
them in reverse on return, exception, SIGINT, SIGTERM or SIGHUP. Then release
0.8.0, as its own PR.

**Demo:** `bounce.cr` animates a box at 30 fps in the alternate screen, showing
bytes per frame in a corner. Ctrl-C, or an exception raised on a key press, must
return a clean shell: run `reset`-free, type, and see normal echo.

### M5. Input

In two PRs, the one exception to one per milestone:

1. **Decoder.** `Event`, a `Decoder` from bytes to events, and the `ANSI`
   vocabulary.
2. **Session.** `next_event`, a reader, suspend and resume, resize, and the demo.

**Demo:** `events.cr` shows the latest events decoded, live. Click, drag,
paste a multi-line block, resize the window.

### M6. Windowing

One PR for each step, each leaving something that works:

1. **Views.** `View`, `Group`, `EventRouter` and `App`: a full-screen application with
   focus and Tab. Demo `views.cr`.
2. **Windows.** `Desktop` and `Window`: overlap, raising, click settings, window keys.
   Demo `windows.cr`, which the remaining steps extend.
3. **Moving** a window by its title, and keeping it reachable.
4. **Resizing** a window by its corner, and moving and resizing by keyboard.
5. **Modals.**
6. **`App#post`**, to change views from another fiber.

**Demo:** `windows.cr`: overlapping windows that can be focused, raised and dragged
with the mouse, each holding text with wide glyphs. Then release 0.9.0, covering M5
as well, as its own PR.

### M7. Controls

Theming comes first, so that no control is written with its looks fixed:

1. **Theme.** Named sections of properties, which components look up as they draw. In
   one PR of two commits: `Look`, `Theme` and the painter, which change nothing seen;
   then windows, dialogs and `App.run` use them, and `windows.cr` switches themes.
2. **Theme files** in JSON, with a schema. `windows.cr` takes one as an argument.
3. **Controls.** They offer callbacks, so that an application need not subclass each
   one. In three PRs:
   1. The visible text cursor and `TextField`. Demo `fields.cr`.
   2. `Button`, `CheckBox`, and buttons that a dialog places itself.
   3. `List`. Demo `files.cr`.

   Later, and not urgent:
   - More editing keys in `TextField`, such as moving and deleting by words.
   - Symbols in a theme, such as the `x` of a check box, once somebody needs them.
   - A pull-down list: one row that opens a `List` and closes when a row is clicked.
4. **A skill** that teaches an AI assistant to build applications and components with
   Vision, for users of the shard. It comes last, because the theme and the controls
   change how both are built. It explains use and links to these documents for the
   reasons. Its examples come from `samples/vision/`, which `ops test` compiles.

---

## Decisions

Decided:

1. **Naming and layout.** Everything under `Termify::Vision`, one file per type in
   `src/termify/vision/`, **not** required by `src/termify.cr`. Users opt in with
   `require "termify/vision"`, so a Markdown-only user compiles none of it.
2. **Colour in `Style`.** Reuse `ANSI::Color`: `Colorize::ColorANSI::Default` is
   the terminal's own colour, and `Color256` and `ColorRGB` cover the rest.
   Quantising RGB to 256 for terminals without truecolor is a `Backend` concern,
   in M3.
3. **Query timeout.** A `read_timeout` on the input bounds each reply, 1 second
   by default, and `with_raw_input` is unchanged. A spike confirmed it on macOS
   and Linux; Windows is untested and recorded in `SCOPE.md`. Replies arriving
   after a timeout are handled in M4 by reading through the DA1 reply.
4. **Width table source.** A generator script in `scripts/`, run by hand, its
   output committed with the Unicode version recorded in it.
5. **Releases.** None until M4, then 0.8.0 with Vision marked experimental, then
   one per milestone, except that 0.9.0 covers both M5 and M6.
6. **This plan** lives here, beside the design, until Vision is done.
7. **Input.** Events come from `session.next_event(timeout = nil)` on the
   application's fiber, and the screen changes only there. The session acts on
   Ctrl-C and Ctrl-Z itself unless told not to. CSI u is queried; paste and the
   mouse are not. The mouse is off unless asked for. The reasoning is in
   [input](./input.md) and [protocol](./protocol.md).
8. **Clicking a window** that is not in focus always raises and focuses it first. A
   setting on `Desktop`, on by default, also passes the click to the component under
   it. The title bar always gets it, so a window behind can be dragged in one motion.
9. **Tab** stays within the focused window. Keys that move between windows are
   settings of `Desktop`, and nil disables them. They work wherever the focus is.
10. **A desktop's own components** sit beneath its windows and can have the focus. No
    window is then in focus, and the window keys return to the last one that was.
11. **Off-screen windows.** A window keeps the position it was given. Where it shows
    is worked out from that and the screen's size, keeping part of the title in
    reach, so a window moved by a shrinking terminal returns when it grows. Only
    dragging changes the stored position.
12. **The mouse stops at a window**, so a click on its empty space never reaches a
    window behind.
13. **A modal** takes all input: clicks and the wheel outside it are consumed, window
    keys do nothing, and keys it leaves unhandled go no further. Drawing and
    `App#post` carry on behind it. Closing it restores the focus and calls back with
    its answer. Modals stack.
14. **Theming.** A theme maps section names to partial styles, with further ones for
    states such as focused. For each property a component takes the state's value, then
    the section's. A colour set by neither is that of the nearest container that paints
    a background; an attribute set by neither is off. There are no selectors. The
    reasoning is in [theming](./theming.md).
    - Themes are defined in code, and a JSON file may override them. JSON gives a schema
      to check a file against and leaves no doubt about how a value is read.
    - Components register their sections and defaults, so an application's own work as
      the built-in ones do.
    - The painter carries the theme, so a window can give its contents another.
    - A property is on, off or not set, so a state can turn off what its section turns
      on. The Markdown stylesheet cannot.
    - Colours are those seen: `reverse` exchanges what was there before it, not what is
      set with it or after it.
    - Borders are included, and symbols may be later. Sizes and positions belong to
      `layout`.
    - The defaults use the terminal's own colours.
    - In a file, a section's states are under a `states` key. Mistakes are reported and
      the rest is used, and a colour that cannot be read shows as white on magenta.
15. **The text cursor** is the terminal's own. The focused view says where it goes, and
    `App` asks it after each time everything is drawn.
16. **A click presses a button on release**, if the pointer is still on it, so that a
    press can be abandoned by sliding off.
17. **Dialogs vary by content**, not by subclass. A button's block returns the answer,
    and nil keeps the dialog open. Enter goes to the default button unless the focused
    view takes it, and the button is marked as the default only while that is so.
18. **In a list**, keys and clicks select, and only Enter chooses.

Open:

1. **The skill:** where it lives in the repository, and how a user of the shard installs
   it. One skill for both applications and components is suggested, not settled.
