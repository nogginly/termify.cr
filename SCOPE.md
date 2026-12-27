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

**Completion and history for a prompt**, attached to a `TextArea` or a `TextField` rather than
built into either. The model is [I3oris/reply](https://github.com/I3oris/reply), a line reader
for REPLs. It draws on the terminal itself, measures text by its number of characters, and is
extended by subclassing, so its behaviour is worth taking and its code is not.

*History* belongs to the application. A `TextArea` leaves Up in its first row and Down in its
last alone, so whatever is around it can put another text in, as `samples/vision/prompt.cr`
does in a few lines. A `History` to use for that would also keep an entry that was edited and
not submitted for as long as the browsing lasts, could be searched, and could be kept in a file.

*Completion* comes from several sources, tried in turn. The first uses are `/` for commands,
`./` for files and folders, and `!` for macros, each followed by Tab.

- A source is a block. It gets the text before the cursor, and returns nil when that is not
  its business, or else what part of the text it would replace, and the entries. It has to
  say which part, since no one rule for words suits `/help` and `./src/main.cr` both.
- Tab inserts what the entries have in common, then goes through them. Typing narrows them.
- An entry may lead to more: choosing a folder goes on to what is in it.
- Entries are the application's own objects, as in `List(T)`. One may have documentation,
  shown beside the list while it is selected, so that no key is needed to ask for it.
- The block answers at once. One that has to wait can be added later, through `App#post`,
  with the answer dropped if the text has changed since.

*Highlighting* gives styles for parts of the text, and not text with escape sequences in it.

**Layouts that adapt to the size.** Views are placed by hand, in `Group#layout`. AWT has layout
managers for a container, such as `BorderLayout` and `GridBagLayout`. Turbo Vision has flags on
each view, `growMode`, that tie its edges to those of its owner. What there is to build on:
`View#height_for` says how high a view would like to be at a width, and nothing yet says how
wide it would like to be. To explore, starting from the layouts that the samples do by hand.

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
