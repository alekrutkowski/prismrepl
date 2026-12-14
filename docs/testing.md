# Testing and performance validation

[Documentation index](../README.md)

## Build and check from the repository

Run in the extracted repository directory's parent (adjust the folder name as needed):

```sh
R CMD build prismrepl-main
R CMD check --as-cran --no-manual prismrepl_0.7.0.9028.tar.gz
```

Remove `--no-manual` once LaTeX is working to check the complete PDF manual.
The 0.7.0.9028 source download is built with `R CMD build` and includes its
R-generated `Packaged` metadata. Check that exact tarball before release or CRAN
submission. Earlier convenience source-format downloads must first be rebuilt
with R. The strict archive gate requires an actual R-built archive.

## Documentation checks

After changing a documentation chapter or `DESCRIPTION`, run from the repository root:

```sh
python3 tools/sync-guide.py
python3 tools/check-docs.py
```

Use `py -3` or `python` instead of `python3` on Windows if necessary.
The offline check validates local links and headings, the installed guide,
current archive examples, all declared dependency credits, and the complete
built-in command/alias reference. It runs in the check and release workflows.
External sites are not fetched by this check.

The archive gate requires `inst/prismrepl-guide/guide.md` to match the generated
checkout guide, not merely to have the expected filename. The standard and
optional-reader checks and native release builds use the gate on their exact
R-built tarballs. The package tests also locate and read the guide in the
installed package. This catches accidental removal by build tools (such as
pkgbuild's cleanup of the vignette directory `inst/doc`) before release.

## Diagnose test failures

R CMD check prints only the tail of the test output. If a check fails, retain
and inspect the complete `prismrepl.Rcheck/tests/testthat.Rout.fail` file.
For successful checks the corresponding file is `testthat.Rout`. Do not infer
all failing test names from the final lines or change expectations just to
make checks pass. To isolate a particular test while developing from the
repository, install `pkgload` if needed and run:

```r
pkgload::load_all(".")
testthat::test_local(".", filter = "enhancement-editing|enhancement-viewers|launch-profile")
```

Run the full suite afterwards. For array-specific checks, use
`testthat::test_local(".", filter = "array-viewer")`. Native Shift+Tab events
use `key = "tab", modifiers = "shift"`; `backtab` is the viewer action.
Previous failures and fixes are retained in [VALIDATION.md](../VALIDATION.md).

## Terminal integration failures in CI

Numbered prompts have the form `[N] r>`. Terminal probes must use the shared
`matches_repl_prompt()` helper when waiting for an empty or staged editor,
while retaining checks for native input mode and a fresh redraw. The welcome
message is transcript content and may scroll away; the prefix probe checks
it on startup and tests the persistent status hint after changing the prefix.

Windows workflow installation steps resolve `R.exe` as an application because
PowerShell's case-insensitive `r` alias invokes command history. Use `-TotalCount 1`
when resolving R executables: hosted Windows images can have multiple paths for
one executable, and passing the resulting array to `&` is invalid. The Windows
console and launcher probes and the POSIX `tools/run-terminal-probes.py` runner
report each independent probe failure and fail the job if any probe fails.
Installation and prerequisite checks still fail immediately on error.

The full-screen, explorer, option, documentation and file-browser probes enable optional
synchronized output to inspect complete frames instead of partial PTY reads.
During a resize, the VT model retains the old geometry for queued old-size
frames until a complete repaint at the new size arrives. Cursor bounds are still
checked. The explorer waits for the final requested row after all navigation
keys before saving the exact screen that filter cancellation must restore;
an intermediate selection cannot satisfy this checkpoint. Before sending a
command from a reopened editor, check its real native
tty flags, current draft and bracketed-paste lifetime. The rich-documentation
probe explicitly selects the midnight palette and uses a private clipboard
helper. The shell probe checks the full restored terminal state after `repl()`
returns, while the controlling R process is still alive: Darwin can revoke the
slave device when the session leader exits.

Run the offline readiness fixtures with `python3 tools/test-pty-options-ready.py`
on POSIX. They exercise the actual readiness predicates with simulated terminal
frames, including closed input, numbered prompts and incomplete drafts.

Windows checks replay the actual ConPTY output with
`python tools/test-windows-screen-state.py`. Fullscreen restoration is verified
by seeding the primary screen, observing that its marker disappears during
fullscreen editing, and requiring it to return after `:quit`. This works when
ConPTY emits screen redraws instead of forwarding alternate-buffer sequences.
The host acknowledges the initial marker before the REPL starts, so a coalesced
first frame cannot invalidate the check. The Windows shell pause uses native
input for both <kbd>Enter</kbd> and <kbd>Ctrl</kbd>+<kbd>C</kbd>, including R 4.5.0.

The cursor reset includes an empty OSC payload on Windows (`OSC 112 ; BEL`).
Older console parsers require the separator before dispatching that command.
The test still requires an actual reset after the last cursor tint. Run
`python3 tools/test-windows-cursor-reset.py` with a C compiler on POSIX to check
the production reset writers against the older parser behavior.

Final Windows success markers are checked only after the child has exited
and ConPTY's output reader has drained. A process-exit notification can arrive
before the final output frame. The shared `Assert-PrismSessionExit` helper
requires both exit status zero and the generated marker in the final capture.
It is used by the launcher, console and independent transport probes.
Run its deterministic regression cases on any platform with PowerShell 7:

```powershell
pwsh -NoLogo -NoProfile -File tools/test-windows-session-completion.ps1
```

The fixture withholds the final output until drainage, and also checks real
failure cases such as a missing marker, nonzero exit, timeout and drain error.
Both Windows workflows run these cases before their live ConPTY probes.

The dedicated native Windows input worker retains its target process handle
for the whole session. It attaches on the first input/readiness request and
keeps that console association until worker shutdown. Each request still checks
the target and its input mode; key records are written once. This avoids repeated
console attachment during shell and full-screen transitions.

Only initial attachment can retry `ERROR_INVALID_FUNCTION` (Win32 error 1),
within the existing bounded window. Other errors, target exit and an exhausted
deadline still fail. After attaching, the helper ignores its own
<kbd>Ctrl</kbd>+<kbd>C</kbd> signals; the target's handling is unchanged. The host
stops the worker before closing ConPTY and draining final output.

Run the portable input-policy regression cases with:

```powershell
pwsh -NoLogo -NoProfile -File tools/test-windows-console-input.ps1
```

Compiler/profile probes use one total subprocess deadline for R startup and
all eight compiler queries. Individual `R CMD config` calls no longer receive
one tenth of that budget. A failure reports the query, child exit status,
timeout flag, result-file state and bounded captured output. The outer
`processx::run()` deadline and process-tree cleanup remain enabled. The parent
captures stdout and stderr in private files, then reads them after process-tree
cleanup. This prevents a Windows R launcher descendant from holding output
pipes open after the launcher times out. Failure-test mismatches identify the
fixture, missing diagnostic fragments and actual error. The timeout fixture
also checks elapsed time and rejects a child that continues through its sleep.

After process termination, deletion of the probe's private directory is verified.
Transient Windows file locks get a separate cleanup allowance of up to five
seconds, with short waits only after an unsuccessful deletion. This does not
extend the worker's deadline or repeat a compiler query. A permanent cleanup
failure reports the remaining paths together with the original probe diagnostic.
Portable fixtures simulate delayed file-handle release, permanent locks and
literal filenames containing brackets. They also verify that a successful
worker cannot return success while leaving its private directory behind.

Run the profile and persistent-repair regressions with:

```sh
Rscript --no-init-file --no-site-file tools/test-check-profile.R
Rscript --no-init-file --no-site-file tools/test-fix-check-flags.R
```

## Test coverage of the 0.7 features

| Area                      | Automated checks                                                                                                                                                                                                                          |
| ------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Shared editing            | Native chords, undo/redo branches, randomized grapheme edits, byte/line metadata, autopairs, input limits, history, completion, preference migration                                                                                      |
| Signatures                | Nested and named arguments, comments, strings, disabled hints, promises and active bindings, idle scheduling, native POSIX integration                                                                                                    |
| Reindent                  | Pipes, nested blocks, multiline strings, parse equivalence, idempotence, undo/redo                                                                                                                                                        |
| Source editor             | Find-next wraparound, find-all, literal replace/replace-all, empty replacement, rejected oversized edit, explicit save/discard/stage, encoding, BOM, newline style, external modification                                                 |
| Imports                   | Registry and safe assignment construction for every extension, paths and quoting, multiple files, name collisions, missing files, real fixtures and metadata, compressed files                                                            |
| Table explorer            | Stable sorting, original row positions, pagination, column navigation, filters, profile cache, deferred large searches, cancellation, matrices and data.table immutability                                                                |
| Array explorer            | Base R index equivalence for every slice of 3D/4D/5D fixtures, slice and axis navigation, dimnames, Unicode, cache invalidation, zero extents, singleton and list arrays, passive custom classes, bounded large-array pages, plain output |
| Model viewer              | Native lm/glm/fixest statistics, confidence intervals, missing/aliased terms, coefficient-free models, narrow widths, explicit safe binding selection                                                                                     |
| Native terminals          | POSIX full-screen and inline signature/undo/redo, Windows ConPTY undo/redo through actual input and evaluation                                                                                                                            |
| History and long input    | Stable numbered recall, duplicate submissions, eviction, multiline and Unicode wrapping, byte and line caps, clear/undo, paste overflow and recovery                                                                                      |
| Clipboard and subcommands | Bare import without clipboard access, exact and abbreviated subcommands, literal quoted arguments, timeout, invalid replies and private worker directory cleanup                                                                          |

Tests using optional packages skip when they are unavailable in ordinary checks.
The separate Windows/Linux reader CI jobs set `PRISM_REQUIRE_IMPORT_READERS=1`
and explicitly install and preflight all optional readers, including Arrow, fst,
qs2, readODS and foreign. They run `R CMD check --no-manual` with the full
installed library because `--as-cran` hides packages declared in `Enhances`.
The ordinary ten-platform/R-version check matrix and the six native release
builds still use `--as-cran`. Both reader jobs fail on warnings or errors.
A missing required reader is then an error rather than a skip. Genuine POR and
XLSM fixture tests still explicitly skip if those sample files are absent from
the installed upstream packages; extension routing is always tested. No external
files or network services are needed during test execution. The Feather fixture
uses Arrow IPC (the current Feather V2 format) and asserts that writing and
importing it issue no warnings, rather than suppressing deprecations.

The standard check workflow runs the four offline developer-tool tests as
independent steps after the package and terminal checks. Each runs if the
architecture and dependency setup succeeded, even if a different check
failed. These tests are still required to pass. Clock tests distinguish
one-time dependency initialization from clock verification and check that
success, error and timeout paths preserve caller options, environment and RNG
state. Failure diagnostics identify changed names, never their values.

## Compare responsiveness against the 0.6 baseline

Use the same R build, machine and settings, ideally an idle machine. Install the
baseline and candidate into separate libraries and use the candidate's identical
benchmark script for both. In Bash, with the working directory at the repository:

```sh
mkdir -p "$HOME/prism-benchmark/baseline" "$HOME/prism-benchmark/candidate"
R CMD INSTALL -l "$HOME/prism-benchmark/baseline" /path/to/prismrepl_0.6.10.tar.gz
R CMD INSTALL -l "$HOME/prism-benchmark/candidate" /path/to/prismrepl_0.7.0.9028.tar.gz
R_LIBS="$HOME/prism-benchmark/baseline" Rscript --vanilla tools/benchmark-enhancements.R baseline.tsv
R_LIBS="$HOME/prism-benchmark/candidate" Rscript --vanilla tools/benchmark-enhancements.R candidate.tsv
Rscript --vanilla tools/compare-enhancements.R baseline.tsv candidate.tsv
```

The comparator verifies matching R builds/platforms and workloads. It flags a
common operation if it is more than 15% slower and the increase exceeds 0.1 ms
per operation (per keystroke for the 200-edit sequence). The thresholds are
provisional practical screening thresholds, not statistical proof of equivalence.
Repeat any flagged comparison before deciding whether a regression is real.
Use `--strict` for a nonzero exit status on a flagged regression. Candidate-only
measurements are reported separately. The harness is not a substitute for real
terminal timing; live PTY and ConPTY tests remain necessary.

## Local dependency and documentation toolchain issues

On Ubuntu, a previously compiled stringi shared object may require an ICU
version no longer installed after an OS upgrade.
Reinstall stringi from source against the current system ICU (install
`libicu-dev`, `pkg-config`, and `build-essential` first), or use the package's
bundled ICU with `configure.args = "--disable-pkg-config"` to reduce dependence
on future system ICU upgrades. Test `library(stringi); stringi::stri_info()` in a
fresh R session before rerunning package checks. See the upstream
[installation instructions](https://github.com/cran/stringi/blob/master/INSTALL).

Missing `pdflatex`, MiKTeX Inconsolata fonts and HTML Tidy are separate
toolchain problems. On Ubuntu install `texlive-latex-base`,
`texlive-latex-extra`, `texlive-fonts-recommended`, `texlive-fonts-extra`,
`texinfo` and `tidy` as appropriate. On Windows update MiKTeX and ensure the
`inconsolata` package is installed, refreshing font maps if needed.

If the compiler-flag NOTE remains, run the existing read-only diagnostics:

```sh
Rscript --no-init-file --no-site-file tools/check-environment.R
Rscript --no-init-file --no-site-file tools/fix-check-flags.R --inspect
```

Do not change compiler flags or disable their checks to conceal a package
problem. The diagnostics distinguish R's inherited flags from package flags.

## Additional terminal and performance checks

The POSIX and Windows terminal probes cover numbered prompts, undo/redo,
large paste acceptance and rejection, first-command imports with the configured
prefix, clipboard timeouts, array navigation and recovery. Clipboard worker
tests verify private temporary-directory removal on success, failure, timeout
and launch failure. They deliberately exercise Windows Rscript's temporary
input files without needing the desktop clipboard.

`tools/benchmark-arrays.R` measures cached matrix/table redraws and uncached
array-page rendering. Use 0.7.0.9010 as the pre-array-viewer baseline, or
compare two newer versions under the same R build, hardware and settings.
The old flat-array view and the new table render different content, so their
uncached array timings are not directly equivalent.

### Hosted terminal and toolchain diagnostics

Windows terminal jobs run `tools/windows-conpty-transport.ps1` independently
of the R console and launcher probes. The transport test exercises startup
output, input, generated output and process exit over a real ConPTY. Use
`tools/windows-r-tools.ps1` to resolve the actual R bin directory via Rscript;
do not independently select R.exe and Rterm.exe from PATH. On macOS, the
shell probe checks the complete restored terminal state before permitting R to
exit and polls the child until it has been reaped. This avoids dependence on
the Python timed-wait backend.

The Windows test host uses an isolated PowerShell worker that attaches to the
child console, opens `CONIN$` and queues native `KEY_EVENT_RECORD` values with
`WriteConsoleInputW`. This bypasses ConPTY's VT input parser, which can strip
paste markers or interleave fragments of private input escape sequences with
text. The worker waits for the native input mode before injecting, detaches
after each request, and has bounded startup, response and cleanup waits. The
independent transport test checks raw cooked-console I/O and a separate native
record round trip without R; the R console probe then checks multiline Unicode
paste and distinct Ctrl+J/Enter events before exercising the editor. The raw
VT transport test remains independent. Ordinary Rterm startup and shell-pause
keys use a separate native-record operation that waits for Rterm to disable
processed input. The probe checks the actual cursor row in the screen buffer
before submitting a new expression, so old or fragmented VT output cannot
be mistaken for a ready editor. Before the final cursor-reset assertion it
drains the pseudoconsole output stream. The Windows launcher probe activates
Prism with `0` after normal startup and verifies that the one-shot callback
has been removed after returning to R. These input mechanisms are test-only;
the launcher activation and Windows screen-exit reset are production fixes. On failure,
CI preserves the console and launcher transcripts as artifacts. The probes wait
for child termination before deleting temporary DLLs; cleanup failures are
reported without hiding the original exception.

ARM64 macOS continues to prepare setup-r's Homebrew utilities in a bounded
step. Intel macOS uses the version resolver and official binary installers
for R and its matching Fortran compiler directly. setup-r then configures the
library and repositories without reinstalling R. The selected R version and
native architecture are checked explicitly. The workflows use `--no-manual`;
this package has neither PDF vignettes nor a shell configure script, so the
Intel job does not require installing qpdf, Ghostscript or checkbashisms for
these checks. Existing utilities remain available. No architecture, package
check or terminal probe is skipped.
