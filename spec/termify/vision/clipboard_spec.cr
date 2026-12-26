require "../../spec_helper"
require "../../../src/termify/vision"

private alias Clipboard = Termify::Vision::Clipboard
private alias Route = Termify::Vision::Clipboard::Route

private NO_COMMANDS = [] of String
private HELLO       = "\e]52;c;aGVsbG8=\a"

# Records the commands instead of running them. Only those in *working* succeed.
private class Recorded < Clipboard
  getter ran = [] of String

  def initialize(environment : Hash(String, String), @working : Array(String))
    super(environment)
  end

  protected def run(command : Array(String), text : String) : Bool
    line = command.join(' ')
    @ran << line
    line.in?(@working)
  end
end

# Runs whatever it is given.
private class Direct < Clipboard
  def try(command : Array(String), text : String) : Bool
    run(command, text)
  end
end

Spectator.describe Termify::Vision::Clipboard do
  # The commands tried, what was written to the terminal, and the answer.
  def copy(environment : Hash(String, String), working : Array(String), text : String = "hello") : {Array(String), String, Route}
    clipboard = Recorded.new(environment, working)
    terminal = IO::Memory.new
    route = clipboard.copy(text, terminal)
    {clipboard.ran, terminal.to_s, route}
  end

  let(nothing) { {} of String => String }
  let(ssh) { {"SSH_CONNECTION" => "10.0.0.1 5000 10.0.0.2 22"} }

  it "uses a command, and leaves the terminal alone" do
    expect(copy(nothing, ["pbcopy"])).to eq({["pbcopy"], "", Route::Command})
  end

  it "tries the commands of each display there is, until one works" do
    displays = {"WAYLAND_DISPLAY" => "wayland-0", "DISPLAY" => ":0"}
    expect(copy(displays, ["xclip -selection clipboard"]))
      .to eq({["pbcopy", "wl-copy", "xclip -selection clipboard"], "", Route::Command})
  end

  it "asks the terminal when no command works" do
    expect(copy({"DISPLAY" => ":0", "WAYLAND_DISPLAY" => ""}, NO_COMMANDS))
      .to eq({["pbcopy", "xclip -selection clipboard", "xsel --clipboard --input"], HELLO, Route::Terminal})
  end

  it "asks the terminal over SSH, and not the machine it runs on" do
    expect(copy(ssh, ["pbcopy"])).to eq({NO_COMMANDS, HELLO, Route::Terminal})
  end

  it "uses a display forwarded over SSH as well" do
    expect(copy(ssh.merge({"DISPLAY" => "localhost:10.0"}), ["xclip -selection clipboard"]))
      .to eq({["xclip -selection clipboard"], HELLO, Route::Command | Route::Terminal})
  end

  it "tells tmux by its own command, which reaches the terminal" do
    expect(copy(ssh.merge({"TMUX" => "/tmp/tmux-1/default,1,0"}), ["tmux load-buffer -w -"]))
      .to eq({["tmux load-buffer -w -"], "", Route::Tmux})
  end

  it "does without what an older tmux lacks" do
    expect(copy({"TMUX" => "/tmp/tmux-1/default,1,0"}, ["pbcopy", "tmux load-buffer -"]))
      .to eq({["pbcopy", "tmux load-buffer -w -", "tmux load-buffer -"], "", Route::Command | Route::Tmux})
  end

  it "wraps what goes through GNU Screen, in pieces that it accepts" do
    text = "x" * 300
    ran, written, route = copy({"STY" => "1.pts-0.host"}, ["pbcopy"], text)
    pieces = written.split("\e\\", remove_empty: true)
    expect(pieces.map(&.size)).to eq([252, 160])
    expect(pieces.join(&.lchop("\eP"))).to eq(Termify::ANSI::Clipboard.copy(text))
    expect({ran, route}).to eq({["pbcopy"], Route::Command | Route::Terminal})
  end

  it "sends nothing that is empty, or longer than a terminal takes" do
    expect(copy(nothing, ["pbcopy"], "")).to eq({NO_COMMANDS, "", Route::None})
    expect(copy(ssh, NO_COMMANDS, "x" * (Clipboard::TERMINAL_LIMIT + 1))).to eq({NO_COMMANDS, "", Route::None})
  end

  describe "running a command" do
    let(clipboard) { Direct.new({} of String => String) }

    it "gives it the text, and tells whether it succeeded" do
      file = File.tempname("termify-clipboard")
      expect(clipboard.try(["sh", "-c", %(cat > "$0"), file], "h\u00e9\nllo")).to be_true
      expect(File.read(file)).to eq("h\u00e9\nllo")
      expect(clipboard.try(["sh", "-c", "exit 3"], "x" * 1_000_000)).to be_false
      expect(clipboard.try(["no-such-command-here"], "hello")).to be_false
    ensure
      File.delete?(file) if file
    end
  end
end
