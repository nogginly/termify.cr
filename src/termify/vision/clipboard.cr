module Termify::Vision
  # Puts text on the user's clipboard, by every way that might be the right one.
  # `App#copy` uses it.
  #
  # The clipboard is where the *user* is, and the program may run on another machine:
  #
  # 1. A command for the clipboard, such as `pbcopy` or `xclip`, when there is one
  #    that reaches a screen the user can see.
  # 2. tmux, which has to be told by a command of its own, since it ignores OSC 52
  #    from the programs in it unless set otherwise.
  # 3. OSC 52, which has the terminal do it, when there is no such command, or the
  #    program runs over SSH, or in GNU Screen.
  #
  # To have another way instead, override `#copy` and give `App#clipboard` an instance.
  class Clipboard
    # The ways by which a text was sent.
    @[Flags]
    enum Route
      # A command took it, so it is on a clipboard.
      Command
      # tmux took it. Whether it goes further is up to tmux and the terminal.
      Tmux
      # The terminal was asked, and does not say whether it did it.
      Terminal
    end

    # The most bytes given to a terminal. Some drop a longer sequence, or stall on it.
    TERMINAL_LIMIT = 100_000

    # How long a command may take.
    private TIMEOUT = 2.seconds

    # GNU Screen passes on what is in a device control string, up to 256 bytes a time.
    private SCREEN_CHUNK = 250

    # Variables that are set in a session over SSH or mosh.
    private REMOTE = {"SSH_CONNECTION", "SSH_CLIENT", "SSH_TTY", "MOSH_CONNECTION"}

    # Newer tmux passes the text on to the terminal with `-w`. Older has no such option.
    private TMUX = { {"tmux", "load-buffer", "-w", "-"}, {"tmux", "load-buffer", "-"} }

    # *environment* is that of the program.
    def initialize(environment : Hash(String, String) = ENV.to_h)
      @environment = environment
    end

    # Copy *text*, with *terminal* as the way to the terminal, and return how it was
    # sent: `Route::None` when it was not, as when it is empty.
    #
    # Waits for the commands, which take milliseconds, and gives up on one that takes
    # two seconds.
    def copy(text : String, terminal : IO) : Route
      route = Route::None
      return route if text.empty?

      route |= Route::Command if commands.any? { |command| run(command, text) }
      route |= Route::Tmux if set?("TMUX") && TMUX.any? { |command| run(command.to_a, text) }
      route |= Route::Terminal if ask_terminal?(route) && ask(terminal, text)
      route
    end

    # The commands worth trying, best first. `pbcopy` reaches the clipboard of the
    # machine it runs on. The others reach the display they are given, which over SSH
    # is only there when it is the user's own.
    private def commands : Array(Array(String))
      commands = [] of Array(String)
      commands << ["pbcopy"] unless remote?
      commands << ["wl-copy"] if set?("WAYLAND_DISPLAY")
      if set?("DISPLAY")
        commands << ["xclip", "-selection", "clipboard"]
        commands << ["xsel", "--clipboard", "--input"]
      end
      commands
    end

    # Run *command* with *text* as its input, and return whether it succeeded.
    #
    # Those for X11 and Wayland stay behind to hand out the text when it is pasted.
    # `setsid` takes them out of this program's process group, or Ctrl-C and Ctrl-Z
    # would end and stop them along with it.
    protected def run(command : Array(String), text : String) : Bool
      program = Process.find_executable(command.first)
      return false unless program
      arguments = command[1..]
      if setsid = Process.find_executable("setsid")
        arguments.unshift(program)
        program = setsid
      end
      finished_well?(Process.new(program, arguments, input: Process::Redirect::Pipe), text)
    rescue IO::Error
      false
    end

    private def finished_well?(process : Process, text : String) : Bool
      done = Channel(Bool).new(1)
      spawn { done.send(feed(process, text)) }
      select
      when success = done.receive
        success
      when timeout(TIMEOUT)
        process.terminate(graceful: false)
        false
      end
    end

    # A command may end without reading all of its input.
    private def feed(process : Process, text : String) : Bool
      begin
        process.input.print(text)
        process.input.close
      rescue IO::Error
      end
      process.wait.success?
    end

    # Someone can attach to GNU Screen from elsewhere later, so there a command is not
    # enough.
    private def ask_terminal?(route : Route) : Bool
      return false if route.tmux?
      route.none? || remote? || set?("STY")
    end

    private def ask(terminal : IO, text : String) : Bool
      return false if text.bytesize > TERMINAL_LIMIT
      sequence = ANSI::Clipboard.copy(text)
      if set?("STY")
        sequence.each_char.each_slice(SCREEN_CHUNK) { |chunk| terminal << "\eP" << chunk.join << "\e\\" }
      else
        terminal << sequence
      end
      terminal.flush
      true
    end

    private def remote? : Bool
      REMOTE.any? { |name| set?(name) }
    end

    private def set?(name : String) : Bool
      !@environment[name]?.presence.nil?
    end
  end
end
