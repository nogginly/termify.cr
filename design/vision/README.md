# Termify::Vision -- Design notes

Status: **experimental**. Windowing, themes and a first set of controls
are built: labels, text fields, buttons, check boxes and lists. These
documents hold the settled decisions, their reasoning, and what is still open.

Named for Borland's Turbo Vision, which got the layering right in 1990 on hardware
that gave it no room to be wrong. Its lesson, and this design's organising idea:
**the view hierarchy owns what to draw and knows nothing about when the terminal
finds out.**

Documents:

File                          |Covers                                   
------------------------------|-----------------------------------------
[protocol.md](./protocol.md)  |Vocabulary versus conversation; `Session`
[cells.md](./cells.md)        |Geometry, cells and wide glyphs          
[emission.md](./emission.md)  |Damage, spans, SGR state, frames         
[input.md](./input.md)        |Events, the decoder, `Session#next_event`
[windowing.md](./windowing.md)|Views, focus, windows, routing, `App`    
[theming.md](./theming.md)    |Sections, looks, states, what is drawn on
[controls.md](./controls.md)  |The text cursor, fields, buttons, lists  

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
        CELL["Cell<br/>Glyph + Style + occupancy"]
    end

    subgraph paint["Vision -- painting"]
        PAINTER["Painter<br/>an area of the surface<br/>text, fills, borders"]
        THEME["Theme<br/>sections and states to looks"]
        SURF["Surface<br/>cells + prev, orphan repair<br/>no damage tracking"]
    end

    subgraph emit["Vision -- emission"]
        SPANS["scan + coalesce<br/>compare vs prev, whole buffer"]
        SPAN["Span<br/>x, y, len, cells"]
        BACK["Backend<br/>begin_frame / end_frame"]
        SGR["SGR state<br/>emit only what changed"]
    end

    subgraph input["Vision -- input"]
        RAW["InputReader<br/>bytes from tty, on its own fiber"]
        DEC["Decoder<br/>keys, mouse, paste"]
        EV["EventQueue<br/>Session#next_event"]
    end

    subgraph win["Vision -- windowing"]
        APP["App + EventRouter<br/>event loop"]
        VIEW["View, Group, Window, Dialog, Desktop<br/>draw / handle"]
        FOCUS["Focus + z-order"]
        CONTROLS["TextField, Button,<br/>CheckBox, List<br/>views that report to a block"]
    end

    ANSI --- ANSIP
    ANSIP -->|phrases| SESS
    TERM -->|raw mode, queries| SESS
    SESS --- CAPS
    CAPS -.->|degrade politely| BACK
    CAPS -.-> DEC

    RECT --> SURF
    STYLE --> CELL --> SURF

    THEME -->|styles| PAINTER
    PAINTER --> SURF
    SURF --> SPANS --> SPAN --> BACK
    SGR --> BACK
    SESS -->|frame sync| BACK
    BACK --> OUT([output IO])

    SESS --> RAW --> DEC --> EV --> APP
    APP --> VIEW --> PAINTER
    FOCUS --> VIEW
    CONTROLS --> VIEW
    FOCUS -->|where the cursor goes| SURF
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

Everything is in `Termify::Vision`, one file per type in `src/termify/vision/`.
`src/termify.cr` does not require it: users opt in with `require "termify/vision"`,
which loads `ANSI` and `Terminal` with it, so a Markdown-only user compiles none of
Vision. Specs mirror the layout in `spec/termify/vision/`; samples live in
`samples/vision/`.

---

## 3. Open questions

None at present.

---

## 4. Build order

Each layer is genuinely independent of the next, so they are built bottom-up,
one at a time. The order, its milestones and how each is demonstrated are in
[PLAN.md](./PLAN.md) while the work is under way.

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
