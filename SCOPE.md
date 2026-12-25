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

**A popup**, such as a list that hangs below what opened it. A view is cut off at the edges
of its group, and a `Dialog` takes the focus, so neither will do. It must be drawn over its
neighbours, stay on the screen by opening upwards where there is no room below, and leave
the keys with the view that opened it. A pull-down list and completion both need it.

**A pull-down list.** One row that opens a `List`, and closes when a row is clicked.

**Sizes that follow content.** A view says how high it would like to be at a given width, and
the group around it decides. A least and a greatest height, and width, belong to the view
that scrolls, so that anything put in one gets them: it is as high as its content between the
two, and scrolls beyond the greatest. This is AWT's preferred, minimum and maximum size, with
the limits in one place.

To settle: how a group learns that a view wants another size. A view could tell it, as with
`invalidate` in AWT. Or everything could be laid out before each frame, as everything is
drawn, with nothing to tell or forget. `List#layout` brings the selected row back into view,
so as it is that would undo scrolling with the wheel.

**A text field of several lines, fit for a prompt.** `TextArea`, with completion and history
that attach to it, or to a `TextField`, rather than being built into either. The model is
[I3oris/reply](https://github.com/I3oris/reply), a line reader for REPLs. It draws on the
terminal itself, measures text by its number of characters, and is extended by subclassing,
so its behaviour is worth taking and its code is not.

*Editing.* Enter submits, unless the application says that the text is unfinished. Alt-Enter
always starts a new line, and so does Shift-Enter where the terminal can report it. Moving
over whole characters is in `TextField` already, and should be shared.

*History* belongs to the application. The field leaves Up on its first line and Down on its
last alone, as it does every key it has no use for, so whatever is around it can put another
text in. A `History` to use for that would keep an entry that was edited and not submitted
for as long as the browsing lasts, could be searched, and could be kept in a file.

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

This needs a popup, sizes that follow content, and the first step of the view for Markdown,
which is scrolling.

**A view for Markdown**, `MarkdownView`, in its own `require "termify/vision/markdown"`, so
that applications without it do not load tablo and tartrazine.

Today's renderer cannot feed one. It writes lines of any length and leaves wrapping to the
terminal, its tables have fixed limits of 80 and 100 columns, and it keeps neither blocks
nor their source. Wrapping its output afterwards would lose the indent of lists and quotes,
break wide tables, and leave nothing for a Copy button to copy.

So take the part that recognises blocks out of `Renderer`, and give it two outputs: the
streaming one there is now, and blocks for a view. One grammar then serves both. In steps:

1. A view that scrolls content of any kind, with a least and a greatest size, sharing its
   scrollbar with `List`.
2. The split, with nothing changed for `render_markdown`.
3. The view. Rows are laid out to its width and kept for each block, and laid out again
   when the width changes. Styles are looked up as they are drawn, so that changing the
   theme lays out nothing.
4. Streaming into it. Only the last block can change. The view follows new text while it
   is at the bottom. Once the user scrolls up it stays where they are, and follows again
   when they return to the bottom.
5. Parts that act: a Copy button on a code fence, then links. Copying uses OSC 52, which
   not every terminal allows.
