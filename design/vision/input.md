# Termify Design -- Vision: input

Part of the [Vision design](./README.md).

---

## 1. Events

`Event` is a union of four small structs: `Key`, `Mouse`, `Paste` and `Resize`. A
`case event` with `in` branches makes the compiler insist that each is handled.
The cost is that adding a kind breaks such code, which is acceptable while Vision
is experimental. One struct with a `kind` and mostly empty fields would never
break, and never help.

`Key` holds a character or a `Key::Name`, and `Modifiers`. A letter typed plainly
keeps its case and has no modifier; with Alt or Ctrl it is lowercase, and Shift is a
modifier. Terminals differ in how they report Alt-Shift-A, so one form is chosen
and both are decoded to it. `char?` and `name?` match modifiers exactly: Ctrl-Q is
not `q`.

`Key` holds one code point, not one `Glyph`. A cluster of several code points
arrives with no mark of where it ends, so only code that holds the text being
edited can join them.

---

## 2. The decoder

`Decoder` turns bytes into events and **touches no IO and no clock**. Bytes go into
`feed`; events come out. A sequence, character or paste cut across two reads is held
until the rest arrives, so a caller may pass whatever a read returned. A spec is a
string and the events it should give.

Two questions cannot be settled by bytes alone, and the decoder says so rather than
guessing:

State       |Question                                             |After enough silence
------------|-----------------------------------------------------|--------------------------------
`ambiguous?`|Is ESC the Escape key, or the start of a sequence?   |`resolve` gives the key
`pasting?`  |Is the end marker late, or never coming?             |`resolve` ends the paste as it is

The caller owns the clock, decides how long is enough, and calls `resolve`. Only
ESC, `ESC [` and `ESC O` are ambiguous, since each is also a key press (Escape,
Alt-[ and Alt-Shift-O). `ESC [ 1 ; 5` is not: nobody typed that, so it waits for
its end however slow the line.

```mermaid
graph TD
    GROUND["Ground"]
    ESCAPE["Escape<br/>ambiguous"]
    CSI["Csi<br/>ambiguous while empty"]
    SS3["Ss3<br/>ambiguous"]
    UTF8["Utf8"]
    PASTE["Paste"]

    GROUND -->|ESC| ESCAPE
    GROUND -->|"first byte of several"| UTF8
    UTF8 -->|"last byte: Key"| GROUND
    ESCAPE -->|"["| CSI
    ESCAPE -->|O| SS3
    ESCAPE -->|"other: Key with Alt"| GROUND
    CSI -->|"final letter: Key, Mouse or dropped"| GROUND
    CSI -->|"200 ~"| PASTE
    SS3 -->|"any letter: Key or dropped"| GROUND
    PASTE -->|"ESC [ 201 ~: Paste"| GROUND

    classDef seam stroke:#c47f00,stroke-width:3px
    class ESCAPE,CSI,SS3 seam
```

**A sequence that means nothing is dropped whole.** Taking its bytes as typing is
how `[12;1R` ends up in a text field. A sequence cut short is dropped too, and the
byte that cut it starts afresh, so one lost byte costs one key.

`Resize` is the one event with no bytes behind it.

---

## Appendix A -- Deliberately unsupported

Not supported                               |Why
--------------------------------------------|-----------------------------------------------------------------------------------------------------
Telling Ctrl-I from Tab without CSI u       |They are the same byte. So are Ctrl-M and Enter, and Ctrl-[ and Escape.
F3 with modifiers in the older encoding     |`ESC [ 1 ; 5 R` is also a cursor position report. Plain F3 works, and terminals with CSI u send `13 ~`.
Mouse reports without SGR coordinates       |The older forms cannot count past column 223 or are not marked as sequences. Tracking always asks for SGR.
Telling keypad keys from ordinary ones      |Few terminals report the difference. A keypad 1 is `1`.
Key releases, media keys, F13 and above     |Never requested, or without a use so far.

---

## Appendix B -- Traps

**Symptom: Ctrl-C does nothing, but only on some terminals.** With CSI u on, the
terminal sends `ESC [ 99 ; 5 u` where it used to send byte 3, so the kernel never
sees a signal key. Whoever turns CSI u on must handle Ctrl-C and Ctrl-Z as input.

**Symptom: an arrow key types `[A`.** ESC was resolved as the Escape key before the
rest of the sequence arrived. The caller's timeout is too short for the line.
