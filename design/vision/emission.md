# Termify Design -- Vision: emission

Part of the [Vision design](./README.md).

---

## 1. Damage: do not track it

**Scan the whole buffer every frame.** Compare each cell against the previous
buffer; that comparison is the only filter. No dirty rectangle, no dirty spans.

The performance argument is that cell counts make this irrelevant -- a 200x50
terminal is 10,000 cells, a 4K tmux session 75,000, and a struct comparison per
cell puts a full scan three orders of magnitude below the cost of writing the
frame's bytes down a pty.

**But the real argument is not about performance.** The prototype's dirty
rectangle never reduced its output by one byte. It narrowed the *scan*, then the
cell comparison found the actual differences -- exactly and independently. The
dirty rect was an index, not a gate.

So tracking damage buys a scan nobody needs, and charges an invariant every
drawing primitive must uphold forever. The failure when someone forgets is not a
crash or a slow frame: it is a cell that silently never updates, on some
terminals, sometimes, depending what else was drawn nearby. The full compare is a
ledger you cannot forget to sign -- draw anything, by any means, including
reaching into the cell slice directly, and the next frame is correct by
construction.

Manual damage tracking is also the "passes for the wrong reason" hazard in the
drawing layer: a spec asserting "the buffer contains an X at 5,5" passes whether
or not damage was recorded, so every drawing spec would need a companion
assertion, forever.

A new surface, and any surface after `resize` or `full_repaint!`, treats every
cell as changed, because the terminal's content cannot be trusted to match
`prev`.

Keep: the double buffer, which *is* the mechanism now; span coalescing in the
emitter, which genuinely reduces bytes; an allocation-free scan reusing a span
buffer across frames.

Add a **`full_repaint!` flag** for when `prev` is genuinely invalid rather than
merely stale -- resize, returning from the alternate screen, SIGCONT after
suspend. That flag is needed under any damage design, and it replaces the
prototype's resize bug rather than patching it.

**This decision is reversible.** Damage tracking is entirely internal to
`Surface`. If a profile ever shows the scan, reintroduce it behind an unchanged
API, with a working system to measure against. Spend design caution on the
irreversible decisions instead.

---

## 2. Emission

One frame, in order: scan versus `prev`; coalesce into spans; if no spans, emit
**nothing at all** -- not even a sync pair; otherwise `begin_frame`, emit, then
`end_frame` with a single flush; then copy cells into `prev`.

```mermaid
graph TD

    START(["App calls Surface#present(backend)"]) --> FULL{{"full_repaint?"}}

    FULL -->|"yes -- resize, SIGCONT,<br/>returned from alt screen"| INVAL["treat every cell as differing<br/>prev is not trustworthy"]
    FULL -->|no| SCAN

    INVAL --> SCAN["scan every row, every cell<br/>compare cell vs prev cell"]

    SCAN --> DIFFQ{{"cell differs<br/>from prev?"}}
    DIFFQ -->|no| BREAKRUN["end any open span<br/>a gap always breaks a run"]
    DIFFQ -->|yes| OPENQ{{"span open and<br/>adjacent to it?"}}

    OPENQ -->|yes| EXTEND["extend span by one cell"]
    OPENQ -->|no| NEWSPAN["close any open span,<br/>open a new one at this x"]

    BREAKRUN --> NEXT
    EXTEND --> NEXT
    NEWSPAN --> NEXT
    NEXT{{"more cells?"}} -->|yes| SCAN
    NEXT -->|no| ANY{{"any spans?"}}

    ANY -->|"no -- nothing changed"| SKIP(["emit nothing<br/>not even a sync pair"])
    ANY -->|yes| BEGIN["backend.begin_frame<br/>sync start if supported"]

    BEGIN --> PEN["reset pen state:<br/>cursor unknown, SGR unknown"]

    PEN --> EMIT["for each span"]
    EMIT --> CURQ{{"cursor already<br/>at span start?"}}
    CURQ -->|"yes -- previous span<br/>ended here"| SGRQ
    CURQ -->|no| CUP["emit CUP"]
    CUP --> SGRQ

    SGRQ{{"style same as<br/>last emitted?"}} -->|yes| WRITE
    SGRQ -->|no| SGRD["emit SGR difference<br/>turn attrs off as well as on"]
    SGRD --> WRITE["write the span's characters<br/>cursor advances implicitly"]

    WRITE --> MORE{{"more spans?"}}
    MORE -->|yes| EMIT
    MORE -->|no| END["backend.end_frame<br/>sync end, flush once"]

    END --> SWAP["copy cells into prev<br/>clear full_repaint"]
    SWAP --> DONE(["frame complete"])

    classDef trap stroke:#c47f00,stroke-width:3px
    class BREAKRUN,SGRD,END trap
```

