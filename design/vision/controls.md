# Termify Design -- Vision: controls

Part of the [Vision design](./README.md). Views to build applications from:
labels, text fields, buttons, check boxes and lists.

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

A `Label` is the least of them: lines of text that take no input. It wraps only when asked,
because it is then as high as its width makes it, and the group around it must place it by
[`height_for`](./windowing.md#1-a-tree-of-views).

`Wrap` breaks rows after spaces, and on either side of a wide character. It does not know
the finer rules of Unicode, such as which marks may not begin a line in Japanese.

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

## 4. Buttons and check boxes

Both are `Pressable`, which has what they share and can be extended for another.

**A click counts on release**, if the pointer is still on the view, so that a press made
by mistake can be abandoned by sliding off. While the pointer is on it the view is
`pressed`, a state of its own in the theme. By default that turns off the reverse that
the focus turned on, which the press has just done.

**Losing the focus abandons a press.** A dialog opened from another fiber in the middle
of one takes the mouse, and the release never arrives.

**The space bar presses either. Enter presses only a button**, because in a dialog Enter
in a check box should still press the default button.

---

## 5. The buttons of a dialog

`Dialog#button` adds one to the bottom row. **Its block returns the answer to close with,
and nil means stay open.** One rule covers a plain question, a form whose answer is read
from its fields, a form that is not filled in yet, and a button that does something else
such as help.

`Dialog` is one concrete class, and what varies is the view inside it. A subclass for each
kind of dialog was the alternative. But one with a list and a text field would then need
a subclass of its own, and everything it shares with the others is in the frame and the
buttons. Extending `Dialog` still works for one that is used often.

**Enter presses the default button from anywhere in the dialog.** There is no rule for
this in the router: a view that has no use for Enter leaves it alone, and it goes up the
focus chain to the dialog. A button that has the focus takes Enter itself, and so does a
text field with an `on_submit` block.

**The default button is marked only while Enter would press it**, as in Turbo Vision, so
the mark goes when another button has the focus. A mark that stayed would say that Enter
presses one button when it presses another.

---

## 6. Lists

A `List(T)` is a box of rows, in place among other views, and not one that drops down.

**It holds the application's own objects**, and a block says what to show for each. So
`on_select` and `on_choose` give back an object. With a list of strings, every
application would have to find out which object the string stood for.

**Selecting and choosing are different.** Arrows, a click and a drag all select, and
`on_select` hears of each change, however it was made. Only Enter chooses. A click that
chose would give no way to look at a row with the mouse without acting on it.

**Enter is left to the views around the list** unless it has an `on_choose` block, as in
a text field, so in a dialog it presses the default button.

**The wheel scrolls and does not select**, so the selected row may be out of view. The
next key that moves the selection brings it back.

**Replacing the items keeps what was selected**, if it is still among them. A directory
that is read again should not lose its place because a file was added above it.

The bar appears only when there are more rows than fit. Its thumb is kept off both ends
until the list is there, or a long list would seem to be at its end a page too soon.

---

## Appendix A -- Deliberately unsupported

Not supported           |Why                                                                                                                                    
------------------------|---------------------------------------------------------------------------------------------------------------------------------------
Selecting text, and undo|Terminals select with the mouse themselves, and Ctrl-U and Ctrl-K cover starting afresh. Possible later without changing what is there.
Several lines           |An editor is a different control: it needs a cursor that remembers its column, and scrolling both ways.                                
Disabling a control     |No use for it so far. A dialog can refuse an answer by staying open.                                                                   
Dragging the scrollbar  |It shows where the list is. The wheel, Page Up and Page Down move it.                                                                  
Selecting several rows  |No use for it so far. A list of check boxes can be a `Group`.                                                                          

---

## Appendix B -- Traps

**Symptom: a letter meant as a command is typed into a field.** Plain letters belong to
whatever has the focus, and reach `App#on_event` only if that leaves them alone. An
application with text fields should bind commands to keys with Ctrl, or to function keys.

**Symptom: a view has a cursor, but none is shown.** It does not have the focus, or
`#focusable?` is false. Only the focused view is asked.

**Symptom: Enter in a dialog's text field or list does not press the default button.**
It has an `on_submit` or `on_choose` block, which takes Enter. Leave that out in a dialog.

**Symptom: a list's selection or scrolling is wrong after its items changed.** Its array
was changed in place. Assign it to `items` again.

**Symptom: "expected argument #1 to 'same?' to be Nil or Reference", in code that has not
changed.** A generic class was added directly beneath an abstract one, such as
`List(T)` beneath `View`. Crystal then rejects `same?` with an argument that may be nil.
Compare with `try(&.same?(other))`, called on the one that may be nil.

**Symptom: part of an emoji disappears from a text.** Something filtered it with
`Char#control?`, which is also true of the joiner inside it. Use `Glyph.control?`.
