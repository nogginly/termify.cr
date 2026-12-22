# Vision -- Implementation plan

Work under way, not design: updated as milestones finish, deleted when the last
one does. The design lives in the other documents in this folder.

Each milestone adds a demonstration, so that progress can be seen as well as
tested.

## Status

Milestone    |State      
-------------|-----------
M0 Groundwork|Done       
M1 Cells     |Done       
M2 Painting  |Done       
M3 Emission  |Done       
M4 Session   |Done       
M5 Input     |In progress
M6 Windowing |Not started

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
    M6["M6 Windowing<br/>App, views, focus, z-order"]

    M0 --> M1 --> M2 --> M3 --> T
    T -->|yes| M4 --> M5 --> M6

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
   vocabulary. Nothing uses it yet.
2. **Session.** `next_event`, a reader, suspend and resume, resize, and the demo.
   Decisions 7 to 14 below.

**Demo:** `events.cr` shows the last ten events decoded, live. Click, drag,
paste a multi-line block, resize the window.

### M6. Windowing

`App` event loop, view tree, focus and z-order.

**Demo:** `windows.cr`: two overlapping windows that can be focused, raised and
dragged with the mouse, each holding text with wide glyphs.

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
   one per milestone.
6. **This plan** lives here, beside the design, until Vision is done.
7. **Receiving events.** `session.next_event(timeout = nil)`, on the app's own
   fiber. Resizes and suspends happen inside it, between frames, so the surface
   never changes size while it is being drawn.
8. **Ctrl-C and Ctrl-Z.** Under CSI u they arrive as input and raise no signal, so
   the session handles both itself, the same way on every terminal.
   `Session.open(control_keys: false)` delivers them as keys instead.
9. **Raw mode.** `enter_raw_input(all_keys: true)` also turns off signal keys, flow
   control and the translation of Enter to Ctrl-J. The default is unchanged.
10. **Lone Escape.** Taken as the Escape key after 50 ms, adjustable as
    `session.escape_timeout`.
11. **Negotiation.** CSI u is queried in the same round trip as mode 2026, with one
    DA1 for both. Paste and mouse are turned on without asking.
12. **Mouse.** Off unless asked for: `mouse: MouseTracking::None`, `Click`, `Drag`
    or `Motion`.
13. **The reader** reads a duplicate of the input's descriptor, and stops when it is
    closed. A spike confirmed on macOS and Linux that this ends a blocked read at
    once and leaves STDIN usable. `Terminal#query` must then use `read_byte`,
    because `read_char` fills the buffer even with `read_buffering` off, and
    stranded bytes would never reach the duplicate.
14. **Signal handlers.** A session that traps signals puts the previous handlers
    back when it closes.

Open: none.
