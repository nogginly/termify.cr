# Termify Design -- Vision: theming

Part of the [Vision design](./README.md). How a component finds out what it looks
like. A theme is set in code, read from a file, or both.

---

## 1. Sections, looks and states

A `Theme` maps the name of a **section**, such as `button`, to a `Look`. A `Look` is a
partial style: every property has a value or is not set. A section can have further
looks for its **states**, such as focused.

`Style` cannot serve as a `Look`. Its colours default to the terminal's and its
attributes are flags, so it has no way to say "not set". An attribute has three answers
here, on, off and not set, so that a state can turn off what its section turns on.

**Components register their sections, with default looks.** An application's own
components do this exactly as the built-in ones do. A theme then holds only what differs,
and the registered names are what a misspelt one is checked against. Registration is
shared by all themes, since it says what exists and not how it looks.

**A name nobody registered raises an error** the first time it is drawn, and so does an
unknown state, even one that is false at the time. Drawing it plainly instead would hide
the mistake until somebody noticed a colour.

**There are no selectors.** A component names its section and its states, and the look
does not depend on where in the tree it is. A part that needs a look of its own is a
section of its own, marked by a hyphen: `window-frame`. A button that should look
different in one place names a different section.

**A section can start from another**, with `like:`. It is for a component made of others. The search of
a history has a list, which looks as lists do in the theme, until the theme sets
`history-search-list-row`. So an author who has styled lists is done, and one who wants the search
apart says only what differs. It is still no selector: the component names the section, and
that is the only place to look.

Each step of finding a style takes the other section first. So a state that is set for the other wins
over what the section sets for itself without one. When selected rows are yellow and the rows of
the search blue, the selected row of the search is yellow. The opposite would hide which row is
selected as soon as a theme coloured the rows.

**States are named arguments with a yes or no**, `focused: focused?`, rather than a list
of those that apply, which each component would need conditions to build. Their order is
their priority: a window being arranged is active too, and lists `arranging` last.

**A section also names its symbols**, such as the tick of a check box. A theme may replace them, by
`replace_symbols` or in a file. They belong to the section and not to a state: what is ticked is a symbol of
its own, `ticked`, and the component asks for the one it needs.

**A symbol must take up as many columns as the one it replaces.** So no view needs the theme to work out its size,
and another theme lays out nothing anew. The loader reports one that does not fit, and leaves it out. What it
cannot know is how wide a terminal draws it. Some draw a few symbols, such as `▸`, over two columns where Vision
counts one, and the rest of the row is then off by one. For that reason the defaults are plain, and whoever
has such a terminal can choose others.

Frames are left out. Their six characters belong together, and `border` names the set.

---

## 2. What a component is drawn on

```mermaid
graph TD
    BASE["start with the base:<br/>its colours, no attributes"]
    REG["the section, as registered"]
    OWN["the section, in this theme"]
    MORE{{"another state<br/>that applies?"}}
    SREG["the state, as registered"]
    SOWN["the state, in this theme"]
    STYLE(["Style"])

    BASE --> REG --> OWN --> MORE
    MORE -->|yes| SREG --> SOWN --> MORE
    MORE -->|no| STYLE

    classDef seam stroke:#c47f00,stroke-width:3px
    class BASE seam
```

Each look is laid over the result so far. Within one, `reverse` comes first and its
colours second.

**A colour nobody sets comes from the base**: the colours of the nearest container that
painted a background. A cell always has a background, so a label that sets none must be
given one. The terminal's own would punch a hole in a blue dialog. The text colour comes
with it, because whoever chose the background chose a colour that can be read on it.

**Attributes are not passed on.** CSS does pass on bold, because it styles documents,
where a bold paragraph should embolden the words in it. A window is not a paragraph, and
a bold window should not make its buttons bold.

