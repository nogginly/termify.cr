require "../../spec_helper"
require "../../../src/termify/vision"

private alias App = Termify::Vision::App
private alias Clipboard = Termify::Vision::Clipboard
private alias Event = Termify::Vision::Event
private alias Key = Termify::Vision::Key
private alias Painter = Termify::Vision::Painter
private alias Session = Termify::Vision::Session
private alias Style = Termify::Vision::Style
private alias Theme = Termify::Vision::Theme
private alias View = Termify::Vision::View

# Can be drawn on and asked; 6 by 1.
private class AppTerminal < Termify::Terminal
  def interactive? : Bool
    true
  end

  def output_tty? : Bool
    true
  end

  def size : Termify::Terminal::Size
    Termify::Terminal::Size.new(6, 1)
  end
end

# Shows what is typed, up to a `q`, which it leaves to the application.
private class Typed < View
  getter draws = 0
  getter text = ">"

  def focusable? : Bool
    true
  end

  def draw(painter : Painter) : Nil
    @draws += 1
    painter.text(0, 0, text)
  end

  def handle(event : Event) : Bool
    return false unless event.is_a?(Key)
    char = event.code.as?(Char)
    return false if char.nil? || char == 'q'
    @text += char
    true
  end
end

# Fills its background, in a section of its own.
private class Themed < View
  Theme.register("spec-app-view")

  def draw(painter : Painter) : Nil
    painter.on("spec-app-view")
  end
end

# Writes the text to the terminal as it is.
private class Plainly < Clipboard
  def copy(text : String, terminal : IO) : Clipboard::Route
    terminal << "[#{text}]"
    Clipboard::Route::Terminal
  end
end

private def coloured(color : Colorize::ColorANSI) : Theme
  Theme.new.tap(&.set("spec-app-view", Termify::Vision::Look.new(bg: color)))
end

Spectator.describe Termify::Vision::App do
  let(view) { Typed.new }
  let(app) { App.new(view) }

  it "draws once, then hands on only what no view handled" do
    unhandled = [] of Event
    app.on_event do |event|
      unhandled << event
      app.quit
    end
    terminal = AppTerminal.new(IO::Memory.new("\e[?62cabq"), IO::Memory.new)
    screen = Session.open(terminal, trap_signals: false) do |session|
      app.run(session)
      session.surface.to_s
    end
    expect({screen, view.text, view.draws, unhandled}).to eq({">     ", ">ab", 1, [Key.new('q')]})
  end

  it "draws again after each batch of events" do
    reader, writer = IO.pipe
    writer.print "\e[?62cab"
    app.on_event { app.quit }
    spawn do
      sleep 100.milliseconds
      writer.print "q"
    end
    screen = Session.open(AppTerminal.new(reader, IO::Memory.new), trap_signals: false) do |session|
      app.run(session)
      session.surface.to_s
    end
    expect({screen, view.draws}).to eq({">ab   ", 2})
  ensure
    reader.try(&.close)
    writer.try(&.close)
  end

  it "raises when the input ends before it quits" do
    terminal = AppTerminal.new(IO::Memory.new("\e[?62ca"), IO::Memory.new)
    expect { App.run(view, terminal, trap_signals: false) { } }.to raise_error(IO::EOFError)
  end

  it "runs a block when its time has passed, also for a view, and draws" do
    reader, writer = IO.pipe
    writer.print "\e[?62c"
    order = [] of String
    app.after(60.milliseconds) do
      order << "app"
      app.quit
    end
    view.after(20.milliseconds) { order << "view" }
    Session.open(AppTerminal.new(reader, IO::Memory.new), trap_signals: false) { |session| app.run(session) }
    expect({order, view.draws}).to eq({["view", "app"], 2})
  ensure
    reader.try(&.close)
    writer.try(&.close)
  end

  it "never runs a block for a view that no app shows" do
    ran = false
    Typed.new.after(Time::Span.zero) { ran = true }
    sleep 5.milliseconds
    expect(ran).to be_false
  end

  it "draws with its theme, and with another once that is changed" do
    red = coloured(Colorize::ColorANSI::Red)
    blue = coloured(Colorize::ColorANSI::Blue)
    app = App.new(Themed.new, red)
    seen = [] of Style
    reader, writer = IO.pipe
    writer.print "\e[?62cq"
    Session.open(AppTerminal.new(reader, IO::Memory.new), trap_signals: false) do |session|
      app.on_event do
        seen << session.surface[0, 0].style
        app.theme = blue
        app.post do
          seen << session.surface[0, 0].style
          app.post do
            seen << session.surface[0, 0].style
            app.quit
          end
        end
      end
      app.run(session)
    end
    expect(seen).to eq([Style.new(bg: Colorize::ColorANSI::Red), Style.new(bg: Colorize::ColorANSI::Red),
                        Style.new(bg: Colorize::ColorANSI::Blue)])
  ensure
    reader.try(&.close)
    writer.try(&.close)
  end

  describe "#post" do
    it "runs a block posted beforehand before the first frame" do
      app.post { view.handle(Key.new('x')) }
      app.on_event { app.quit }
      terminal = AppTerminal.new(IO::Memory.new("\e[?62cq"), IO::Memory.new)
      screen = Session.open(terminal, trap_signals: false) do |session|
        app.run(session)
        session.surface.to_s
      end
      expect({screen, view.draws}).to eq({">x    ", 1})
    end

    it "wakes the application to draw, and so does quitting, from another fiber" do
      reader, writer = IO.pipe
      writer.print "\e[?62c"
      spawn do
        sleep 50.milliseconds
        app.post { view.handle(Key.new('x')) }
        sleep 50.milliseconds
        app.quit
      end
      screen = Session.open(AppTerminal.new(reader, IO::Memory.new), trap_signals: false) do |session|
        app.run(session)
        session.surface.to_s
      end
      expect({screen, view.draws}).to eq({">x    ", 2})
    ensure
      reader.try(&.close)
      writer.try(&.close)
    end

    it "draws before running a block posted by another block" do
      reader, writer = IO.pipe
      writer.print "\e[?62c"
      draws = [] of Int32
      app.post do
        draws << view.draws
        app.post do
          draws << view.draws
          app.quit
        end
      end
      Session.open(AppTerminal.new(reader, IO::Memory.new), trap_signals: false) { |session| app.run(session) }
      expect(draws).to eq([0, 1])
    ensure
      reader.try(&.close)
      writer.try(&.close)
    end

    it "lets an exception in a block end the application" do
      terminal = AppTerminal.new(IO::Memory.new("\e[?62c"), IO::Memory.new)
      expect do
        App.run(view, terminal, trap_signals: false) { |running| running.post { raise ArgumentError.new("boom") } }
      end.to raise_error(ArgumentError)
    end
  end

  describe "#copy" do
    it "uses the clipboard it was given, while the app runs, for its views too" do
      output = IO::Memory.new
      routes = [] of Clipboard::Route
      app.clipboard = Plainly.new
      routes << app.copy("early")
      app.post do
        routes << app.copy("text")
        routes << view.copy("view")
        app.quit
      end
      Session.open(AppTerminal.new(IO::Memory.new("\e[?62c"), output), trap_signals: false) { |session| app.run(session) }
      expect(routes).to eq([Clipboard::Route::None, Clipboard::Route::Terminal, Clipboard::Route::Terminal])
      expect(output.to_s.scan(/\[(\w+)\]/).map(&.[1])).to eq(["text", "view"])
    end
  end
end
