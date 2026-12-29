# Termify Design -- Vision: windowing

Part of the [Vision design](./README.md). Views, groups, focus, windows, dialogs
and the application loop. What goes in them is in [controls](./controls.md).

---

## 1. A tree of views

A `View` has `bounds`, draws itself with `draw(painter)`, and may act on an event in
`handle`. A `Group` is a view that holds others. `App` runs a tree on a terminal, and
is the only part that knows there is one, so specs drive a tree with events and
compare a `Surface` as text.

`App` holds a root view rather than being one. Any view can be the root: a group of
components for a full-screen application, a `Desktop` of windows, or a group holding a
desktop and a status bar.

**A view lives in its own coordinates**, for drawing and for the mouse. Its parent
passes it a painter whose (0, 0) is its corner, so a view cannot tell where it is on
the screen, and does not change when it moves.

Immediate mode was the alternative: one function draws everything and asks "was this
clicked?" as it goes. It is less code for a form. But focus, stacking order and a drag
in progress all have to outlive a frame, and overlap is its weak spot.

**Everything is drawn every time, back to front.** There is no `invalidate`.
`Session#present` already sends only the cells that changed, so the terminal sees no
difference, and there is no call to forget. Repainting one view alone would also be
harder than it sounds: it would paint over whatever overlaps it. This is the
[emission](./emission.md) decision against damage tracking, one level up.

Events that are already waiting are handled first, for up to 16 ms, then one frame is
drawn. With a frame for each, a fast drag would queue them faster than a slow terminal
can show them.

**Views belong to the fiber that draws them.** Another fiber changes them with
`App#post`, which queues a block to be run there between frames, and wakes the loop. So
no view needs a lock, and no frame shows a change half made. Without `post`, an idle
application could not show progress at all, because it is waiting for input.

A block posted by another block runs after the next frame, so a chain of them cannot
stop the screen from being drawn. A repeating timer is a fiber that sleeps and posts.
`App#after` is that for once, and `View#after` is for a view that does not know its app.

**Widths go down the tree, and heights come back up.** A group places its children in
`layout`, and may ask each for `height_for(width)`, the rows it would like at that width.
Text that wraps cannot be placed otherwise. Nil means no wish, as for a list, which takes
what it is given and scrolls.

**A new height is found by comparing, not by telling.** Before each frame, `update_layout`
asks again, and a group lays out only if an answer differs from the last. AWT has a
component call `invalidate`, which spared it asking when that was dear. Here, asking 200
views takes under a microsecond, and drawing them 1,900. A component that forgets to tell
leaves the screen wrong, and nothing here can forget. Laying out everything before each
frame would need no comparing, but `List#layout` brings the selected row into view, and
would undo every turn of the wheel.

**What is slow is measuring text**, so a view remembers its answer in a `Memo`, whose key is
all that the answer depends on. A view that does not is slow and never wrong.

### Rows and columns

A group can place its children by arithmetic in `layout`. `Row` and `Column` do it from a size for each
child instead, and one inside the other makes most screens. For an assistant:

```mermaid
graph TD
    SCREEN["Column"]
    SCREEN -->|1| BAR["toolbar"]
    SCREEN -->|fill| BODY["Row"]
    SCREEN -->|1| STATUS["status"]
    BODY -->|25 percent, at least 16| SESSIONS["sessions"]
    BODY -->|fill| CHAT["Column"]
    CHAT -->|fill| TALK["conversation"]
    CHAT -->|fit| PROMPT["prompt"]
```

**The container holds the sizes**, so a screen reads like its picture. In AWT a layout manager is a
separate object that a container is given. That lets one container change its layout, for which there is
no use yet, and puts the sizes apart from what reads them. A constraint solver can say more than either,
but is much code, and its surprises are hard to explain.

**`:fit` is harder in a row than in a column.** A column knows its width, so it can ask each child how
high it would like to be. In a row the width is what is being asked, and for text that wraps, the height
follows from it. So `View#width` is a second wish: for text, its longest line, not wrapped. A row gives
it that or what is left, whichever is less, and only then asks for the height. AWT asked for both at
once, which text that wraps cannot answer.

**A child with no wish fills**, even when it is to fit. A list has no natural height, and any made up
for it would be wrong.

