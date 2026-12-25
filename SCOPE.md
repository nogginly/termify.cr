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

**Move and delete by words in `TextField`.** Ctrl and Alt with arrows are often taken by
the desktop or the terminal, so offer other keys too, such as Alt-B and Alt-F, and Ctrl-W.

**Symbols in a theme**, such as the `x` of a check box, once somebody needs them.

**A pull-down list.** One row that opens a `List`, and closes when a row is clicked.

**A view for Markdown**, `MarkdownView`, in its own `require "termify/vision/markdown"`, so
that applications without it do not load tablo and tartrazine.

Today's renderer cannot feed one. It writes lines of any length and leaves wrapping to the
terminal, its tables have fixed limits of 80 and 100 columns, and it keeps neither blocks
nor their source. Wrapping its output afterwards would lose the indent of lists and quotes,
break wide tables, and leave nothing for a Copy button to copy.

So take the part that recognises blocks out of `Renderer`, and give it two outputs: the
streaming one there is now, and blocks for a view. One grammar then serves both. In steps:

1. A view that scrolls content of any kind, sharing its scrollbar with `List`.
2. The split, with nothing changed for `render_markdown`.
3. The view. Rows are laid out to its width and kept for each block, and laid out again
   when the width changes. Styles are looked up as they are drawn, so that changing the
   theme lays out nothing.
4. Streaming into it. Only the last block can change. The view follows new text while it
   is at the bottom. Once the user scrolls up it stays where they are, and follows again
   when they return to the bottom.
5. Parts that act: a Copy button on a code fence, then links. Copying uses OSC 52, which
   not every terminal allows.
