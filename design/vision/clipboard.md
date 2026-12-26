# Termify Design -- Vision: clipboard

Copying, through `App#copy`, or `View#copy` from within a view, and `Clipboard`. Pasting needs nothing: the terminal reads the
clipboard and sends the text, which arrives as a `Paste` event.

---

## 1. Whose clipboard

The clipboard belongs to the machine the *user* sits at, and the program may run on another. So
what the program was compiled for says little, and `Clipboard` goes by the environment instead.

```mermaid
graph TD
    TEXT(["text to copy"])
    SCREEN{{"a command that reaches<br/>the user's screen?"}}
    COMMAND["pbcopy, wl-copy, xclip or xsel"]
    TMUX{{"in tmux?"}}
    LOAD["tmux load-buffer -w"]
    REST{{"over SSH, in GNU Screen,<br/>or nothing worked so far?"}}
    OSC["OSC 52 to the terminal"]
    DONE(["the routes that were used"])

    TEXT --> SCREEN
    SCREEN -->|yes| COMMAND --> TMUX
    SCREEN -->|no| TMUX
    TMUX -->|yes| LOAD -->|worked| DONE
    LOAD -->|failed| REST
    TMUX -->|no| REST
    REST -->|yes| OSC --> DONE
    REST -->|no| DONE

    classDef seam stroke:#c47f00,stroke-width:3px
    class REST seam
```

**`pbcopy` is not used over SSH**, since it reaches the Mac at the far end. The commands for X11 and
Wayland are, when a display is set: over SSH that is one forwarded from the user's machine.

**A command comes first**, because it says whether it worked. OSC 52 never does, so the answer of
`App#copy` tells the two apart, and an application should not claim more than it knows.

**tmux and GNU Screen always get the text**, even after a command took it. Somebody may have
attached from another machine since, and nothing in the environment says so.

**tmux is told by its own command.** By default it ignores OSC 52 from the programs inside it, and
passes on only what it was given itself. A tmux before 3.2 keeps the text for its own paste key.

**GNU Screen passes on what is wrapped for it**, in pieces, since it limits their length.

**Copying waits for the command.** That takes milliseconds, and a program that quits straight
afterwards must not lose the text. A command that hangs is given up on after two seconds.

---

## Appendix A -- Deliberately unsupported

Not supported                   |Why
--------------------------------|---------------------------------------------------------------------------------
Reading the clipboard           |Terminals refuse or ask first, for good reason. Pasting covers it.
Formatted text                  |OSC 52 carries plain text only.
More than 100,000 bytes, OSC 52 |Terminals drop a long sequence, or stall on it. A command has no such limit.
A command on Windows            |Windows Terminal has OSC 52, and `clip` mangles text beyond ASCII. Not tested.

---

## Appendix B -- Traps

**Symptom: `App#copy` returns `Terminal`, and there is nothing to paste.** The terminal does not have
OSC 52, or does not allow it. iTerm2 has a setting: General, Selection, "Applications in terminal may
access clipboard". Terminal.app and terminals built on VTE, such as GNOME Terminal, lack it. On the
user's own machine a command does the work: on Linux that needs `wl-clipboard`, `xclip` or `xsel`.

**Symptom: it returns `Tmux`, and there is nothing to paste.** tmux has the text, and its terminal does
not. Look for `Ms` in `tmux info`: when it is missing, tmux does not know that the terminal has OSC 52.

**Symptom: what was copied is gone once the program ends.** On X11 and Wayland the command stays behind
to hand out the text. It must not be in the program's process group, which Ctrl-C and Ctrl-Z signal as
a whole, so it is started with `setsid`.
