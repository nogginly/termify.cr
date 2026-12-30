# Termify.cr

A Crystal shard for rendering Markdown to terminal, with an emphasis on _streaming_ for the most part.
It also has an experimental layer, Vision, for full-screen terminal apps.

## AI Usage

See [DISCLOSURE](DISCLOSURE.md) for how I used AI for this project.

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     termify:
       github: nogginly/termify.cr
   ```

2. Run `shards install`

## Usage

```crystal
require "termify"
```

### Setup platform `Terminal`

```crystal
term = Termify.terminal
# Enable VT console
term.setup_console
# Ensure we restore terminal console settings
at_exit { term.restore_console }
```

`Terminal` stands on its own. It needs nothing from the Markdown renderer, so a
plain CLI tool can use it, and the `ScrollRegion` below, without rendering any
Markdown at all.

### Scrolling within part of the screen

`ScrollRegion` confines output to a fixed number of lines, so streaming text
scrolls within them while the rest of the screen stays put. Height is clamped
to 3..10.

```crystal
region = Termify::ScrollRegion.new(term, 5)
region.start
# ... anything printed now scrolls within those 5 lines
region.stop
```

See [`scrollcat`](./samples/scrollcat.cr) for a working example.

### Rendering Markdown

```crystal
Termify.render_markdown do |io|
  io.puts "# Hello"
  io.puts "_Hello_, **World!**"
end
```

### Custom stylesheet

Here's an example of a custom stylesheet (from [`md2term`](./samples/md2term.cr) sample):

```crystal
STYLESHEET = Termify.markdown_stylesheet({
  "h1"         => {
    bold: true,
    line_prefix: "# ".colorize(:dark_gray).to_s,
    newline_after: true
  },
  "h2"         => {bold: true, line_prefix: "## ".colorize(:dark_gray).to_s, newline_after: true, newline_before: true},
  "h3"         => {bold: true, line_prefix: "### ".colorize(:dark_gray).to_s, newline_after: true, newline_before: true},
  "h4"         => {bold: true, fg: "white", line_prefix: "#### ".colorize(:dark_gray).to_s},
  "h5"         => {bold: true},
  "h6"         => {bold: true},
  "code_block" => {
    fg: :light_cyan, line_number_format: "%3d: ",
    highlight_theme: "catppuccin-macchiato",
    gutter_style: {dim: true},
  },
  "code_inline" => {fg: :red},
  "html_tag"    => {dim: true},
  "block_html"  => {dim: true},
  "list_item"   => {newline_after: true, newline_before: true},
  "block_quote" => {line_prefix: "│ ", newline_after: true, newline_before: true, bg: "Grey7"},
})

Termify.render_markdown(STDOUT, STYLESHEET) do |md_io|
  # send your Markdown to `md_io`
end

```

### Progress while gathering

Most Markdown renders as it arrives. Two things cannot: a table needs every row
before it can size its columns, and a code block needs its whole body before it
can be syntax highlighted. When Markdown is streaming in slowly, output stops for
as long as that takes, and a reader cannot tell if the app has locked up.

Pass an `on_gather` handler to hear about it so you can control what to show and when.

```crystal
handler = ->(event : Termify::Markdown::GatherEvent) {
  case event.phase
  in .started?    then spinner.start(event.kind)
  in .progressed? then spinner.count = event.units # rows, or lines
  in .finished?   then spinner.stop
  end
}

Termify.render_markdown(STDOUT, STYLESHEET, on_gather: handler) do |md_io|
  # send your Markdown to `md_io`
end
```

Nothing is written between `Started` and `Finished`, so a spinner drawn on the
current line can be cleared before the finished block lands on it. A `Started` is
always followed by a `Finished`, including when a document ends mid-table, and a
handler that raises will not stop the render.

See [`md2term`](./samples/md2term.cr) for a working spinner, which reads slowly
enough that you can watch it.

### Full-screen apps (experimental)

Vision is a layer for full-screen terminal apps. It is opt-in and loads nothing
else from Termify, and its API may change before 1.0.

```crystal
require "termify/vision"

include Termify::Vision

Session.open do |session|
  loop do
    Painter.new(session.surface).text(0, 0, "Hello, 漢字. Press q to quit.")
    session.present

    case event = session.next_event
    when Key then break if event.char?('q')
    end
  end
end
```

`Session.open` takes over the screen and gives it back however the block ends,
including on an exception or Ctrl-C. Each `present` sends only the cells that
changed since the last one. `next_event` returns keys, pastes, resizes and, with
`Session.open(mouse: :drag)`, the mouse. Ctrl-Z suspends and `fg` redraws.

On top of that, `App.run` runs a tree of views: components that draw themselves and
handle events, rows, columns and forms that adapt to the size of the terminal, overlapping windows
that can be moved and resized, modal dialogs, themes,
and controls such as text fields and areas, buttons and lists. With
`require "termify/vision/markdown"` there is also a view that shows Markdown as it streams in.

See [`samples/vision`](./samples/vision) for a demo of each part, among them
[`windows`](./samples/vision/windows.cr), [`files`](./samples/vision/files.cr) and
[`assistant`](./samples/vision/assistant.cr), which has the shape of a whole app.

#### Building with an AI assistant

[`skills/termify-vision`](./skills/termify-vision/SKILL.md) teaches an assistant to build
apps and components with Vision. It comes with the shard, so it matches the version you
have. After `shards install`, link it to where your assistant looks for skills. For Claude
Code, from the top of your project:

```sh
mkdir -p .claude/skills
ln -s ../../lib/termify/skills/termify-vision .claude/skills/termify-vision
```

With an assistant that has no skills, ask it to read `lib/termify/skills/termify-vision/SKILL.md`
first. It is plain Markdown, and a fair introduction for people too.

## Credits

- [Tablo](https://github.com/hutou/tablo), for the table rendering
- [Tartrazine](https://github.com/ralsina/tartrazine), for the code syntax highlighting

## Development

See [DEVELOPMENT](./DEVELOPMENT.md)

## Contributions, by invitation!

*With apologies*, at this time contributions are *by invitation only* and limited to people I know and see often.

These are early days for _Termify_ and I am busy with family and work.

At this time I want to work on this at a manageable pace.