`Span` carries `x`, `y`, a length and its own cells. **A gap always ends a span.**
This is not a rule to remember but a shape: the prototype's RLE bug was that a run
ended only when the next *changed* cell differed, so unchanged cells in the middle
were skipped without closing anything, and `count` ended up counting changed cells
while the backend read it as consecutive columns. Two cells changing to the same
value with a gap between them painted the wrong column and left the right one
stale. Spans make the old bug unrepresentable rather than fixed.

The **SGR state machine** sits beside the backend, not inside a per-cell emitter.
It tracks last-emitted style and emits only differences -- including turning
attributes *off*. The prototype emitted `\e[1m` and never `\e[22m`, so bold bled
into every subsequent delta; the buffer was right and the screen was wrong, the
worst kind of bug in a TUI. Resetting before every span also works and costs four
bytes per span forever; diffing costs nothing on the common path, where
neighbouring spans share a style.

**A link is part of the style.** `Style#link` is sent as OSC 8, by the same state machine, since it too stays on
until it is turned off. It is ended with the frame, so that nothing another program writes belongs to it. The
terminal joins the parts of a link that are drawn apart by their `id`, which is made from the address. Any character
in the address that is not printable ASCII is encoded, or it could end the sequence and be followed by commands.

**Track the pen position.** When one span ends exactly where the next begins,
writing the characters has already left the cursor there and the CUP is waste.

**One flush per frame.** The prototype called `io.flush` inside each per-cell
emitter *and* again at the end, so a 300-delta frame made 300 syscalls -- quietly
undoing the delta optimisation the whole design exists for.

**The empty-frame path matters more than it looks.** An idle app at 60Hz produces
no spans and must write nothing, or it writes to the terminal sixty times a
second forever -- invisible locally, very visible over ssh. Note this is also the
case the prototype's benchmark measured as an early return and reported as a
plausible number: a vacuous benchmark is a spec that passes for the wrong reason.

`Style` must carry a **default-colour value**, not just a palette index. The
prototype defaulted to black on white with no way to say "leave the terminal's own
background alone", which any partial-screen use needs. `ANSI::Color` already covers it:
`Colorize::ColorANSI::Default` is the terminal's own, and `Color256` and `ColorRGB` the
rest. A terminal without truecolor gets the nearest of the 256 palette colours for an RGB
one. `SgrState` does that as it emits, so cells keep the colour that was asked for.

---

## 3. The cursor

Drawing moves the terminal's cursor, so where it ends up is part of the frame.
`Surface#cursor` holds the place for it, or nil to hide it, and is compared with the last
frame as cells are. `App` sets it from the focused view: see
[controls](./controls.md#2-the-text-cursor).

- A frame with spans hides the cursor, draws, moves it to its place and shows it. Without
  the hiding, it would be seen darting about on a terminal that lacks synchronized output.
- A frame in which only the cursor moved sends that move, and nothing is hidden.
- A frame in which nothing changed still sends nothing.
- Hidden, it stays where drawing left it, since nobody can see it.
