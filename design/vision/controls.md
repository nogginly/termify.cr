# Termify Design -- Vision: controls

Part of the [Vision design](./README.md). Views to build applications from:
labels, text fields, buttons, check boxes, lists,
pull-downs, and a view that scrolls.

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

**Any of them can be disabled**, by `enabled = false`, and none has code for it. The groups around it
leave it out, and the painter it is given draws everything faded. See
[windowing](./windowing.md#2-focus) for what that means for events.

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
and magnifiers.

**It is a bar**, since it stands between two characters. A block on the one after it hides that:
Shift-Left with the block on a letter selects the letter before, which looks wrong and is right.
The shape is for the whole session, as every view that has a cursor so far edits text. It replaces
what the user has set, so `App.run` can be given `cursor: :terminal`, or another shape. The user's
own comes back whenever the screen is given back.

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

**`Editor` holds the text and the cursor**, and knows nothing of keys or drawing. A deletion is
"from the cursor to where a movement would end", so both use one table of targets.

**Keys are looked up in a table**, `Editor::KEYS`, of which each control has a copy to change.
They are the ones shells share. Several terminals on macOS send Alt-B for Option-Left, so each
form is bound. Ctrl-W goes back to a space, and Alt-Backspace only over letters and digits.

**What is deleted can be put back** with Ctrl-Y, unless it was a single character. Deletions in a
row count as one. There is one such text for the whole application, as in a shell.

**A selection is where it began, and the cursor.** Shift with a movement key keeps the first and
moves the second, so the table needs no entries for selecting. Any deletion then deletes what is
selected, which Ctrl-Y can put back, and leaving the field ends the selection.

**A field copies by asking its root**, with `View#copy`, and `App` has told the root what to do.
Where the cursor goes is a state, which `App` can ask for whenever it draws. Copying happens once,
at a moment that only the view knows.

**Ctrl-C does not copy.** It ends a program, and whether it should is for the application to say.
One that opens with `control_keys: false` gets it as a key, and can add it to `Editor::KEYS` as
`Editing::Copy`. A field leaves it alone when nothing is selected.

**The cursor is hidden while text is selected.** It stands after the last character selected, or
on the first, and a cursor drawn as a block would look like one more selected.

**The mouse selects the characters at both ends**, the one pressed on and the one the pointer is
on. A terminal reports cells, so there is no pointing between two characters.

**Releasing the mouse copies**, since Terminal.app never passes Cmd-C on, and iTerm2 does not
by default. Without the CSI u protocol Ctrl-Shift-C cannot be told from Ctrl-C either. From the keyboard, Alt-W copies wherever Alt works.

**Highlighting is worked out from the text and kept beside it**, so what is copied, sent or put in a
history is plain text. A highlighter is a block that returns ranges of the text, each with the
name of a section. A pattern is a short way to write one, and a pattern with a block can also say
that a command does not exist, which no pattern knows.

The sections are the application's own, so a theme can change them. One is laid over the look of
the control, and here attributes do pass on, or the line under a field would have gaps. What is
selected is drawn over all of it.

The blocks are called again only when the text changes. So a path that is created while its name
is in a prompt keeps its look until the next key.

**Scrolling moves as little as it can**, and never leaves more empty room after the text
than the cursor needs. One column is kept for the cursor after the last character, so a
field shows one column less of a text that is longer than it.

**Enter is left to the views around the field** unless it has an `on_submit` block. A
dialog can then act on it.

By default a field is underlined, since on the terminal's own background nothing else
would show how wide it is.

---

### Several lines

`TextArea` and `TextField` are both a `TextInput`, which has the keys, the mouse and the
selection. What differs is how the text is laid out.

**A `TextArea` is as high as its text**, and a `ScrollView` around it limits that and scrolls. So
there is one thing that scrolls, and a prompt that grows is only a group that asks for its
height. It tells the groups around it when its cursor moves, so that the row stays in sight.

**Each place in the text belongs to one row.** Where a long line goes on, the place after the last
character of a row is also the one before the first of the next, and it counts as the latter. So
End stops before the last character of such a row, which is nearly always the space it broke at.

**One column is kept for the cursor**, as in a field. Text then never wraps because of the
cursor alone.

**Shift-Enter is not the only key for a new line**, as most terminals without CSI u send a plain
Enter for it, which submits. Alt-Enter works where Alt does, and Ctrl-J everywhere.

**Up in the first row and Down in the last go through a `History`**, if there is one, and a field
has only such a row. The application owns it: it says what was sent, and where to keep it. The
control never adds to it, as not every text that is submitted is accepted.

**Going up leaves the cursor in the first row, and going down in the last**, so that pressing the same
key again goes on to the next entry, however many rows each has.

**An old entry that is changed stays as it was sent.** The change is kept until the next text is
added, so that going to look at another entry loses nothing. Shells do the same.

**The file has a JSON string on each line**, so that a text of several lines is still one of them, and
a line that is damaged costs one entry. Only the user can read it, as prompts hold secrets. Two
programs that save to one file do not merge: the last one wins.

### Searching the history

**It has a field of its own**, in a popup, so that Escape leaves the prompt as it was. A search typed
into the prompt would have written over it.

**What is taken is gone to, not copied.** The history is then at that entry, as if the user had pressed
Up that many times, and Down leads back to the text that was being typed. The cursor goes to the
last row, so each Down is one entry, or as many rows as that has.

**Enter does not send**, unlike in some shells. A prompt may be long, and cost something.

**The popup keeps its size while the user types.** It usually opens upwards from a prompt, and the
field would move with each key.

**The keys go to one view and look as if they went to two.** The field has the focus, and with it the
cursor, and passes the arrows to the list. So the list is told to draw its row as if it had the
focus: `List#shows_focus`.

**The list has half of the width**, and `list_percent` changes that. It is a share and not a number of
columns, as the popup is as wide as the prompt.

### Completion

A `Completion` belongs to the application and has sources. The state of one, which list is open and
which entry is selected, belongs to the control.

```mermaid
graph TD
    TAB(["Tab"])
    OPEN{{"is a list open?"}}
    ASK{{"does a source offer anything?"}}
    NEXT["the focus moves on, as always"]
    ONE{{"one entry only?"}}
    COMMON{{"do all go on alike?"}}
    INSERT["insert that much,<br/>and ask the source again"]
    WAS{{"was the list open before?"}}
    TAKE["take the selected entry"]
    SHOW["only show the list"]

    TAB --> OPEN
    OPEN -->|yes| ONE
    OPEN -->|no| ASK
    ASK -->|no| NEXT
    ASK -->|yes| ONE
    ONE -->|yes| TAKE
    ONE -->|no| COMMON
    COMMON -->|yes| INSERT
    COMMON -->|no| WAS
    WAS -->|yes| TAKE
    WAS -->|no| SHOW
```

**A source says how much it replaces**, as there is no rule for words that suits `/help` and
`./src/main.cr` both.

**Each source says whether it is asked as the user types.** Commands are few, and a list helps to
find them. A list of files that opens in the middle of a sentence is in the way.

**The list takes only the keys that select, and Enter.** All others go on to the text, which narrows
it. Enter is left alone too when the selected entry is there in full, so `/quit` needs only one.

**The list closes when the cursor moves without typing**, since what is before it is then something
else. What comes from a history or from the program never opens one.

**An entry is not generic**, unlike a row of `List(T)`. One prompt mixes commands, files and macros,
so each source makes its entries from its own objects.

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

### A title that opens and closes

A `Fold` is a title with any view beneath it. **Closed, the view is hidden** and not removed, so it keeps what it
has, and text can go on arriving in it at no cost.

**The note at the right end tells how it went**, such as `12 s` or `failed`, so that a list of them can be read
without opening any. When there is not room for both, the title is cut and not the note.

**The title stays in sight as it opens.** A `ScrollView` at its end follows that, and would otherwise jump over what
was just opened. So a toggle counts as input, by the mouse too, and brings the focus into sight: the title goes to the
top of the view and the body beneath it.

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

## 7. Scrolling

A `ScrollView` shows part of a view that is higher than there is room for. The content is
placed at its full height, starting above the top edge, and the painter cuts off the rest.
So any view can be scrolled, and none of them knows that it is.

**The height comes from the content**, by [`height_for`](./windowing.md#1-a-tree-of-views). A
least and a greatest height belong to the scrolling view, and so apply to whatever is in it.

**The bar always has a column of its own.** If it had one only when needed, the content would
have to be measured at two widths, for every frame, and text would wrap anew as the bar came.

**What the user is working in is brought into sight** when another view gets the focus, or
when the one that has it uses a key. So a user may scroll away to read something, and stays
there until the next key. A view says which of its rows counts in `focus_row`, as a list does
for its selected one.

The router tells every group around a view that it used a key, in `Group#input_used`.
Comparing where the cursor is with the last frame was tried and is wrong both ways. Typing
in a field that scrolls sideways can leave the cursor where it was, and text that grows above
a field moves it although nobody touched it.

A view that shows in part stays where it is when it gets the focus. Otherwise a press on it
would move it from under the pointer, and the release would land somewhere else.

**Following the end is one rule** for text that arrives and for a change of size: at the end,
stay there, and otherwise keep the top row. A prompt that grows beneath a conversation needs
the second, and streaming needs the first.

**At either end, keys and the wheel are left alone**, for a scrolling view around this one. A
`List` does so with the wheel, but keeps the arrows, since leaving the list by holding a key
down is seldom meant.

A view with very many rows can draw only those in `Painter#visible`, as a label does. A group
does not draw children that are out of sight.

---

## 8. Popups

A `Popup` shows a view over everything else, such as a list to pick from. It hangs from a cell
of another view: beneath it, or above when there is more room there, and always on the screen.

**The focused view says what popup goes with it**, in `View#popup`, as it says where the cursor
goes. It is in no group, so nothing makes room for it or takes it out, and it follows its cell
when a window moves. The alternative was a layer in `App`, with `open` and `close`. Every view
with a popup would then have to close it when its window goes, or a dialog opens, and one of
them would forget.

**The focus stays where it is**, which is why a small `Dialog` would not do. Keys are offered to
the popup first, and what it leaves alone goes on to the focused view. The other order fails: a
text field with an `on_submit` block would take the Enter meant for a list.

**Having the focus and being open are separate.** When the focus leaves, the popup is dismissed,
and not only out of sight, or it would be back with the focus. Tab into a pull-down does not
open it.

**A press elsewhere closes it, and then does its usual work.** `Desktop#click_through` turns
that off, as it does for a press on a window out of focus. A press on the view the popup hangs
from is left to that view. Closing the popup first would have a click on an open pull-down
close it and open it again.

The frame is there so that a popup can be told from what is behind it without colours.

A `PullDown` is one row with a `List` in a popup. **Enter does not open it**, so that in a
dialog it still presses the default button, as with a check box. The space bar opens it and
picks from it. That is a rule of `PullDown` and not of popups, since a space typed while a list
of completions is open belongs to the text.

---

## Appendix A -- Deliberately unsupported

Not supported           |Why                                                                                                    
------------------------|-------------------------------------------------------------------------------------------------------
Undo                    |Planned, in [SCOPE](../../SCOPE.md). Ctrl-Y puts back what was last deleted.                           
A double click          |Planned, in [SCOPE](../../SCOPE.md). Vision does not count clicks yet.                                 
Several lines           |An editor is a different control: it needs a cursor that remembers its column, and scrolling both ways.
Text that is read only  |A disabled field cannot be selected from or copied. One that can, but not changed, is another thing.
Dragging the scrollbar  |It shows where the list is. The wheel, Page Up and Page Down move it.                                  
Scrolling sideways      |Text wraps. Code in a view for Markdown will want it.                                                  
Selecting several rows  |No use for it so far. A list of check boxes can be a `Group`.                                          

---

## Appendix B -- Traps

**Symptom: the list of a completion closes after Tab has inserted something.** The source no longer
takes the text for its own, as when its pattern allows letters only and what was inserted ends in a
hyphen. It must accept the start of any entry it offers.

**Symptom: Cmd-C does not copy.** The terminal kept it. `samples/vision/events` shows whether it
arrives, as `Super-'c'`. Ghostty passes it on when it has nothing selected itself, unless a setting
binds it otherwise. iTerm2 drops it by default, and Terminal.app always. Alt-W and releasing the
mouse copy in all of them.

A user of iTerm2 can have it send Alt-W instead: Settings, Profiles, Keys, Key Mappings, then add
Cmd-C with the action Send Escape Sequence and the text `w`. What is selected in iTerm2 itself is
copied as it is selected, by default. Having iTerm2 report the Command key as Super works too, but
takes Cmd-V and its other shortcuts away from it while the program runs.

**Symptom: Ctrl-Shift-C ends the application.** The terminal, or tmux, sent Ctrl-C for it: only the
CSI u protocol tells them apart. Alt-W and releasing the mouse copy there. An application can also
take Ctrl-C itself, as in [section 3](#3-text-fields).

**Symptom: a letter meant as a command is typed into a field.** Plain letters belong to
whatever has the focus, and reach `App#on_event` only if that leaves them alone. An
application with text fields should bind commands to keys with Ctrl that are not in
`Editor::KEYS`, or to function keys. It can also remove a key from the field's `keys`.

**Symptom: the cursor is still a block in a text field.** The terminal, or tmux for it, does not
have the sequence for shapes, DECSCUSR. Nothing else is affected.

**Symptom: in tmux, the cursor is a steady block after the program has quit.** The user's own shape
was asked for, and tmux sends what the terminal's description has for that, which is often a block.
This in `.tmux.conf` corrects it: `set -as terminal-overrides ',*:Se=\E[0 q'`.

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

**Symptom: a `ScrollView` does not scroll.** Its content has no `height_for`, or a group in it
does not add up those of its children. A `Column` does, if each child has a wish or a size.
A `List` has none, so give it a number of rows.

**Symptom: a popup comes back when the focus does.** The block given to `Popup.new` does not make
`View#popup` return nil.
