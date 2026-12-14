# Native decoder regression tests

Run from the package root with a C99-compatible compiler:

```sh
cc -std=c99 -Wall -Wextra -Werror -Isrc \
  tools/native/test-keyparse.c src/keyparse.c -o /tmp/prismrepl-keyparse
/tmp/prismrepl-keyparse
```

On Linux or macOS with a compiler that supports sanitizers, add
`-fsanitize=address,undefined -fno-omit-frame-pointer` to the compile command.
The test checks all valid Unicode scalar values, representative terminal key
encodings, SGR mouse presses/releases/wheels/modifiers, overflow handling, and
100,000 deterministic malformed input cases. It distinguishes Ctrl+J from Enter.
It requires no R installation and does not change terminal settings.

The R tests in `tests/testthat/test-native.R` separately check parser status,
lazy binding inspection, native routine registration through the package, and
non-interactive terminal detection.

On POSIX systems, after installing the package, also run:

```sh
python3 tools/native/pty-termios.py
python3 tools/native/pty-exit.py
python3 tools/native/pty-io.py
```

Set `PRISM_R` to choose an R executable. This starts the fullscreen REPL in a
real pseudo-terminal, executes `q('no')`, and checks that exit finalizers restore
the main screen and the exact original terminal input settings. This covers R
process exit, which does not follow the REPL's normal return path.

The shared `tools/pty_support.py` snapshot first issues `FIONREAD` on macOS.
Darwin sets the transient `PENDIN` state bit when canonical input is restored;
its input-availability query resolves that state without reading or flushing
queued input. The tests then compare every termios field exactly. They do not
mask a flag or replace the runtime's `TCSANOW` restore with an input flush.
`pty-termios.py` needs no R installation and checks query ordering, a raw-mode
round trip, preserved typeahead, and detection of a genuine changed echo mode.
The kernel behavior is documented in Apple's
[terminal flags](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/termios.h)
and [TTY implementation](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/tty.c)
(`ttioctl_locked`, `FIONREAD`, `ttnread`, and `ttypend`).

`pty-io.py` verifies native buffered UTF-8 writes through a real PTY, including
intentional bypass of R output sinks, optional synchronized frame delimiters,
mouse press, drag and release coordinates and modifiers, Ctrl+J, literal newlines in bracketed
paste, mouse opt-out, and exact restoration of input modes. It reports the time
to write 250 assembled 24-row frames. That measurement covers the transport
path, not the redraw speed of a graphical terminal emulator.

The Windows ConPTY smoke test also injects Ctrl-drag input. Its optional real
clipboard check is enabled with `PRISM_TEST_CLIPBOARD=1` on disposable CI runners.
It copies a rectangular Unicode selection through `CF_UNICODETEXT`, reads it
back, and verifies that right-click paste stays editable until Enter. Existing
Unicode text is restored when available. A non-text clipboard cannot be restored
by that probe, so the clipboard check is opt-in for a developer's desktop.

The mouse input layer requests xterm button-motion mode 1002 together with SGR
coordinates and disables both at cleanup. Windows uses `MOUSE_EVENT_RECORD`
and restores its original console input mode. Clipboard strings cross the
Windows API as UTF-16; R strings and POSIX helpers use UTF-8. The shared selection
model copies complete grapheme clusters and removes terminal style codes.

Primary API references:

- [Windows clipboard operations](https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-operations)
- [SetClipboardData ownership and allocation](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setclipboarddata)
- [Xterm mouse and OSC control sequences](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html)

`tools/pty-basic.py` separately checks the host console fallback. Before its
single Ctrl+D event, it waits for the host editor's actual terminal preparation
when R reports command-line editing support. The inline harness likewise waits
for a fresh native input protocol marker and raw terminal mode before typing.
Output and prompts can appear before input is ready; sending a submit CR during
that transition can let canonical input translate it into the Ctrl+J newline
shortcut. These barriers use observed state rather than fixed settling sleeps.
No production terminal behavior is changed by either test barrier.