**When there is not room for all, the children are served in order.** Those with a size and all the
minimums come first, and those that fill share what is left. The alternative is a priority for each
child, so that the least important disappears first. It can be added when an application needs it.

**A row asks for widths before each frame too**, but only of children that are to fit. No other width
decides anything, and measuring that of a long conversation is slow.

### Forms

Rows in a column do not make a form: each row fits its own label, so the fields begin where their labels
happen to end. **A `Grid` measures a column across all of its rows.** It takes the widest wish in it, and
from there on is a row of columns and a column of rows. `Division` does the sums for both, and for `Row` and
`Column`.

**A form is added row by row**, and the widths of its columns are given once. In AWT's `GridBagLayout` each
component has a position, which says more, but the code no longer looks like the form, and a row put in the
middle means counting again. A view as wide as several columns is not possible yet. A note under a form goes
beneath the grid, in a `Column` around both.

**Labels belong to their fields only by being in the same row.** To disable or hide a row, do so to each view
in it. A row takes no room once all of it is hidden.

### One of several

A `Deck` shows one child and hides the rest, for the sessions of an assistant or the pages of a wizard. AWT
calls this `CardLayout`, and finds a card by a name. Here the view itself is what to show, as a name would
be a second thing to keep in step with it.

**A card that waits costs nothing**: it is not drawn, placed or measured. Text can go on arriving in it, and
is wrapped once, when it shows. In a trial with a megabyte of text, a word added to the session that shows
took 5 ms with its frame, most of it to wrap the text again, and one added to a hidden session 1 ms. That is
the frame alone, for what does show, since Vision does not know that nothing there changed. No cells are
sent. Blocks that are waiting for `App#post` share a frame, however many sessions they are for.

**The card after the one removed shows next**, as in a browser. There is no setting for it. An application
that wants another calls `show` after `remove`, and no frame is drawn between the two.

**A question that belongs to one session should not be a `Dialog`.** A dialog in a card shows only with that
card, but takes all input while it does, so the user could not go to another session before answering.
Put the question in the session instead. In the `assistant` sample, the prompt is in a small deck of its
own, and a question is a second card.

---

## 2. Focus

Every group remembers one child as `current`. Following that from the root down gives
the **focus chain**, and the view at its end is the focused one. So at most one view
has the focus, and a group that loses the focus still knows which of its views to
return to.

A group in which nothing has been chosen uses the first child that can have the focus.
This is worked out when asked, not stored, so there is no moment when a tree with a
focusable view has no focus, and no order in which it must be built.

Tab visits the focusable views in the order they were added. It is tried only after
the focused view and its parents have declined it, so an editor that wants Tab simply
handles it.

Tab stays inside a **tab scope**, which a window is: it does not leave the window in
focus, nor enter one from outside. When nothing inside a window can have the focus, the
window has it itself, so every window can be reached.

Views are told of a change by comparing the focused view before and after each event.
That catches every way for it to move, including the focused view being removed.

**A hidden view is left out of everything but the list of children.** `View#visible=` differs from
removing a view in what it keeps: the place among the others, the size in a row, and the focus. Another
view gets the focus meanwhile. If the user moves it, it stays there, and otherwise it goes back when the
view shows again. So a sidebar that is closed and opened is as it was.

The focus can be set within a hidden group, and waits there. A session can so be made ready before it is
shown.

**A disabled view is drawn and placed, but gets no events.** Its focus goes and returns as that of a
hidden one does.

**Disabling a group is not passed on, but looked up.** `enabled?` is what was set on that view alone, and
`usable?` asks every group around it too. So a field that was disabled by itself is still disabled once
its form is enabled again. AWT leaves the components in a disabled `Panel` as they were, looking as if
they worked.

**A disabled view covers what is beneath it.** A press on it does nothing, and does not reach the view
under it, which the user cannot see. The groups around it are still asked: a press brings its window to
the front, and the wheel scrolls the view that it is in.

**A disabled dialog still keeps input from what is behind it**, and takes none itself, not even Escape. That
suits one that is saving, as long as something enables it again.

---

## 3. Windows

A `Window` is a group with a frame, a title and one view as its content. A `Desktop` is
a group whose windows overlap.

