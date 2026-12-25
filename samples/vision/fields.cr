require "../../src/termify/vision"

include Termify::Vision

# Text fields in a window, with the terminal's own cursor in the focused one.
#
#   type, paste      insert at the cursor
#   left, right      move by whole characters; Home and End, or Ctrl-A and Ctrl-E,
#                    go to the ends
#   Ctrl-U, Ctrl-K   delete to the start or the end
#   click            put the cursor there
#   Tab, Shift-Tab   move between the fields
#   Enter            show the text in a dialog. The cursor is gone until Escape
#                    closes it, and is then back where it was
#   Escape           quit
#
# The third field is narrow, so its text scrolls. The line at the bottom is updated by
# `on_change`.
#
# Drag the window by its title: the cursor goes with it, and is hidden when it is
# beyond the edge.
#
#   ops run samples/vision/fields.cr
class Label < View
  property text : String

  def initialize(@text : String)
  end

  def draw(painter : Painter) : Nil
    painter.text(0, 0, text)
  end
end

class Form < Group
  # The columns that each field has.
  WIDTHS = {24, 24, 8}

  getter fields = [TextField.new("Ada"), TextField.new("漢字 👨‍👩‍👧 e\u0301"), TextField.new("scrolls sideways")]

  @labels : Array(Label)

  def initialize
    @labels = ["Name", "Wide", "Narrow"].map { |text| Label.new(text) }
    @changed = Label.new("Nothing changed yet")
    @labels.each { |label| add(label) }
    fields.each { |field| add(field) }
    add(@changed)
    fields.each(&.on_change { |text| @changed.text = "Changed: #{text}" })
  end

  def layout : Nil
    @labels.each_with_index { |label, index| label.bounds = Rect.new(1, index * 2, 7, 1) }
    fields.each_with_index { |field, index| field.bounds = Rect.new(9, index * 2, WIDTHS[index], 1) }
    @changed.bounds = Rect.new(1, 6, bounds.width - 2, 1)
  end
end

desktop = Desktop.new
form = Form.new
form.fields.each do |field|
  field.on_submit do |text|
    desktop.add(Dialog(Bool).new("Escape closes", desktop.centered(30, 3), Label.new(" #{text}")) { })
  end
end
desktop.add(Window.new("Fields", Rect.new(4, 2, 38, 9), form))

App.run(desktop) do |app|
  app.on_event { |event| app.quit if event.is_a?(Key) && event.name?(:escape) }
end
puts "Session closed cleanly."
