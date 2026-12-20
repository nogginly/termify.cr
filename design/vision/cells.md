# Termify Design -- Vision: cells

Part of the [Vision design](./README.md).

---

## 1. Geometry: half-open, not inclusive

`Rect` carries `x`, `y`, `width`, `height`. Derived `right` and `bottom` are
**exclusive**.

The prototype used inclusive `x1, y1, x2, y2`. Inclusive bounds are arguably more
elegant for a character grid -- half-open intervals suit gaps, and cells are
things, not gaps -- but that argument is about elegance in isolation. The
decisive argument is friction at every boundary: `Slice#[start, count]`, ranges,
`times`, every layout algorithm anyone ports, and every other TUI library speak
half-open. A codebase thinking in inclusive `x2` while its tools think in `count`
pays a plus-or-minus-one at every crossing, and those errors survive review
because each one looks locally plausible.

Storing `width`/`height` rather than deriving them also makes the empty rectangle
an honest zero instead of the prototype's `Rect2D.new(1, 1, 0, 0)` sentinel.

---

## 2. Cells and wide glyphs

`Cell` is a flat struct: a glyph, a `Style`, and an occupancy marker. Three
states matter:

- **Narrow** -- width 1, occupies its own column.
- **Lead** -- width 2, renders across two columns.
- **Continuation** -- no glyph of its own, the right half of a Lead.

Continuation is a *distinct state*, not a width-zero cell. You must be able to
ask "is this the right half of something?" and get a yes; encoding it as
width zero makes that indistinguishable from "is this a combining mark", which
works until someone types Vietnamese.

**The hard problem is not representing wide glyphs, it is repairing orphans.**
Overwrite the left half of a wide glyph and the right half must be blanked, or
the terminal renders half a glyph and every subsequent column on that line is off
by one. Overwrite the right half and the left must go too. That is a `Surface`
invariant enforced in `put_glyph`, on every write, at the lowest primitive that
touches a cell -- which is what makes it hold for code not yet written. Writing a
wide glyph over two others orphans a lead on the left and a continuation on the
right simultaneously: four blanked cells for one write.

Consequences downstream: `put_string` advances by width, never by one; a clip
boundary that would bisect a wide glyph paints a space instead, because half a
glyph is worse than none; **the span scanner may never begin a span on a
Continuation** and must extend left to its Lead, or the emitter emits a CUP onto
a column the terminal does not believe exists.

**Reassuring:** because every span is written after an absolute CUP, a
disagreement between our width table and the terminal's corrupts only the
remainder of that span; the next span repositions absolutely and repairs it. A
naive line-at-a-time renderer would drift for the rest of the screen. So an
imperfect width table costs a transient smear, not permanent misalignment, and a
good-enough table is worth shipping.

```mermaid
graph TD

    subgraph model["What a cell can be"]
        NARROW["Narrow<br/>glyph, width 1<br/>occupies its own column"]
        LEAD["Lead<br/>glyph, width 2<br/>renders across two columns"]
        CONT["Continuation<br/>no glyph of its own<br/>the right half of a Lead"]
        BLANK["Blank<br/>space + style<br/>what repair leaves behind"]
    end

    LEAD -.->|"always immediately<br/>followed by"| CONT

    START(["put_glyph(x, y, glyph)"]) --> CLIP{"fits inside<br/>the clip?"}
    CLIP -->|"no -- fully outside"| DROP(["write nothing"])
    CLIP -->|"partly -- a wide glyph<br/>straddles the edge"| HALF["write Blank instead<br/>half a glyph is worse<br/>than none"]
    CLIP -->|yes| ROOM{"width 2 and<br/>x is the last column?"}

    ROOM -->|yes| HALF
    ROOM -->|no| REPAIR["repair before writing"]

    REPAIR --> R1{"target cell<br/>is a Continuation?"}
    R1 -->|yes| FIXL["blank its Lead<br/>at x - 1"]
    R1 -->|no| R2
    FIXL --> R2{"target cell<br/>is a Lead?"}
    R2 -->|yes| FIXR["blank its Continuation<br/>at x + 1"]
    R2 -->|no| W
    FIXR --> W{"glyph width?"}

    W -->|1| WN["write Narrow at x"]
    W -->|2| WW["repair at x + 1 the same way,<br/>then write Lead at x<br/>and Continuation at x + 1"]

    WN --> DONE(["done"])
    WW --> DONE
    HALF --> DONE

    subgraph scan["Consequences downstream"]
        S1["scanner: a span may not<br/>begin on a Continuation --<br/>extend left to its Lead"]
        S2["emitter: write the Lead's glyph,<br/>skip the Continuation --<br/>the terminal advances two columns"]
        S3["put_string: advance by width,<br/>never by one"]
        S4["hit testing: a click on a<br/>Continuation belongs to its Lead"]
    end

    classDef trap stroke:#c47f00,stroke-width:3px
    class CONT,REPAIR,S1 trap
```

### The glyph boundary is the irreversible part

**The storage type is not the decision. Whether text entry points segment is.**

If `put_string` walks graphemes and emits one grid unit per cluster, and
`Painter`, `Span` and the scanner all speak in those units rather than in `Char`,
then what a cell physically stores is one type's private business. If entry
points iterate `Char`, "one char, one unit" is baked into every loop in the
painting layer and changing it later is a rewrite.

So: define a `Glyph` type of our own, route all text through segmentation now,
and let `Glyph` wrap a `Char` for the moment.

Crystal 1.21 has `String::Grapheme`, which is a **struct** with a single-codepoint
fast path -- so a `Cell` holding one stays flat and `prev` stays copyable, which
is better than first assumed. Three things argue for waiting anyway: it is flagged
EXPERIMENTAL against an open issue, an uncomfortable foundation for a type every
other type embeds; it supplies no width, so `EastAsianWidth` is needed
regardless; and the shard supports Crystal 1.19 onwards, so adopting it would
raise the minimum version. It solves the combining-mark half and none of the column half.

Width table: East Asian Wide and Fullwidth get 2, combining marks and ZWJ get 0,
everything else 1. A few hundred ranges from `EastAsianWidth.txt` and
`UnicodeData.txt`.

**Deliberately unsupported**, and to be written down as choices rather than
discovered as limits: ZWJ emoji sequences, flag pairs, skin-tone modifiers --
terminals themselves disagree, so there is no correct answer to implement -- and
a cell holding more than one codepoint.