**The window in focus is always the top one.** Raising is not a separate act: the
desktop does it whenever its current child becomes a window, whether through a click, a
key, or a call to `focus` on something deep inside. So the double frame can never be
hidden behind a single one. When no window is in focus, because the focus is on one of
the desktop's own views or outside it, the top window is the last that was.

Views on a desktop that are not windows are kept beneath all the windows.

**The next window is the bottom one.** Order is all the state there is, so "next" has to
come from it. Going to the window just below the top would swap the same two for ever.
Bringing up the bottom one visits every window in turn, and putting the top one at the
bottom is its exact reverse.

**No mouse action passes through a window.** Everything else is transparent until it
handles an event, but a click on a window's empty space must not press a button in the
window behind it.

**A press on a window out of focus raises and focuses it first**, and is then handled as
usual, or stops there when `Desktop#click_through` is false. A press on the frame always
carries on, since the frame belongs to the window and not to what it holds.

**A window has a placement and bounds.** `placement` is where it was put, by the
application or by dragging. `bounds` is where it shows: the position nearest to that at
which the title can still be reached. Whenever the desktop changes size, bounds are
worked out again from placement.

So a shrinking terminal pushes windows into view, and an enlarged one lets them return.
Adjusting one stored position would lose where they were. Terminals do not say when a
resize has finished, and this has no need to know. Dragging sets the placement to where
the window shows, which makes the new position the one it keeps.

**Windows can hang over the left, right and bottom, but not the top,** and four columns
of the title row always show. The title is the only handle, so a window without it in
reach could never be moved back.

**Arranging by keyboard is a mode**, started by one key and marked by a heavy frame.
Arrows move, Shift with arrows resizes, Enter accepts and Escape restores the
placement. A mode, because the session does not ask terminals to report a key being
held, which many cannot, and because arrows with modifiers are often taken by the
desktop environment or by a text field.

While it lasts the window's focus chain ends at the window itself. The keyboard then
reaches it before its content with no rule in the router for it, and the content is
told that it lost the focus. A window that loses the focus stops arranging, so the mode
cannot be left on in a window that is not in use.

The key is a setting, `Desktop#arrange_key`, and `Desktop#arrange_window` lets an
application bind its own. The default is Turbo Vision's, but function keys are awkward
on many laptops.

---

## 4. Dialogs

A `Dialog` is a modal window: while it is in the tree, all input goes to it. Adding it to
a group opens it. Being modal is a property of the view, not of how it was opened, so
there is no state to disagree with the tree. It works in any group, so a full-screen
application needs no desktop to ask a question.

**Opening a dialog changes nobody's focus.** The focus chain goes through the topmost
modal view, if there is one, before any group's `current`. Focusing a view inside a
dialog stops at the dialog instead of climbing to the root. So every group still
remembers what it did, and removing the dialog restores the focus with nothing saved and
nothing to restore, even to a view outside the desktop. Focusing a view behind the
dialog is remembered in the same way, and takes effect when it closes.

**A dialog limits input, not drawing.** What is behind is still drawn and may change.
Events the dialog leaves alone count as handled: they reach neither the views behind it
nor `App#on_event`, or `q` could quit an application from behind a question. A drag in
progress when a dialog opens is dropped.

**Ctrl-C and Ctrl-Z are the exception**, in an application that asked for them as keys, with
`control_keys: false`. It has taken on ending and suspending the program, and could do neither
while a dialog was open. The dialog is offered them first. What is behind it still is not.

