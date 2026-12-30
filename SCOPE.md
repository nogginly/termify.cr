# Termify Scope

Known and pending work. Items are deleted when done, never marked done.

Three buckets. The first two are commitments, split on one question: **is it wrong, or
just untidy?** The goal is to have both empty.

- **Must fix** -- correctness. Shipping it is a bug.
- **Will fix** -- agreed work that is not a defect. Tidying, refactors, docs, tests.
- **Later** -- features we want and have not scheduled. No promise, and no order. An
  entry keeps what is already known, so that it need not be found out again. One that
  is large gets a `PLAN.md` beside its layer's design when it is started.

Anything that is none of these belongs in Appendix A of the relevant [design document](./design/README.md)
as deliberately unsupported, or nowhere at all.

---

## Must fix

Nothing outstanding.

---

## Will fix

**Report gather progress for line-level assembly.** `GatherEvent` covers tables
and highlighted code blocks. It does not cover a single long line arriving in
many chunks, which streams a partial line and reports nothing. Add a kind for it
only if that pause turns out to be perceptible.

**Bound query replies on Windows.** `Terminal#query_timeout` relies on
`read_timeout`, which a Windows console read is not expected to honour, so a
query nobody answers may still block there. Untested: neither Windows nor its
console has been run. `WaitForSingleObject` on the input handle before each read
is the likely fix. A Vision session is affected twice more: a lone Escape may wait
for the next key, and because the input cannot be duplicated there, the fiber
reading it outlives the session and takes the next thing typed.

**Widen syntax-highlighting coverage.** Only JavaScript has been exercised
meaningfully. Test more languages.

---

## Later

**Undo in controls that edit text.** Shells have it on Ctrl-_, since Ctrl-Z suspends. The
place for it is `Editor`, which every change goes through.

**Double and triple clicks**, to select a word and everything. Vision reports each press by
itself, so something has to count those that are close in time and place.

**Selecting text that cannot be edited**, such as a `Label` or a conversation. `View#copy` is
there for it. Best done with the view for Markdown.

**Completion from a source that has to wait**, such as a server. Today the block of a
`Completion` answers at once. It could answer later through `App#post`, and be dropped if the
text has changed since.

**More layouts.** `Row`, `Column`, `Grid` and `Deck` are there. Later, once somebody needs them: a line
between two panes that can be dragged, children that disappear when there is not room for all, and a
view in a `Grid` that is as wide as several columns.

**Scrolling a wide table sideways** in a `MarkdownView`. Today it is [cut off](./design/vision/markdown.md#3-tables)
with a mark. Shift with the wheel would scroll the table under the pointer, and Left and Right the one that is
selected. It is laid out in full already, so what is missing is a place to keep how far.

**A block with two forms** in a `MarkdownView`, such as Mermaid shown as a drawing in text or as its source, with a
button to switch.
