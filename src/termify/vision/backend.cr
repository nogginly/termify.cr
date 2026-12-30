module Termify::Vision
  # Turns spans of a surface into bytes for a terminal.
  #
  # A frame is `#begin_frame`, any number of `#draw` calls, then `#end_frame`.
  # The frame is assembled in memory and written to the IO in one write and one
  # flush. Cursor position and style are unknown at the start of every frame,
  # so whatever else wrote to the terminal between frames cannot leave the
  # picture wrong.
  class Backend
    # Bytes written by the last completed frame.
    getter last_frame_size : Int32 = 0

    # Where the cursor is, or nil when unknown.
    @pen : {Int32, Int32}? = nil

    # Whether the terminal shows its cursor. A session hides it as it opens.
    @cursor_shown = false

    # Wrap each frame in DEC mode 2026 when *synchronized* is true. Send RGB
    # colours as the nearest of the 256 palette colours unless *truecolor*.
    def initialize(@io : IO, @synchronized : Bool = false, truecolor : Bool = true)
      @frame = IO::Memory.new
      @sgr = SgrState.new(truecolor)
    end

    def begin_frame : Nil
      @frame.clear
      @sgr.reset
      @pen = nil
      @frame << ANSI::Screen.begin_synchronized_update if @synchronized
    end

    # Write the cells of *span*. A wide glyph is written once, at its Lead;
    # the terminal advances past its Continuation by itself.
    def draw(surface : Surface, span : Span) : Nil
      move_to(span.x, span.y)
      (span.x...span.x + span.length).each do |column|
        cell = surface[column, span.y]
        next if cell.continuation?

        @frame << @sgr.transition(cell.style) << cell.glyph.char
        @pen = {column + cell.glyph.width, span.y}
      end
    end

    # Leave the terminal's cursor at (x, y), in view. Call it last in a frame,
    # since drawing moves the cursor.
    def show_cursor(x : Int32, y : Int32) : Nil
      move_to(x, y)
      @frame << ANSI::Cursor.show unless @cursor_shown
      @cursor_shown = true
    end

    def hide_cursor : Nil
      @frame << ANSI::Cursor.hide if @cursor_shown
      @cursor_shown = false
    end

    def end_frame : Nil
      @frame << @sgr.finish
      @frame << ANSI::Screen.end_synchronized_update if @synchronized
      @io.write(@frame.to_slice)
      @io.flush
      @last_frame_size = @frame.bytesize
    end

    # Move the cursor to (x, y) unless it is already there.
    private def move_to(x : Int32, y : Int32) : Nil
      return if @pen == {x, y}
      @frame << ANSI::Cursor.to(x + 1, y + 1)
      @pen = {x, y}
    end
  end
end