**The painter carries the theme and the base.** `Painter#on` paints a background and
returns a painter with a new base, which the container gives to its children. A painter is
a value, so nothing needs restoring. A `View` that worked out its own style would have to
search its parents for what the painter already brings it.

A style passed to a painter is used as it is. `Style::DEFAULT` still means the terminal's
own colours. Leaving the style out means the base.

---

## 3. Reverse

**`fg` and `bg` are always the colours seen.** `reverse` exchanges the two that were
there before, and colours set with it or after it stay as they are.

The alternative was to treat reverse as terminals do, exchanging the final colours when
they are drawn. Take a button in white on green whose default for focused is `reverse`.
A theme that gives the focused one a yellow background would get yellow text on white.
Here it gets green text on yellow.

So with colours of its own, a reversed look needs no reverse from the terminal. The
terminal's own colours are the exception. Nobody but the terminal knows what they are,
and its background can be used for text only by asking for reverse. `Theme` therefore
tracks which of the two defaults each colour seen is, and asks for reverse only when they
have changed places.

Default looks for a state should use attributes and not colours. They are then still
right when a theme changes the colours of the section.

---

## 4. The sections Vision registers

Section                |States                         |Used for                                             
-----------------------|-------------------------------|-----------------------------------------------------
`window`               |                               |The background, and what is drawn on it with no style
`window-frame`         |`active`, `arranging`          |The frame and its border                             
`window-title`         |`active`                       |The title                                            
`dialog`               |                               |As `window`, for a `Dialog`                          
`dialog-frame`         |`active`, `arranging`          |As `window-frame`                                    
`dialog-title`         |`active`                       |As `window-title`                                    
`label`                |                               |Text that is only shown                              
`text-area`            |`focused`                      |A text area, for its whole size                     
`text-field`           |`focused`                      |A text field, for its whole width                    
`text-selection`       |                               |Text selected in one                                 
`disabled`             |                               |Laid over all that a disabled view draws             
`button`               |`default`, `focused`, `pressed`|A button, with its brackets                          
`check-box`            |`ticked`, `focused`, `pressed` |A check box, with its label                          
`fold`                 |`open`, `focused`, `pressed`   |The title of a `Fold`                                
`fold-note`            |                               |The text at the right end of it                      
`list`                 |                               |The background of a list, and its other rows         
`list-row`             |`selected`, `focused`          |The selected row                                     
`list-scrollbar`       |                               |The bar beside a list                                
`popup`                |                               |The background of a popup                            
`popup-frame`          |                               |Its frame                                            
`pull-down`            |`focused`, `open`              |A pull-down, with its mark                           
`scroll-view`          |                               |The background of a view that scrolls                
`scroll-view-scrollbar`|`focused`                      |The bar beside it                                    

`disabled` is a section and not a state of each. It is laid over what a view draws, by the painter that
the view is given, so it works for any component and for the labels in a disabled form. What it does not
set stays as drawn. A state for each section could make one control look different from another, which
nothing needs yet, and every component would have to support it.

The view for Markdown registers more when it is required: `markdown` for its background and plain text, and
sections that begin with `markdown-` for headings, markup, lists, quotes, tables, code and the buttons that copy. Each is laid over
`markdown`, one over another where markup is nested. The [schema](../../schema/vision-theme.json) lists them.
Those for code have colours, unlike the others, because highlighting is hard to do without. They are those of the
terminal's own palette.

These start from another, and have its states:

Section                        |Starts from     |Used for
-------------------------------|----------------|------------------------------------------------
`completion`                   |`popup`         |The background of the list of a completion
`completion-frame`             |`popup-frame`   |Its frame
`completion-list`              |`list`          |The list
`completion-list-row`          |`list-row`      |Its selected row
`completion-list-scrollbar`    |`list-scrollbar`|The bar beside it
`completion-about`             |`label`         |The text beside it
`history-search`               |`popup`         |The background of the search of a history
`history-search-frame`         |`popup-frame`   |Its frame, and the line beside the list
`history-search-field`         |`text-field`    |The field to search in
`history-search-list`          |`list`          |The list
`history-search-list-row`      |`list-row`      |Its selected row
`history-search-list-scrollbar`|`list-scrollbar`|The bar beside it
`history-search-about`         |`label`         |The whole of the selected entry

