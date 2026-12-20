# Termify::Vision -- Design notes

Status: **design only, no code**. Settled decisions, their reasoning, and what is
still open. Written at the end of the 0.6.3 session so the reasoning survives.

Named for Borland's Turbo Vision, which got the layering right in 1990 on hardware
that gave it no room to be wrong. Its lesson, and this design's organising idea:
**the view hierarchy owns what to draw and knows nothing about when the terminal
finds out.**

Documents:

File                        |Covers                                   
----------------------------|-----------------------------------------
[protocol.md](./protocol.md)|Vocabulary versus conversation; `Session`
[cells.md](./cells.md)      |Geometry, cells and wide glyphs          
[emission.md](./emission.md)|Damage, spans, SGR state, frames         

Companion diagrams, kept alongside this file:

File                           |Shows                        
-------------------------------|-----------------------------
`vision_architecture.mermaid`  |Layers and their dependencies
`vision_emitter.mermaid`       |One frame, from scan to flush
`vision_cell_occupancy.mermaid`|Wide glyphs and orphan repair

Each is embedded in the document that discusses it, and kept alongside as a
standalone `.mermaid` file so it renders where embedded diagrams do not.

---

## 1. The whole thing at a glance

Two nodes carry a coloured border because they are the only places where a wrong
decision costs a rewrite rather than a patch. `Surface` is the seam: everything
above it produces cells, everything below consumes spans, and nothing above knows
a terminal exists. `Session` is the only component holding terminal state that
outlives a frame, the only one that must unwind under exception, and the thing
both the backend and the input decoder must consult before assuming anything.

`Markdown` appears with no edges at all. That is drawn deliberately -- see
section 2.

```mermaid
graph TD

    subgraph base["Termify base -- usable without Vision"]
        ANSI["Termify::ANSI<br/>sequence vocabulary<br/>constants and pure functions"]
        ANSIP["ANSI protocol sequences<br/>mouse, CSI u, paste,<br/>alt screen, sync output"]
        TERM["Termify::Terminal<br/>raw mode, console setup,<br/>size, cursor query"]
        MD["Termify::Markdown<br/>independent -- no link to Vision"]
    end

    subgraph proto["Vision -- session and protocol"]
        SESS["Session<br/>negotiate, then unwind<br/>in reverse on exit"]
        CAPS["Capabilities<br/>what the terminal admits to"]
    end

    subgraph geom["Vision -- geometry and cells"]
        RECT["Rect<br/>x, y, width, height<br/>half-open"]
        STYLE["Style<br/>fg, bg, attrs<br/>default colour is a value"]
        CELL["Cell<br/>char + Style"]
    end

    subgraph paint["Vision -- painting"]
        PAINTER["Painter<br/>text, borders, patterns"]
        SURF["Surface<br/>cells + prev + clip stack<br/>no damage tracking"]
    end

    subgraph emit["Vision -- emission"]
        SPANS["scan + coalesce<br/>compare vs prev, whole buffer"]
        SPAN["Span<br/>x, y, len, cells"]
        BACK["Backend<br/>begin_frame / end_frame"]
        SGR["SGR state<br/>emit only what changed"]
    end

    subgraph input["Vision -- input (phase 2)"]
        RAW["RawInput<br/>bytes from tty"]
        DEC["Decoder<br/>keys, mouse, resize, paste"]
        EV["Event"]
    end

    subgraph win["Vision -- windowing (phase 3)"]
        APP["App<br/>event loop"]
        VIEW["View tree<br/>draw / handle"]
        FOCUS["Focus + z-order"]
    end

    ANSI --- ANSIP
    ANSIP -->|phrases| SESS
    TERM -->|raw mode, queries| SESS
    SESS --- CAPS
    CAPS -.->|degrade politely| BACK
    CAPS -.-> DEC

    RECT --> SURF
    STYLE --> CELL --> SURF

    PAINTER --> SURF
    SURF --> SPANS --> SPAN --> BACK
    SGR --> BACK
    SESS -->|frame sync| BACK
    BACK --> OUT([output IO])

    SESS --> RAW --> DEC --> EV --> APP
    APP --> VIEW --> PAINTER
    FOCUS --> VIEW
    APP -->|one frame per loop| SURF

    classDef seam stroke:#c47f00,stroke-width:3px
    classDef quiet stroke:#7a7a7a,stroke-width:1px,stroke-dasharray:4 3
    class SURF,SESS seam
    class MD quiet
```

---

## 2. Placement

`Vision` lives inside the termify shard, built on `ANSI` and `Terminal`. It has
**no relationship to `Markdown`**, and the absence is deliberate rather than an
oversight -- a user may want only ANSI and Terminal, only Markdown, or only
Vision.

An earlier sketch had markdown render into the grid, which would have meant
parsing back the escape sequences Termify had just generated -- round-tripping
through a serialisation we control, which works and then quietly rots. If
markdown-in-a-window is ever wanted, `InlineRenderer#runs` already yields text
plus style, which is a cell in all but name, and a `RunPainter` is a small
addition at the edge. Designing that seam now, for a use case nobody has, would
be paying for it twice.

---

## 3. Open questions

**Does `cursor_row` get injectable IOs?** Every session query is
write-a-request, read-a-reply -- CSI u and DEC 2026 included -- and `cursor_row`
is the existing instance of that shape. It currently has no specs at all for the
three failure modes fixed in 0.6.3, because it reaches for `STDIN`/`STDOUT`
directly, so a spec would exercise different halves on a laptop and in CI. This is
also what blocks `SubScroller`'s specs, which is why the two are one piece of
work. Whatever is chosen becomes the pattern for the session layer.

**A real timeout.** A terminal that receives a query and never answers still
blocks, because `with_raw_input` sets `VMIN` 1 and `VTIME` 0. A timeout means
changing that contract, which `SubScroller` also depends on.

**Module layout and naming** beyond `Termify::Vision`.

---

## 4. Build order

1. `Terminal` query injection and `SubScroller` testability -- the input path's
   foundation, already a SCOPE item, and the pattern everything else inherits.
2. `Rect`, `Style`, `Glyph`, `Cell`, `Surface`, `Painter`, with specs. No terminal
   involved, so all of it is testable in memory.
3. `Backend` and the SGR state machine -- the first point anything appears on a
   screen.
4. `Session`: negotiation, capabilities, teardown stack, synchronised output.
5. Input: raw bytes, decoder for keys, mouse, resize, paste; `Event`.
6. Windowing: `App` event loop, view tree, focus and z-order.

Each layer is genuinely independent of the next. Naming should be settled before
step 2, since renaming across a thousand lines later is tedious.

---

## 5. Prototype defects, as design constraints

The `term_ui` prototype's bugs are worth keeping because each one is a constraint
in disguise. Beyond the RLE, SGR and flush issues in [emission](./emission.md):

- `put_string` had no empty-clip guard while its five siblings did -- the
  inconsistency was the tell.
- `resize` left `@dirty` holding coordinates from the old geometry, so the next
  diff could index past the end of the new buffer. `full_repaint!` replaces this.
- `@dirty` never cleared when a frame changed nothing, so touching cells and
  writing back identical values grew the dirty rect monotonically forever.
- `Color.from_rgb` was a stub with hardcoded indices where the grayscale ramp
  should be. Colour quantisation bugs are nearly impossible to spot by eye and
  need specs.
- The design doc claimed truecolor support the `Color` type could not represent.