## Windows console integration

After installing the package, run from its repository root in PowerShell:

```powershell
pwsh -NoProfile -File tools/windows-conpty-transport.ps1
pwsh -NoProfile -File tools/windows-console-smoke.ps1
```

Pass `-Rterm C:\path\to\Rterm.exe` to select a particular R installation and
`-LogPath path\to\console.log` to select the captured terminal log. The test
requires Windows 10 version 1809 or later and the Rtools corresponding to R.
The package itself has no PowerShell, C#, or .NET dependency.

The test creates a real Windows pseudoconsole with `CreatePseudoConsole`, then
starts Rterm inside it. The test host requests fresh standard console handles
with `STARTF_USESTDHANDLES` and zero-valued handles, as in Windows Terminal,
so a redirected CI host cannot divert Rterm I/O into the workflow log. The
independent transport test verifies captured output and generated responses
from cmd.exe without loading R. Both R probes resolve R.exe, Rterm.exe and
Rscript.exe from the bin directory reported by the selected Rscript. This
prevents a preinstalled R release from replacing the requested R-devel or
minimum-version installation. The transport is also tested in CI with host
streams redirected by the runner. It reads output on a separate thread to prevent pipe
deadlocks. A small test-only DLL starts the console with virtual terminal
processing disabled and code page 437. The assertions verify that:

- A session output handle enables VT processing and UTF-8 output.
- Closing a line editor or resetting input preserves the output session.
- Closing the output handle restores both output modes and the original code page.
- Buffered UTF-16 console writes preserve Unicode even if the output code page
  changes, and the renderer bypasses R output sinks.
- Injected Win32 mouse presses, releases, and wheel events produce one-based
  viewport coordinates; the original input mode returns after input closes.
- Ctrl+J arrives as a newline shortcut and VK_RETURN remains Enter. A complete
  expression followed by Ctrl+J does not execute until an explicit Enter.
- Custom Ctrl/Alt digit and punctuation shortcuts preserve their modifiers;
  Ctrl+Space and zero-character console records use the active keyboard layout.
  AltGr stays text input. Native Windows F13 and F24 events are checked too.
- Warning, error, and message labels appear in the fullscreen transcript.
- Unicode identifiers and Unicode output survive the Windows input/output path.
- Bracketed paste requires an explicit Enter, cancellation recovers, Tab completes,
  and Alt+M inserts a pipe.
- Resizing ConPTY changes the native viewport dimensions and paint coordinates
  stay within the resized viewport.
- The output stream contains truecolor SGR. A seeded primary-screen marker
  disappears during fullscreen editing and returns after exit, including when
  ConPTY expresses the buffer transitions as screen redraws.
- Leaving the REPL restores the original output settings.

