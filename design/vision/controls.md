# Termify Design -- Vision: controls

Part of the [Vision design](./README.md). Views to build applications from. A text field
is built; buttons, check boxes and lists come next: see [PLAN.md](./PLAN.md).

---

## 1. What controls have in common

**A control reports to a block.** `on_change` and its like take one, so an application
need not subclass a control to hear from it. Blocks run on the fiber that draws, inside
`handle`, and so may change any view.

**Only the user's changes are reported.** Setting `text` from code does not call
`on_change`, or two fields kept in step would call each other for ever.

**A control leaves alone every key it has no use for**, so that Tab, Escape and an
application's own keys still work while it has the focus. A key it does use stops there,
even with nothing to do: Backspace in an empty field must not go on to mean something
else.

**Each has a section in the theme**, registered with looks that need no colours.

---

## 2. The text cursor

**The focused view says where the cursor goes**, in `View#cursor`, and nil means none.
`App` asks after each time everything is drawn. So a dialog that opens over a text field
need not hide the cursor, nor give it back when it closes: the focused view is by then
one that has none, and later the field again. This is [focus](./windowing.md#2-focus)
once more, worked out and not stored.

Letting a view place the cursor as it draws was the alternative. Any view could then
place it, and two of them would need a rule.

**It is the terminal's own cursor** and not a cell drawn in reverse. Input methods for
Chinese, Japanese and Korean open their window beside it, and so do some screen readers
and magnifiers. It also looks as the user has set it to.

**It is hidden where the view is cut off**, by the edge of anything around it. Another
view on top is not considered: the window in focus has none above it.

How it reaches the terminal is in [emission](./emission.md#3-the-cursor).

---

## 3. Text fields

**The cursor stands between grapheme clusters**, which is what a user sees as
characters. Keys arrive one code point at a time, so an accent or the second half of a
combined emoji joins the character before it when it arrives. The text is therefore
split again after each change, and the cursor put at the first place after what was
typed that is still between two clusters.

The position is kept as an offset into the text, and the clusters are worked out when
needed. A list of clusters would have to be mended by hand after each insertion.

**Scrolling moves as little as it can**, and never leaves more empty room after the text
than the cursor needs. One column is kept for the cursor after the last character, so a
field shows one column less of a text that is longer than it.

**Enter is left to the views around the field** unless it has an `on_submit` block. A
dialog can then act on it.

By default a field is underlined, since on the terminal's own background nothing else
would show how wide it is.

---

## Appendix A -- Deliberately unsupported

Not supported           |Why                                                                                                                                    
------------------------|---------------------------------------------------------------------------------------------------------------------------------------
Selecting text, and undo|Terminals select with the mouse themselves, and Ctrl-U and Ctrl-K cover starting afresh. Possible later without changing what is there.
Several lines           |An editor is a different control: it needs a cursor that remembers its column, and scrolling both ways.                                
Moving by words         |Ctrl and Alt with arrows are often taken by the desktop environment or the terminal.                                                   

---

## Appendix B -- Traps

**Symptom: a letter meant as a command is typed into a field.** Plain letters belong to
whatever has the focus, and reach `App#on_event` only if that leaves them alone. An
application with text fields should bind commands to keys with Ctrl, or to function keys.

**Symptom: a view has a cursor, but none is shown.** It does not have the focus, or
`#focusable?` is false. Only the focused view is asked.

**Symptom: part of an emoji disappears from a text.** Something filtered it with
`Char#control?`, which is also true of the joiner inside it. Use `Glyph.control?`.
