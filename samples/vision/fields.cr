require "../../src/termify/vision"

include Termify::Vision

# Text fields in a window, with the terminal's own cursor in the focused one.
#
#   type, paste      insert at the cursor
#   left, right      move by whole characters; Home and End, or Ctrl-A and Ctrl-E,
#                    go to the ends
#   Ctrl-U, Ctrl-K   delete to the start or the end
#   Alt-B, Alt-F     move by words, and so do the arrows with Alt or Ctrl
#   Alt-Backspace    delete a word, and Alt-D the next. Ctrl-W deletes back to a space
#   Ctrl-Y           put back what was deleted, here or in another field
#   Shift            with any of the keys that move, select
#   Alt-W, Ctrl-X    copy or cut what is selected. So do Cmd-C and Ctrl-Shift-C, and
#                    Cmd-X, in terminals that pass them on
#   click            put the cursor there. Drag to select, which copies
#   space, down      open the list of sizes, in its field. Enter, space or a click picks
#                    one, Escape keeps the old one, and so does going elsewhere
#   Fixed            tick it to disable the size and its label
#   F2               disable the whole form, or enable it again. A size that was fixed
#                    stays disabled
#   Tab, Shift-Tab   move between the fields
#   Enter            show the text in a dialog. The cursor is gone until that closes,
#                    and is then back where it was
#   Ctrl-T           ask for a title for the window. Enter in the field presses the
#                    default button, OK, which does nothing while the field is empty
#   Escape           quit
#
# The third field is narrow, so its text scrolls. The line at the bottom is updated by
# `on_change`.
#
# Drag the window by its title: the cursor goes with it, and is hidden when it is
# beyond the edge.
#
#   ops run samples/vision/fields.cr

class Form < Group
  # The columns that each field has.
  WIDTHS = {24, 24, 8}

  getter fields = [TextField.new("Ada"), TextField.new("漢字 👨‍👩‍👧 e\u0301"), TextField.new("scrolls sideways")]

  @size = PullDown(String).new(["Small", "Medium", "Large", "漢字"])
  @fixed = CheckBox.new("Fixed")
  @labels : Array(Label)

  def initialize
    @labels = ["Name", "Wide", "Narrow", "Size"].map { |text| Label.new(text) }
    @changed = Label.new("Nothing changed yet")
    @labels.each { |label| add(label) }
    fields.each { |field| add(field) }
    add(@size)
    add(@fixed)
    add(@changed)
    fields.each(&.on_change { |text| @changed.text = "Changed: #{text}" })
    @fixed.on_change { |fixed| @size.enabled = @labels.last.enabled = !fixed }
    @size.on_change { |size| @changed.text = "Size: #{size}" }
  end

  def layout : Nil
    @labels.each_with_index { |label, index| label.bounds = Rect.new(1, index * 2, 7, 1) }
    fields.each_with_index { |field, index| field.bounds = Rect.new(9, index * 2, WIDTHS[index], 1) }
    @size.bounds = Rect.new(9, 6, @size.width, 1)
    @fixed.bounds = Rect.new(20, 6, @fixed.width, 1)
    @changed.bounds = Rect.new(1, 8, bounds.width - 2, 1)
  end
end

desktop = Desktop.new
form = Form.new
form.fields.each do |field|
  field.on_submit do |text|
    dialog = Dialog(Bool).new("Submitted", desktop.centered(30, 5), Label.new(" #{text}")) { }
    dialog.button("OK", default: true) { true }
    desktop.add(dialog)
  end
end
window = Window.new("Fields", Rect.new(4, 2, 38, 11), form)
desktop.add(window)

def ask_title(desktop : Desktop, title : String, &answered : String? ->) : Nil
  field = TextField.new(title)
  dialog = Dialog(String).new("Title", desktop.centered(30, 4), field, &answered)
  dialog.button("OK", default: true) { field.text unless field.text.blank? }
  dialog.button("Cancel") { dialog.cancel }
  desktop.add(dialog)
end

App.run(desktop) do |app|
  app.on_event do |event|
    next unless event.is_a?(Key)
    app.quit if event.name?(:escape)
    form.enabled = !form.enabled? if event.name?(:f2)
    ask_title(desktop, window.title) { |title| window.title = title if title } if event.char?('t', :ctrl)
  end
end
puts "Session closed cleanly."