`ConptyHost.cs`, `ConsoleInput.cs`, `windows-input-worker.ps1`,
`windows-input-roundtrip.ps1`, `windows-console-probe.c`, and
`windows-console-session.R` are test infrastructure. The native-input worker
uses `AttachConsole`, `CONIN$` and `WriteConsoleInputW` to queue actual key
records without serializing them through ConPTY's VT parser. Its independent
round-trip check uses `ReadConsoleInputW` and verifies the exact UTF-16 units
and modifiers. The raw pipe transport check remains separate. Ordinary Rterm
input uses a separate request that waits until Prism's native input mode is
no longer active, since Rterm may leave processed input enabled. The native
worker queries only `CONIN$` and `GetConsoleMode`. Before writing any records,
it tolerates a bounded retry of `AttachConsole` error 1 while the target remains
alive. Other errors and target exit remain fatal; the record write itself is
never retried by this policy. The portable `test-windows-console-input.ps1`
exercises the actual retry loop with controlled API results and a simulated
clock. The host includes the target PID, running/exited state, exit code when
available, and a bounded transcript tail in failures. An exited child has its
output drained before capture. The raw artifact remains available too.
For screen readiness,
`windows-screen-state.ps1` and `windows-screen-state.py` replay the actual
ConPTY output bytes with the same pure VT model used by the POSIX probes
and additional differential-update operations. No `CONOUT$` readback or
cursor-info call in a separate console client is required. The probe drains
pending output before checking the final cursor reset. Completed child
processes use the shared `Assert-PrismSessionExit` helper: wait for exit,
finish and drain ConPTY output, then require exit status zero and a generated
success marker in the final capture. A process-exit event alone does not mean
that the reader has received the final output. The portable
`test-windows-session-completion.ps1` exercises this ordering with deterministic
delayed-output, missing-output, error and timeout fixtures. On Windows the reset
uses `OSC 112 ; BEL`: the empty-payload separator is required by older console
parsers. The strict final reset assertion accepts the equivalent forms with
or without that separator. The Windows shell-return pause uses a temporary
native input reader, because R 4.5.0's ordinary line reader can consume
<kbd>Ctrl</kbd>+<kbd>C</kbd> without returning. The host checks the visible pause
prompt and native input mode before sending either continuation key.
The launcher probe
uses explicit top-level activation on Windows, verifies a restored ordinary
prompt and input mode (even when ConPTY redraws rather than forwarding an
exact alternate-screen exit sequence), then executes an ordinary R command
and checks removal of the startup callback. Python 3.8+ is required only for
these tests; it is not a package dependency.
They are excluded from the built CRAN source tarball with
the rest of `tools/`. A Windows CI result is required before describing this
integration test as passed; running the POSIX tests does not test Windows.

Microsoft API references:

- <https://learn.microsoft.com/en-us/windows/console/creating-a-pseudoconsole-session>
- <https://github.com/microsoft/Terminal/blob/main/src/cascadia/TerminalConnection/ConptyConnection.cpp>
- <https://learn.microsoft.com/en-us/windows/console/setconsolemode>
- <https://learn.microsoft.com/en-us/windows/console/attachconsole>
- <https://learn.microsoft.com/en-us/windows/console/writeconsoleinput>
- <https://learn.microsoft.com/en-us/windows/console/readconsoleinput>
- <https://learn.microsoft.com/en-us/windows/console/console-code-pages>
- <https://learn.microsoft.com/en-us/windows/console/console-screen-buffer-info-str>
- <https://learn.microsoft.com/en-us/windows/console/writeconsole>
- <https://learn.microsoft.com/en-us/windows/console/mouse-event-record-str>
- <https://learn.microsoft.com/en-us/windows/terminal/selection>
- <https://learn.microsoft.com/en-us/windows/terminal/customize-settings/actions>
- <https://learn.microsoft.com/en-us/windows/win32/inputdev/virtual-key-codes>
- <https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-mapvirtualkeyexw>

Protocol references:

- <https://invisible-island.net/xterm/ctlseqs/ctlseqs.html>
- <https://github.com/contour-terminal/vt-extensions/blob/master/synchronized-output.md>
- <https://sw.kovidgoyal.net/kitty/keyboard-protocol/>

The renderer uses one assembled native write per frame, with absolute cursor
positions and no added line feeds. POSIX writes retry only after interruption or
a partial write. Windows uses `WriteConsoleW` after one UTF-8-to-UTF-16 conversion.
Private mode 2026 is opt-in because terminals differ in synchronized-output
support. Mouse mode requests button events and SGR coordinates while an input
handle is open; every input cleanup disables those requests. Shift preserves
ordinary text selection in Windows Terminal and terminals with the same bypass.
Alt+Enter is a Windows Terminal fullscreen shortcut by default, so Ctrl+J is the
portable default for inserting an editor newline.

The decoder recognizes F1 through F24 via Win32 console records, F13 through
F20 via the documented xterm/VT220 sequences, and F13 through F24 via the kitty
CSI-u functional codes. The application does not take over the terminal's
global shortcut configuration. Keys reserved by the terminal, and combinations
that the terminal sends as identical bytes, remain terminal dependent.