These have symbols:

Section                                  |Symbols
-----------------------------------------|------------------------------------------
`check-box`                              |`ticked`, `unticked`, between the brackets
`fold`                                   |`open`, `closed`
`pull-down`                              |`mark`
Each that ends in `-scrollbar`           |`track`, `thumb`
`markdown-marker`                        |`first`, `second`, `third`, for the depth of a list
`markdown-quote-bar`                     |`bar`
`markdown-rule`                          |`line`
`markdown-table-rule`                    |`line`, `cut`

By default frames are single, double when active and heavy while arranging, and a text
field is underlined. Buttons and check boxes are reversed when focused, and a default
button and the selected row of a list are bold. No default sets a colour.

A dialog has sections of its own, so that a question can stand out. They do not start from a
window's, or a theme that coloured windows would make the two alike. `Window#section` names
the one to use, and a subclass may override it for another kind of window.

`App#theme` can be changed at any time, and the next frame shows it. Everything is drawn
every time, so there is no other step.

---

## 5. Theme files

Theme files are JSON, because a schema can then check one in the editor, and because it
leaves no doubt about how a value is read, as YAML and INI do.

`Theme#load` lays a JSON file over a theme, one property at a time, so a file that sets
only a background keeps the text colour the application chose. `Theme#set` replaces a
whole section instead, because code that sets one says all it means to.

```json
{
  "$schema": "https://raw.githubusercontent.com/nogginly/termify.cr/main/schema/vision-theme.json",
  "sections": {
    "button": {
      "fg": "white",
      "bg": "#205080",
      "states": { "focused": { "bold": true } }
    }
  }
}
```

**States have a key of their own.** Beside the properties, a misspelt `blod` could not be
told from a state that the schema has not heard of.

**`schema/vision-theme.json` lets an editor check a file** as it is typed. It lists
Vision's own sections, and accepts others as long as what is in them is valid, since it
cannot know those of an application. It also accepts only one spelling of a colour's
name, where the loader takes any that `ANSI.color?` does. It is written by hand, and the
specs compare it with what is registered.

**The person who wrote the file is not the one who wrote the program**, so a mistake is
not an exception. `load` returns a list of problems, each with its line, and uses the
rest. It does not print them, because the screen may already belong to the application.
A file that is not JSON changes nothing, since nothing after the error can be trusted.

**A colour that cannot be read shows on the screen**, as white on magenta. Leaving it out
could make text impossible to read, such as black on a background that was never set.
Both colours are replaced, although one may be right: with only one, a look with two
mistakes would be magenta on magenta. The replacement is a `Look`, so an application
without colour can use another, or none. A wrong attribute or border leaves the text
readable, and is only reported.

---

## Appendix A -- Deliberately unsupported

Not supported                      |Why                                                                                                       
-----------------------------------|----------------------------------------------------------------------------------------------------------
Selectors, such as "button in menu"|See section 1.                                                                                            
Sizes and positions in a theme     |They belong to `layout`.                                                                                  
Attributes on a background         |`Painter#on` uses only the colours. An underlined or struck-through background would draw lines across it.

---

## Appendix B -- Traps

**Symptom: text in a window cannot be read, but only on some terminals.** The theme sets
the window's `bg` and not its `fg`, so the text has the terminal's own colour, which may
be close to that background. Set both.

**Symptom: a component has the terminal's background inside a coloured container.** It
passes `Style::DEFAULT`, or a style built from nothing. Leave the style out, or take it
from `Painter#style`.

**Symptom: a container paints its background, but its children do not take its colours.**
It passed `super` the painter it was given, and not the one `on` returned.
