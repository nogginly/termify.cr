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
`ANSI::Keyboard::PUSH_CSI_U` can. "Does this terminal support CSI u" cannot.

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

Every session query is write-a-request, read-a-reply, and inherits `Terminal`'s
pattern rather than inventing a second one: the `IO` pair supplied at
construction, `interactive?` as the gate on asking, and the separate tty check
before raw mode. Overriding `interactive?` is how a spec reaches the reply parsing
with both ends in memory. See [foundation](../foundation.md#1-terminal-and-ansi).
A query that is never answered costs one `query_timeout` and its default answer.
To avoid waiting on every unsupported feature, each feature query is followed by
DA1 (`\e[c`), which every terminal answers: a DA1 reply with no feature reply
before it means the feature is unsupported. Reading through the DA1 reply also
consumes any late reply, which would otherwise be read as typing.
