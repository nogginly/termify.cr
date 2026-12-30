require "../../src/termify/vision/markdown"

include Termify::Vision

# Shows Markdown as it streams in, a few characters at a time, as from a model.
#
#   up, down, wheel   scroll. Scrolled up, the text stays there as more arrives
#   up, down          also go from one link or Copy button to the next, of those that show
#   Enter, Space      open a link, or copy. The last row says where a link goes
#   a                 show all the rest at once
#   r                 begin again
#   t                 change the theme
#   Escape            quit
#
# Resize the terminal to see the text laid out anew.
#
#   ops run samples/vision/markdown.cr
#   ops run samples/vision/markdown.cr -- README.md
SAMPLE = <<-MD
  # Why the tests fail

  The columns of a table are measured **before** its text has wrapped, so a
  *long* cell makes them `too_wide`. See [the design](./design/README.md) and
  [its schema](https://json-schema.org). Not every link is honest: [https://github.com](https://example.com/github).
  漢字 count as two columns each.

  ## What to change

  1. Measure the text after it has wrapped:
     ```crystal
     # The widest row of a cell, and not its text.
     def width(cell : String, room : Int32) : Int32
       Wrap.rows(cell, room).max_of { |row| Glyph.width_of(row) }
     end
     ```
  2. Then run the tests:
     - all of them, since other blocks use it too
     - with `-Dtest`
       - on ~~Windows~~ Linux and macOS

  > A table that is still arriving changes its shape.
  > > That is meant to be so.

  ```diff
  - widths = cells.map(&.size)
  + widths = cells.map { |cell| width(cell, room) }
  ```

  ```python
  def quoted(text):
      """A string that goes on
      over two lines."""
      return text or None
  ```

  | Step | What it does | Took |
  |------|--------------|-----:|
  | 1    | Measures the text **after** it has wrapped | 12 ms |
  | 2    | Runs `ops test` on every platform there is, and waits for all of them | 3,100 ms |

  ---
  That is all.
  MD

# Characters that arrive at a time, and how often.
CHUNK = 6
PAUSE = 30.milliseconds

def dark : Theme
  theme = Theme.new
  theme.set("markdown", Look.new(fg: "#c0caf5", bg: "#1a1b26"))
  theme.set("scroll-view", Look.new(fg: "#565f89", bg: "#1a1b26"))
  theme.set("markdown-heading", Look.new(fg: "#7aa2f7"))
  theme.set("markdown-code", Look.new(bg: "#24283b"))
  theme.set("markdown-button", Look.new(fg: "#c0caf5", bg: "#3b4261"),
    pointed: Look.new(bg: "#565f89"), copied: Look.new(fg: "#9ece6a"),
    focused: Look.new(fg: "#1a1b26", bg: "#7aa2f7"))
  theme.set("markdown-code-span", Look.new(fg: "#7dcfff", bg: "#24283b"))
  theme.set("markdown-quote", Look.new(fg: "#9aa5ce", italic: true))
  theme.set("markdown-marker", Look.new(fg: "#ff9e64"))
  theme
end

text = ARGV.first?.try { |path| File.read(path) } || SAMPLE
view = MarkdownView.new
shown = 0
scroll = ScrollView.new(view, follow: true)
status = Label.new

view.on_point_link { |url| status.text = url || "" }
view.on_link { |url| status.text = "An app would now open #{url}" }

screen = Column.new
screen.add(scroll)
screen.add(status, size: 1)

App.run(screen, mouse: MouseTracking::Motion) do |app|
  app.on_event do |event|
    next unless event.is_a?(Key)
    app.quit if event.name?(:escape)
    app.theme = app.theme == Theme::DEFAULT ? dark : Theme::DEFAULT if event.char?('t')
    if event.char?('a')
      view.append(text[shown..])
      shown = text.size
    elsif event.char?('r')
      view.source = ""
      shown = 0
      scroll.scroll_to_end
    end
  end

  spawn do
    loop do
      sleep PAUSE
      next unless shown < text.size
      app.post do
        view.append(text[shown, CHUNK]? || "")
        shown = Math.min(shown + CHUNK, text.size)
      end
    end
  end
end
puts "Session closed cleanly."
