# Termify Design -- Vision: a view for Markdown

Part of the [Vision design](./README.md). `MarkdownView` shows Markdown in Vision, as it streams in. It has its own
`require "termify/vision/markdown"`, so that applications without it do not load a highlighter.

```crystal
answer = Termify::Vision::MarkdownView.new
answer.append("Here is the fix:\n")
app.copy(answer.source)
```

---

## 1. How it is built

```mermaid
graph TD
    VIEW["MarkdownView<br/>append, source"] -->|text of the open block| PARSER["Markdown::BlockParser"]
    PARSER --> DOC["Document, a BlockSink"]
    DOC --> BLOCKS["Block: Paragraph, Item, Quote, Code, ..."]
    BLOCKS -->|text| INLINE["Inline, an InlineSink"]
    BLOCKS -->|code| HIGH["Highlighter (tartrazine)"]
    INLINE --> LINES["Line of Segments<br/>text and names of theme sections"]
    HIGH --> LINES
    LINES -->|draw, with the theme| PAINTER["Painter"]
    style LINES stroke:#c47f00,stroke-width:2px
```

A block gives its rows for a width. A row is text with the names of theme sections, and has no colours yet.

**What is done is found by the parser.** After an empty line with no block open, nothing that comes can change
what came before. Those blocks are kept, and only the text after them is parsed again. That text is parsed from
its start each time, with a new parser, because an unfinished line may yet turn out to be something else. In a
trial, a word added to an open block of 400 lines of code took 1.5 ms, and one added to a paragraph after 140 KB
of text 0.04 ms.

**`vision.cr` names its files**, as `vision/markdown.cr` must be asked for. With the highlighter, a small program
grows from 2.5 to 7 MB.

---

## 2. Blocks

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

**The lines of a paragraph are joined and wrapped again.** `Renderer` keeps them as written, and that would look
ragged at another width.

**Looks are sections of the theme**, such as `markdown-heading`, and are looked up as a block is drawn. Another theme
then lays out nothing. The stylesheet is for `Renderer` alone.

---

## 3. Tables

**A table fits the width of the view while its longest words do.** Its cells wrap, the widest columns first, and
only a word of more than 16 columns is broken. A wider table is cut off, with a mark at the edge. It is laid out in full before it
is cut, so that it can [scroll sideways](../../SCOPE.md) later. It is laid out here and not by tablo, whose output would have to be taken apart
again.

**One line, beneath the header.** A frame takes two columns for each column, and all of it moves as the table grows.
Rows are set apart by an empty one only if a cell takes several.

---

## 4. Buttons and links

**Copying gives what one would paste.** For code that is the code without its fences, and for a table its Markdown.
The marks of a quote or the indent of a list around them are left out. `source` is the whole text as it came.

**The view is one stop for Tab.** In it, Up and Down go from one button to the next, and Enter presses it.

**Only buttons that show can be chosen.** Otherwise Down would jump over screens of text to the next one. Where no
next button shows, the view leaves the key alone, and the `ScrollView` around it scrolls by a row until one does.

**A button is a segment of a line**, that knows its block. So it moves with everything that is put before the line, such
as the bar of a quote. The view knows buttons by their place among the others, because the blocks that are still
open are made anew as text arrives. A block that can switch between two forms will need its state kept the
same way.

**It is on a row of its own, above the block**, where it hides no text. Code that does not name its language is called
`text` there. The button is always there, in the brackets of a `Button`, and bold when the pointer is on its block. It says
`Copied` for two seconds, unless there was no way to copy.

**It is reversed only for the keyboard**, when Enter would press it. A click selects it too, so that the arrows go on
from there, but does not mark it: a look that stays behind after a click says nothing to somebody who uses the mouse.

**Both the terminal and the application can open a link.** The terminal is told of links to the web and of mail
addresses, and does it on the user's own machine, also over SSH. The application is asked by `on_link` for a click
or Enter, and gets any link, such as a file and its line. Up and Down stop at links only then, as Enter
would otherwise do nothing.

**A link shows where it goes before it is opened.** `on_point_link` gives the address of the one that is pointed at or
selected, for a status line, which the text cannot fake. And where the text itself claims an address, and the link goes to
another host, that host is shown after it. A host within the one claimed is no contradiction. Bare names are taken
for hosts only with the most common endings, because `table.cr` is a file here far more often than a site in Costa
Rica.

**A link is one object, however many rows it is on**, so all of it lights up. It is drawn from the parts that hold the same
object, and not by its address: two links to one place are two.

---

## Appendix A -- Deliberately unsupported

Feature                       |Why
------------------------------|---
Selecting text with the mouse |Rows hold wrapped text, margins and bars, which nobody wants to paste. The buttons copy the source.
Links for bare addresses      |Many terminals find those by themselves.
Markup the parser does not know|There is one grammar, shared with `Renderer`: see [its appendix](../markdown.md#appendix-a----deliberately-unsupported).

---

## Appendix B -- Traps

**Symptom: a crash while a table streams in.** For a moment it may have a row with no cells, or two delimiter rows and no
others. Try any change to the layout on texts cut at every character.

**Symptom: the first click on a button does nothing.** The focus is reported after the press that moved it, so what
`focus_changed` clears must not be what the press has just set.

**Symptom: Up skips a button that shows.** The one last selected may have been scrolled away. Search from it only while it
shows.
