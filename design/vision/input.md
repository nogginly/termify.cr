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

State       |Question                                          |After enough silence             
------------|--------------------------------------------------|---------------------------------
`ambiguous?`|Is ESC the Escape key, or the start of a sequence?|`resolve` gives the key          
`pasting?`  |Is the end marker late, or never coming?          |`resolve` ends the paste as it is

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

## 3. From the terminal to the application

```mermaid
graph TD
    TTY([terminal input])
    READER["InputReader, on its own fiber<br/>owns the decoder's clock"]
    CTRL{{"Ctrl-C or Ctrl-Z?"}}
    INT["interrupt the process group"]
    QUEUE["EventQueue<br/>events and notices"]
    SIGS["SIGWINCH, SIGTSTP, SIGCONT"]
    NEXT["Session#next_event<br/>on the application's fiber"]
    SCREEN{{"notice, or new size?"}}
    HANDLE["suspend, take the screen back,<br/>resize the surface: Resize"]
    APP(["application"])

    TTY --> READER --> CTRL
    CTRL -->|"Ctrl-C"| INT
    CTRL -->|"Ctrl-Z: notice"| QUEUE
    CTRL -->|"no: event"| QUEUE
    SIGS -->|notice| QUEUE
    QUEUE --> NEXT --> SCREEN
    SCREEN -->|yes| HANDLE --> APP
    SCREEN -->|"no: next event"| APP

    classDef seam stroke:#c47f00,stroke-width:3px
    class NEXT seam
```

**The screen changes only inside `next_event`.** A signal handler or the reader
never touches the surface; it leaves a notice, and `next_event` acts on it between
frames, on the fiber that draws. Otherwise a resize could shrink the surface
halfway through a frame. The price is that an application which never asks for
events cannot be suspended or resized. Ctrl-C still works there, because the reader
acts on it, as long as the application lets other fibers run.

**`Session#wake` makes `next_event` return nil**, from any fiber. It is how work that
is not input, such as a finished download, gets the attention of a loop that is waiting
for input. A wake-up that arrives while nothing is waiting is kept for the next wait.

**`Resize` means "draw everything again".** It is sent when the size changes, and
also after SIGWINCH or a suspend that left the size as it was. A window dragged
smaller and back has the same size and a damaged picture, and an application
blocked in `next_event` when `fg` arrives must wake to draw one.

The size is also compared on every call. That is how a resize is noticed on Windows
and with `trap_signals: false`, at the next event or timeout.

**The session handles Ctrl-C and Ctrl-Z itself, the same way on every terminal.**
Under CSI u they arrive as input and the kernel raises no signal. So raw mode turns
signal keys off everywhere and the reader acts on both, which leaves one path to
test. Little is lost: Crystal runs a trapped signal's handler on a fiber, so a loop
that never yields could not be interrupted before either. `control_keys: false`
delivers them as keys, for an editor that wants Ctrl-C to copy.

Ctrl-C becomes SIGINT to the process group, so whatever handles SIGINT decides what
follows: the session's own handler closes and exits. With no handler the process is
about to die, so the session closes first.

**The queue has no limit.** With a limit, a full queue must either block the
reader, which then misses Ctrl-C, or drop input, and one unbracketed paste is
thousands of keys. An application that never reads events pays in memory instead.

**The reader reads a duplicate of the input** and stops when the duplicate is
closed. A fiber left blocked on the input itself would take whatever was typed next,
in the shell or in an application that goes on to call `gets`.

---

## Appendix A -- Deliberately unsupported

Not supported                          |Why                                                                                                       
---------------------------------------|----------------------------------------------------------------------------------------------------------
Telling Ctrl-I from Tab without CSI u  |They are the same byte. So are Ctrl-M and Enter, and Ctrl-[ and Escape.                                   
F3 with modifiers in the older encoding|`ESC [ 1 ; 5 R` is also a cursor position report. Plain F3 works, and terminals with CSI u send `13 ~`.   
Mouse reports without SGR coordinates  |The older forms cannot count past column 223 or are not marked as sequences. Tracking always asks for SGR.
Telling keypad keys from ordinary ones |Few terminals report the difference. A keypad 1 is `1`.                                                   
Key releases, media keys, F13 and above|Never requested, or without a use so far.                                                                 

---

## Appendix B -- Traps

**Symptom: Ctrl-C does nothing, but only on some terminals.** With CSI u on, the
terminal sends `ESC [ 99 ; 5 u` where it used to send byte 3, so the kernel never
sees a signal key. Whoever turns CSI u on must handle Ctrl-C and Ctrl-Z as input.

**Symptom: `FATAL: missing handler for WINCH`, and the process exits.** Crystal
queues a caught signal and looks up its handler later. If the handler was reset in
between, it ends the process. Resetting is only safe for a signal that is unlikely
to be in flight, so SIGWINCH and SIGCONT, which do nothing by default, are given an
empty handler instead.

**Symptom: Ctrl-Z freezes the terminal, but only under `crystal run`, `make` or
similar.** Only this process stopped. The shell is waiting for its parent, which
still runs. Signal the process group.

**Symptom: an arrow key types `[A`.** ESC was resolved as the Escape key before the
rest of the sequence arrived. The caller's timeout is too short for the line.
