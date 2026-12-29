# Termify Design

The state of the design, in present tense. Build and test instructions live in
[DEVELOPMENT.md](../DEVELOPMENT.md); outstanding work lives in [SCOPE.md](../SCOPE.md).

If a sentence here would become false after a refactor, it belongs in the git log
instead.

---

## Layers

```mermaid
graph TD
    MD["Markdown<br/>renderer and style system"]
    TERM["Terminal + ScrollRegion<br/>stateful, talk to a real device"]
    ANSI["ANSI<br/>constants and pure functions"]
    VIS["Vision<br/>cells, painting, emission, session, input"]
    MD --> ANSI
    TERM --> ANSI
    VIS --> TERM
    VIS --> ANSI
```

`Markdown` and `Vision` are independent of each other; a user may want either,
both, or only the foundation. The view for Markdown is the one part that needs both, and
is required by itself.

Document                        |Covers                                                               
--------------------------------|---------------------------------------------------------------------
[foundation.md](./foundation.md)|`ANSI`, `Terminal`, `ScrollRegion` -- the layer below everything else
[markdown.md](./markdown.md)    |`Markdown` -- the streaming renderer, styles, tables, gather events  
[vision/](./vision/README.md)   |`Vision` -- the TUI layer, experimental                              

Read the foundation before touching anything below a renderer.

---

## Using these documents

- One document per layer. A layer with several subsystems gets a folder with its
  own `README.md` as index.
- Each document ends with two appendices: **A**, what that layer deliberately does
  not support, and **B**, its traps, each led by its symptom.
- Traps whose symptom does not say which layer is at fault live below.
- A `PLAN.md` beside a layer's design is the one exception to the present tense:
  it tracks work under way, is updated as that work proceeds, and is deleted when
  it is done. Git keeps it. At present there is one, for the [view for Markdown](./vision/PLAN.md).
- Each layer is finished when a person can see it work, so each part has a sample to run.
  Specs are the proof; samples show what they cannot, that it looks right on a terminal.

---

## Cross-cutting traps

Things that cost a session once. Each entry leads with the symptom, so the
situation is recognisable when it recurs.

**Symptom: a confusing error at macro expansion time.** Use `{% raise "..." %}`,
not a bare `raise`, for compile-time errors. Bare `raise` in a macro branch is
runtime code and surfaces at program start instead.

**Symptom: a spec comparing rendered output fails on a trailing newline.**
Crystal's `String#lines` strips trailing newlines. Do not compare against a
`"\n"`-suffixed expectation.

**Symptom: `out` used as a variable name fails to parse.** It is a reserved word in
Crystal. Use `buf` for a `String::Builder`.

**Symptom: the program produces no output and never exits, but only under CI, a
pipe, or a redirect.** A terminal query is waiting for a reply that cannot come.
`\e[6n` leaves by stdout and is answered on stdin, so redirecting *either* one
strands the read. Check both are ttys before asking, break on `nil` as well as on
the terminator, and bound the read: `STDIN.read_char` returns `nil` at EOF, which
never equals the character being waited for.
