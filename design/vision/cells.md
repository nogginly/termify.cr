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

    START(["put_glyph(x, y, glyph)"]) --> CLIP{{"fits inside<br/>the clip?"}}
    CLIP -->|"no -- fully outside"| DROP(["write nothing"])
    CLIP -->|"partly -- a wide glyph<br/>straddles the edge"| HALF["write Blank instead<br/>half a glyph is worse<br/>than none"]
    CLIP -->|yes| ROOM{{"width 2 and<br/>x is the last column?"}}

    ROOM -->|yes| HALF
    ROOM -->|no| REPAIR["repair before writing"]

    REPAIR --> R1{{"target cell<br/>is a Continuation?"}}
    R1 -->|yes| FIXL["blank its Lead<br/>at x - 1"]
    R1 -->|no| R2
    FIXL --> R2{{"target cell<br/>is a Lead?"}}
    R2 -->|yes| FIXR["blank its Continuation<br/>at x + 1"]
    R2 -->|no| W
    FIXR --> W{{"glyph width?"}}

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

### Painting is a value, not a stack

`Surface#put_glyph` takes its clip as an argument, so the clip-edge rule sits next
to the repair it interacts with. Everything above it draws through a `Painter`: a
value holding the surface and an area of it, and the theme and colours to draw with
(see [theming](./theming.md)). Coordinates are relative to the area, and `within`
returns a new painter for a sub-area, limited to its parent. A view draws at (0, 0)
wherever it sits, and cannot draw outside itself.

A painter holds **two rectangles**: `area`, where the view is, and `clip`, the part
of it that shows. They differ when a view hangs over an edge. One rectangle, trimmed
to fit, would do both jobs only while everything is fully visible: trimming the left
edge moves (0, 0), so content slides sideways instead of being cut off, and a border
drawn around the trimmed size closes up into a smaller box.

A clip stack on `Surface` was the first design and was rejected: it is mutable
state shared by everything that draws, every push needs a pop that survives an
exception, and a forgotten pop clips the rest of the frame. Passing a value makes
nesting free and leaves nothing to restore.

### The glyph boundary is the irreversible part

**The storage type is not the decision. Whether text entry points segment is.**

If `put_string` walks graphemes and emits one grid unit per cluster, and
`Painter`, `Span` and the scanner all speak in those units rather than in `Char`,
then what a cell physically stores is one type's private business. If entry
points iterate `Char`, "one char, one unit" is baked into every loop in the
painting layer and changing it later is a rewrite.

So `Glyph` is a type of our own, wrapping one `Char`, and all text enters the
grid through `Glyph.each`. It normalises to NFC, which folds a letter and its
combining accent into one code point wherever Unicode has one; walks grapheme
clusters; and keeps each cluster's first code point. Control characters and
clusters that would occupy no column are skipped, so every glyph it yields has
width 1 or 2 and the painting layer never sees a zero-width glyph. Control means
`Glyph.control?`, the characters a terminal acts on. `Char#control?` also covers the
private use areas, and icons from Powerline and Nerd fonts would vanish.

Crystal's `String::Grapheme` is a **struct** with a single-codepoint fast path --
so a `Cell` holding one would stay flat and `prev` copyable. Two things argue for
not storing it anyway: it is flagged EXPERIMENTAL against an open issue, an
uncomfortable foundation for a type every other type embeds; and it supplies no
width, so a width table is needed regardless. It solves the combining-mark half
and none of the column half. `Glyph.each` uses `each_grapheme`, which carries the
same flag, for boundaries only: if it changes, one method changes.

Width table: East Asian Width `W` and `F` get 2, including the `@missing`
defaults that make unassigned CJK blocks wide. General categories `Mn`, `Me` and
`Cf` get 0, except U+00AD SOFT HYPHEN, which terminals show. Everything else gets
1, including spacing marks (`Mc`) and East Asian ambiguous characters -- which is
what terminals do, not what a literal reading of "combining mark" would suggest.
`scripts/generate_width_table.cr` builds `WidthTable` from `EastAsianWidth.txt`
and `UnicodeData.txt` for a given Unicode version, matching the version of
Crystal's own Unicode data, and records it in `UNICODE_VERSION`.

**Deliberately unsupported**, and to be written down as choices rather than
discovered as limits: ZWJ emoji sequences, flag pairs, skin-tone modifiers --
terminals themselves disagree, so there is no correct answer to implement -- and
a cell holding more than one codepoint. Each shows as its first code point: a ZWJ
family as its first person, a flag as its first regional indicator, an emoji with
a skin tone as the plain emoji.
