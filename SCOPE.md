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
meaningfully. Test more languages against the buffering path, and consider
upstreaming a `format_line` or resumable-tokenizer API to tartrazine.

---

## Later

**Undo in controls that edit text.** Shells have it on Ctrl-_, since Ctrl-Z suspends. The
place for it is `Editor`, which every change goes through.

**Double and triple clicks**, to select a word and everything. Vision reports each press by
itself, so something has to count those that are close in time and place.

**Selecting text that cannot be edited**, such as a `Label` or a conversation. `View#copy` is
there for it. Best done with the view for Markdown.

**Symbols in a theme**, such as the `x` of a check box, once somebody needs them.

**Completion from a source that has to wait**, such as a server. Today the block of a
`Completion` answers at once. It could answer later through `App#post`, and be dropped if the
text has changed since.

**Searching the history**, with Ctrl-R. It opens a field of its own with a list of what matches, and
what is picked there replaces the whole prompt. Escape leaves the prompt as it was, which a
search within the prompt could not promise.

**Layouts that adapt to the size.** Views are placed by hand, in `Group#layout`. AWT has layout
managers for a container, such as `BorderLayout` and `GridBagLayout`. Turbo Vision has flags on
each view, `growMode`, that tie its edges to those of its owner. What there is to build on:
`View#height_for` says how high a view would like to be at a width, and nothing yet says how
wide it would like to be. AWT asked for one preferred size, which does not work for text that
wraps: its width has to be settled before its height can be. To explore, starting from the layouts that the samples do by hand.

**A view for Markdown**, `MarkdownView`, in its own `require "termify/vision/markdown"`, so
that applications without it do not load tablo and tartrazine.

Today's renderer cannot feed one. It writes lines of any length and leaves wrapping to the
terminal, its tables have fixed limits of 80 and 100 columns, and it keeps neither blocks
nor their source. Wrapping its output afterwards would lose the indent of lists and quotes,
break wide tables, and leave nothing for a Copy button to copy.

So take the part that recognises blocks out of `Renderer`, and give it two outputs: the
streaming one there is now, and blocks for a view. One grammar then serves both. In steps:

1. The split, with nothing changed for `render_markdown`.
2. The view. Rows are laid out to its width and kept for each block, and laid out again
   when the width changes. Styles are looked up as they are drawn, so that changing the
   theme lays out nothing.
3. Streaming into it. Only the last block can change. `ScrollView` already follows.
4. Parts that act: a Copy button on a code fence, then links.
