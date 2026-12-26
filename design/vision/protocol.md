# Termify Design -- Vision: protocol

Part of the [Vision design](./README.md).

---

## 1. Protocol: vocabulary versus conversation

A terminal protocol has two halves that behave differently.

The **vocabulary** is the literal bytes: enabling SGR mouse reporting, CSI u
keyboard, bracketed paste, the alternate screen, synchronised output. These are
constants and small pure functions. They belong in `ANSI`, where a non-Vision
user can reach them and where they can be tested by string comparison with no
terminal present.

The **conversation** is which of those may actually be used, whether the terminal
answered, what to do when it lies, and unwinding everything on exit. Stateful,
order-dependent, must nest and reverse. That belongs in `Vision::Session`.

The test for which side something falls on: **can it be a constant?**
`ANSI::Keyboard.push_csi_u` can. "Does this terminal support CSI u" cannot.

Three things belong in the session from the start, because retrofitting them is
painful:

- **Synchronised output** (DEC private mode 2026). Wrap each frame's emission in
  begin/end-sync and the terminal composites it at once. Two escape sequences per
  frame, and it is the difference between a redraw that tears and one that does
  not.
- **Teardown as a stack, not a list.** Alternate screen, raw mode, mouse
  reporting, CSI u, bracketed paste, cursor visibility -- each is pushed and must
  be popped in reverse, including on exception and on SIGINT. Turbo Vision could
  be sloppy here because DOS gave the screen back; a Unix terminal does not, and a
  TUI that crashes leaving mouse codes spraying into the shell is the commonest
  failure of hand-rolled terminal apps.
- **Capability detection.** `Terminal` half-answers this already via `ENV`. CSI u
  and 2026 need real queries with replies, which is `cursor_row`'s shape.

`Session.open` takes a block and closes the session however the block ends;
there is no manual close to forget. Opening negotiates `Capabilities`, then
takes a list of steps, each with a way in and a way out: raw input, the alternate
screen, the hidden cursor and its shape, CSI u, bracketed paste, the mouse. What has been entered
is recorded on an undo stack. Closing first ends any synchronized update and resets the style,
so a session interrupted mid-frame cannot leave the display frozen or coloured,
then undoes the stack in reverse. SIGINT, SIGTERM and SIGHUP close the session
and exit with 128 plus the signal number; a normal close puts back the handlers
those signals had. A session opened with `trap_signals: false` touches no handler,
except SIGTSTP's while the process is stopped by Ctrl-Z. Raw mode is
entered with `Terminal#enter_raw_input` rather than the block form, because
`exit` from a signal handler does not run the `ensure` of a block another fiber
is in.

Because each step can be entered again, **suspending is closing without the end**:
leave every step in reverse, stop, then enter them in order and repaint. SIGCONT
after a stop the session did not make, such as SIGSTOP, leaves and enters every
step again, since the shell may have changed anything. Leaving first keeps the
steps balanced; entering twice would push CSI u twice and save raw mode as the
state to restore.

The CSI u, paste and mouse steps follow the alternate screen. Terminals keep a
separate CSI u setting for each screen, so popping it on the wrong one would
leave the shell's keyboard changed.

A session leaves the mouse alone unless asked, because reporting it takes over the
terminal's own text selection. `App.run` asks, since windows need it.

Every session query is write-a-request, read-a-reply, and inherits `Terminal`'s
pattern rather than inventing a second one: the `IO` pair supplied at
construction, `interactive?` as the gate on asking, and the separate tty check
before raw mode. Overriding `interactive?` is how a spec reaches the reply parsing
with both ends in memory. See [foundation](../foundation.md#1-terminal-and-ansi).
A query that is never answered costs one `query_timeout` and its default answer.
To avoid waiting on every unsupported feature, the feature queries are sent
together, followed by one DA1 (`\e[c`), which every terminal answers: a feature not
reported before the DA1 reply is unsupported. Mode 2026 and CSI u are asked about.
Bracketed paste and the mouse are not: a terminal without them ignores the request,
and asking risks a false no from one that has the feature but not the question.

`Terminal#query` must not be used while a session is open. The session's reader
would compete with it for the reply.