**The answer goes to a block**, and is nil when cancelled. A call that waited for the
answer would read better, but would need a second event loop running inside the handler
that opened the dialog, which is by then half finished. `Dialog(T)` makes the type of the
answer part of the dialog's. Its buttons give the answer: see
[controls](./controls.md#5-the-buttons-of-a-dialog).

---

## 5. Where an event goes

```mermaid
graph TD
    EVENT(["event"])
    KIND{{"what kind?"}}

    CHAIN["the focused view, then<br/>each parent in turn, up to a dialog"]
    OPEN{{"dialog open, and not<br/>Ctrl-C or Ctrl-Z?"}}
    KEYTAKEN{{"handled?"}}
    TAB{{"Tab?"}}
    MOVE["move the focus<br/>within the tab scope"]
    SHORT["every active part of the tree,<br/>as a shortcut"]
    SHORTTAKEN{{"handled?"}}

    PRESSED{{"drag or release?"}}
    HOLDER["the view that took the press"]
    RAISE{{"a press on a window<br/>out of focus?"}}
    FOCUSWIN["raise and focus it"]
    THROUGH{{"click-through on,<br/>or on the frame?"}}
    UNDER["what is under the pointer,<br/>within any dialog,<br/>in reverse drawing order"]
    TAKEN{{"handled, or a press<br/>on a focusable view?"}}

    SIZE["root takes the new size,<br/>groups run layout"]
    APP["App#on_event"]
    FRAME(["one frame, once no event is waiting"])

    EVENT --> KIND
    KIND -->|"key, paste"| CHAIN --> KEYTAKEN
    KEYTAKEN -->|yes| FRAME
    KEYTAKEN -->|no| TAB
    TAB -->|yes| MOVE --> FRAME
    TAB -->|no| SHORT --> SHORTTAKEN
    SHORTTAKEN -->|yes| FRAME
    SHORTTAKEN -->|no| OPEN
    OPEN -->|"yes: consumed"| FRAME
    OPEN -->|no| APP

    KIND -->|mouse| PRESSED
    PRESSED -->|yes| HOLDER --> FRAME
    PRESSED -->|no| RAISE
    RAISE -->|no| UNDER
    RAISE -->|yes| FOCUSWIN --> THROUGH
    THROUGH -->|yes| UNDER
    THROUGH -->|no| FRAME
    UNDER --> TAKEN
    TAKEN -->|yes| FRAME
    TAKEN -->|no| OPEN
    APP --> FRAME

    KIND -->|resize| SIZE --> FRAME

    classDef seam stroke:#c47f00,stroke-width:3px
    class CHAIN,UNDER seam
```

**A key that nobody on the focus chain wants is offered again, to the rest of the
tree, as a shortcut.** Window keys need this: with the focus on a status bar, the
desktop beside it is not on the chain and would never see them. Turbo Vision's
post-process phase did the same. Coming last means a view that has the focus can keep any
key for itself. Windows out of focus are left out, so a shortcut cannot act on
something the user is not working in.

The window keys are settings of `Desktop`: `next_window_key`, `previous_window_key` and
`arrange_key`. Nil turns one off, for an application that needs the key.

**The mouse goes in reverse drawing order until something handles it**: the topmost
view, then what is beneath it, then their parent, which was drawn before them all. So
one rule covers both a click falling through a cosmetic label onto a button, and a
click on a group's empty space reaching the group. A view is transparent to the mouse
unless its `handle` returns true, and may decide for each event.

The exception is a press on a focusable view, which focuses it and stops there. A text
field should not have to handle the mouse just to be clicked into.

**Whoever takes a press gets the rest of the drag**, with coordinates that may lie
outside it. Otherwise a fast drag would outrun what it is dragging. If that view has
left the tree, the rest of the drag is dropped rather than sent to a view that never
saw it begin.

The wheel goes to what is under the pointer and never moves the focus.

**A view that follows the pointer is told when it leaves**, by `View#pointer_left`. There is no event for entering:
the first move that a view takes is that. Moves are only reported when an application asks for them with
`MouseTracking::Motion`. It is not the default, because each cell that the pointer crosses is then an event and a
frame, and over SSH also a message.

---

## Appendix A -- Deliberately unsupported

Not supported     |Why                                                                                               
------------------|--------------------------------------------------------------------------------------------------
A layout object    |`Row` and `Column` are groups. See section 1.
Redrawing one view|See section 1.                                                                                    

---

## Appendix B -- Traps

**Symptom: a view never appears.** Its bounds are still empty. `Group#add` does not run
the group's `layout`, which waits for the size to change: after adding a view to a
group already on screen, call `layout`. The same goes for a dialog whose buttons are
added to its content after it was made. `Dialog#button` does this itself.

**Symptom: a view changed by another fiber is out of date until a key is pressed.** It
was changed directly and not through `App#post`, so nothing woke the loop.

**Symptom: clicks reach the window behind.** A subclass of `Window` overrides `handle`
without calling `super`, which is what stops the mouse.

**Symptom: a group's children stop being drawn.** It overrides `draw` without calling
`super`.
