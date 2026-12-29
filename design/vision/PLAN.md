# Vision -- Plan for a view for Markdown

Work under way, not design: updated as the steps finish, and deleted with the last one.

`MarkdownView` shows Markdown in Vision, as it streams in. It has its own
`require "termify/vision/markdown"`, so that applications without it do not load a highlighter.

```crystal
answer = Termify::Vision::MarkdownView.new
answer.append("Here is the fix:\n")
app.copy(answer.source)
```

## Status

Step                                                   |State
-------------------------------------------------------|-----
1. `BlockParser` and `BlockSink`, taken out of `Renderer`|Done
2. The view: headings, text, lists, quotes and code    |Next
3. Tables                                              |
4. Buttons to copy code and tables, then links         |
5. `Fold`, a title that opens and closes what is under it|

## Agreed

**One view, with blocks that are not views.** The view lays its blocks out like a column and draws them. Each
kind of block is a type of its own, so one can learn more later. A code block with Mermaid could show a drawing
in text, and switch between that and its source. A view for each block would cost each frame as much as a row
of the application does, and a long answer has dozens.

**Finished blocks stay as they are.** Each keeps its rows until the width changes. While text streams in, only
the last block changes.

**Nothing is held back.** The terminal cannot take back a line, so `Renderer` waits for the whole of a table or a
block of code, and reports gathering. A view draws everything again, so it can show what has come so far:

- A table grows by rows, and its columns move when a wider cell comes.
- Code is highlighted as it comes, always from the first line of the block and never line by line, since a lexer may
  need all of it. The colours above can change until the fence closes. Highlighting 150 lines took under 0.4 ms.

**A table fits the width of the view**, and its cells wrap. It is laid out here and not by tablo, whose output would
have to be taken apart again.

**The lines of a paragraph are joined and wrapped again.** `Renderer` keeps them as written, and that would look
ragged at another width.

**Looks are sections of the theme**, such as `markdown-heading`, and are looked up as a block is drawn. Another theme
then lays out nothing. The stylesheet is for `Renderer` alone.

**Copying gives what one would paste.** For code that is the code without its fences, and for a table its Markdown.
The marks of a quote or the indent of a list around them are left out. `source` is the whole text as it came.

**The view is one stop for Tab.** In it, Up and Down go from one button to the next, and Enter presses it.
