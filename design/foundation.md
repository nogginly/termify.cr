# Termify Design -- Foundation: ANSI, Terminal, ScrollRegion

The layer below everything else. See the [index](./README.md) for how the design
documents fit together.

---

## 1. Terminal and ANSI

`ANSI` holds the sequences and the colour helpers. Its sub-modules — `Cursor`,
`Screen`, `Clear`, `Mouse` — are **not** included into `ANSI`; callers use
`ANSI::Cursor.up(3)`. Method names omit a redundant prefix because the module
already supplies the context.

`Terminal` is one class, not a hierarchy. `terminal.cr` holds the platform-neutral
behaviour and then requires exactly one of `terminal/unix.cr` or
`terminal/windows.cr`, chosen at compile time; each reopens the class and adds what
its platform needs. `enter_raw_input` arrives from `tcgetattr`/`tcsetattr` on Unix,
and on Windows from console modes plus a `FlushConsoleInputBuffer` so queued input
cannot corrupt a query's reply. A target that is neither raises at compile time.

`enter_raw_input` returns a `RawInput` that restores the previous settings and
does nothing when asked twice, so a signal handler and an `ensure` can both call
it; `with_raw_input` is the block form built on it. Raw mode turns off line
buffering and echo only: signal keys such as Ctrl-C still raise signals.
`enter_raw_input(all_keys: true)` also delivers those keys, Ctrl-S among them, as
input, and tells Enter from Ctrl-J. Whoever asks for that must act on Ctrl-C and
Ctrl-Z itself, with `interrupt_process` and `suspend_process`, which signal the
whole process group as the terminal would. The group matters when another program
started this one: the shell waits for that program, and stopping only the child
leaves a terminal that nobody is reading.

`Termify.terminal` memoises a singleton of that class.

`Terminal` owns an `input`/`output` pair, defaulting to `STDIN`/`STDOUT` and
supplied at construction. Everything built on it writes through `output` rather
than reaching for `STDOUT`, which is what stops a caller and its terminal
addressing different devices.

Any query of this shape -- write a request, read a reply -- needs a terminal on
*both* ends, since the request leaves by the output and the answer arrives on the
input. `interactive?` is that condition, named once and asked by `query` before
it writes anything; overriding it is how a spec reaches the reply parsing with
both ends in memory. `query(request, terminator, limit)` is the one place a reply
is read; `cursor_row` is built on it. `output_tty?` asks only about the output,
for callers that draw but need not ask. Raw mode is gated separately, on whether the input is
a file descriptor attached to a tty, because a spec that answers `interactive?`
with yes must not thereby put the real terminal into raw mode. `cursor_row`
returns `DEFAULT_CURSOR_ROW` when ungated, and bounds the read besides.

A reply is read a byte at a time with the input's buffering off, so whatever
follows it stays in the device. `duplicate_input` relies on that: it returns a
second handle on the same device, for a reader that must be stoppable. A fiber
blocked reading a descriptor cannot be cancelled, but closing the descriptor ends
the read, and closing the duplicate leaves the input open.

A reply is also bounded in time. `with_raw_input` keeps `VMIN` 1 and `VTIME` 0,
which `ScrollRegion` depends on; the bound comes instead from `read_timeout` on
the input, set per character to whatever remains of `query_timeout` (1 second by
default) and restored afterwards. A terminal that never answers costs one
timeout and the query's default answer. On Unix this works because Crystal opens
a terminal on stdin as a non-blocking descriptor run by its event loop, and raw
mode does not change that. A spec reaches it with one end of an `IO.pipe` that is
never written. A local reply was measured at 27 ms on macOS and 80 ms on Linux,
so the default leaves room for a slow ssh link; firing too early is the worse
failure, because it silently answers with a default.

`size` asks a third question: is the output a device that can be measured? It
needs no reply and touches only the output, so it answers even when the input is
redirected -- `cat file | app` still learns its width. It measures the output
device (`TIOCGWINSZ` on Unix, `GetConsoleScreenBufferInfo` on Windows), then falls
back to `COLUMNS` and `LINES`, then to `DEFAULT_SIZE`. `size_source` reports which
answered. The device lookup is a private `device_size` that each platform file
implements and a spec overrides. Noticing a resize is not part of `Terminal`.

`ScrollRegion` constrains output to a fixed-height scroll region: `start`
reserves lines, queries the cursor row, and sets the region; `stop` restores
full-screen scrolling. Height is clamped to 3..10.

It sits beside `Terminal` rather than inside `ANSI` because it depends on
`Terminal`, and `ANSI` sits below `Terminal`, not above it. The layering is
`ANSI` (constants and pure functions, no terminal present), then `Terminal` and
`ScrollRegion` (stateful, talk to a real device), then anything built on those.
`Markdown` uses `ANSI` alone.

---

## Appendix A -- Deliberately unsupported

Not supported                                |Why                                                                                                                                          
---------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------
Platforms other than Linux, macOS and Windows|`Terminal` needs platform termios or console APIs. Unsupported targets should fail at compile time.                                          
Fiber-safe `Termify.terminal`                |The singleton is memoised without a lock. Single-threaded use is safe; under `--threads` it is not. Not worth a mutex until someone needs it.

---

## Appendix B -- Traps

Things that cost a session once. Each entry leads with the symptom, so the
situation is recognisable when it recurs.

**Symptom: a module-level method exists but the call fails to compile.**
`include` does not forward `def self.*` methods — they stay on the defining module.
`ANSI.cursor_up` cannot work merely because `Cursor` was included into `ANSI`;
`ANSI::Cursor.up` is the only valid call site.

**Symptom: characters such as `[12;1R` appear as if the user had typed them.**
A reply that arrives after its query timed out is still in the input, and the
next read takes it as typing. Discarding pending input after a timeout only
narrows the window, since a reply can arrive later still. The fix is to read
replies until an answer every terminal gives, which is how `Session` negotiates.

**Symptom: input goes missing although `read_buffering` is off.** `read_char` and
`gets` call `peek`, which fills the buffer whatever that setting says. Only
`read_byte` and `read(slice)` honour it.

**Symptom: a Windows override of a `Terminal` method is silently ignored, or
`previous_def` fails to find anything.** The platform files reopen the same class
rather than subclassing it, so an override replaces the earlier definition and
reaches the original only through `previous_def`. That works solely because
`terminal.cr` defines the method before requiring the platform file; reorder the
requires and the override becomes the only definition, with no warning. The
methods must also be instance methods -- `color_supported?` was originally a class
method, back when this was inheritance, and the override did nothing at all.

**Symptom: background colour codes look wrong by ten.** `Colorize::ColorANSI` enum
values *are* the ANSI foreground codes; background is foreground plus ten.
