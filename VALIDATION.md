# Validation of prismrepl 0.7.0.9028

## Evidence from the uploaded run

[Run 49318242336](https://github.com/alekrutkowski/prismrepl/actions/runs/49318242336)
checked version 0.7.0.9027 on 14 December 2026. Its supplied log archive contains
three failed jobs. Each fails the same final assertion in
`tools/test-fix-check-flags.R`: `failed probes must remove their private staging directories`.

| Configuration                       | Failing step                                   |
| ----------------------------------- | ---------------------------------------------- |
| Windows 2022, x86_64, R 4.5.0        | Verify persistent compiler-flag repair offline |
| Windows 2022, x86_64, R devel        | Verify persistent compiler-flag repair offline |
| Windows 11 ARM64, R release         | Verify persistent compiler-flag repair offline |

All 11 available R CMD check logs report `Status: OK`. All four recorded Windows
console/TUI steps complete successfully. Windows x86_64 R release also passes
the entire persistent compiler-repair script. No macOS ARM64 job log is present
in this attachment, so its outcome is not inferred.

## Correction

The probe previously registered one `unlink()` call and ignored its result.
After a timed-out Windows launcher terminates, its descendant can still be
releasing file handles. The next immediate deletion can therefore leave the
private staging directory behind. The logs establish that removal failed;
the exact locked file and handle owner are not reported.

[Microsoft documents asynchronous process termination and pending I/O](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-terminateprocess).
This behavior, the existing process-tree cleanup and the intermittent Windows
results support the diagnosis. The previous private-file output capture remains
necessary to avoid the older pipe EOF hang documented below.

`tools/check-profile.R` now removes the exact owned path and verifies that it
has disappeared. It retries only an unsuccessful deletion, allowing up to five
additional seconds for cleanup with pauses of at most 50 milliseconds. A normal
successful removal adds no wait. Wildcard expansion is disabled.

The worker retains its original shared deadline. No compiler query or probe is
repeated. If cleanup still fails, the error lists remaining paths and preserves
the original probe diagnostic, including exit status and captured output. A
worker that otherwise succeeds also fails if its private directory cannot be
removed. Cleanup runs on normal return, errors and interrupts.

## Verification completed for this revision

The following checks passed using Linux R 4.5.0, processx 3.10.0, ps 1.9.3 and
R6 2.6.1:

| Verification                         | Result                                                              |
| ------------------------------------ | ------------------------------------------------------------------- |
| Persistent repair and probe failures  | Complete script passes, including all new cleanup fixtures           |
| Scoped check profiles                | Complete script passes                                              |
| Check-driver orchestration           | Complete offline script passes                                      |
| Clock verification                   | 109 offline assertions pass                                         |
| Documentation                        | All seven checks pass                                               |
| R CMD build                          | Creates the genuine 0.7.0.9028 source tarball                         |
| Exact source-archive validation       | All 160 source files and the generated installed guide pass          |
| Regression with old cleanup restored | Fails specifically on the injected transient file-lock integration   |
| Same regression with this correction | Passes                                                              |

New portable fixtures simulate transient file locks, a misleading successful
deletion status while a path still exists, permanent refusal, a zero cleanup
allowance and literal bracket characters in paths. Actual subprocess fixtures
cover the 0.1-second startup timeout, child exit 23 and successful metadata
production followed by cleanup failure. They verify that unrelated files are
preserved, original diagnostics survive and errors do not leak between calls.
The simulated refusal makes the Windows cleanup race testable on Linux too.

See `tools/validation/probe-cleanup-9028.log` for the recorded test output and
old-behavior regression result.

All 57 production files under `R/`, `src/` and `inst/launch/` match the uploaded
repository byte for byte. Both workflow files are also unchanged. This revision
changes developer cleanup and its regression tests, then updates the version,
examples, installed guide and validation record. All existing platform gates
and failure assertions remain enabled.

The next hosted Actions run must confirm the fix on native Windows. No green
GitHub run for 0.7.0.9028 or new native Windows execution is claimed here.

---

# Validation of prismrepl 0.7.0.9027

## Evidence from the new run

[Run 49303883161](https://github.com/alekrutkowski/prismrepl/actions/runs/49303883161)
checked version 0.7.0.9026 at commit
`7f167ecf61193122c6bc5783132398d1f06c637b` on 14 December 2026.
Its job metadata records eight successes and four failures. All four failed
jobs are Windows configurations. There are five failing steps: the new
compiler-probe failure fixture fails in all four, and the R-devel x64 console
smoke test also fails. This revision starts from that exact tested commit.

The new failure fixture was introduced in 0.7.0.9026. Its failure stops the
script before the existing persistent compiler-repair scenarios can run on
Windows. The earlier Linux validation did not establish Windows correctness.

| Check                          | Observed result | Scope                                      |
| ------------------------------ | --------------- | ------------------------------------------ |
| R CMD check                    | 12 / 12 pass    | Standard matrix and optional-reader jobs   |
| Exact checked source archives  | 12 / 12 pass    | All archives contain 160 source files      |
| POSIX terminal scripts         | 90 / 90 pass    | Six Linux/macOS jobs                       |
| Windows console smoke          | 3 / 4 pass      | R-devel x64 fails at the shell-return key  |
| Windows launcher scenarios     | 8 / 8 pass      | Both restore modes in four configurations |
| Compiler/profile repair script | 6 / 10 pass     | New failure fixture blocks all Windows jobs |

Both macOS jobs executed successfully. The explorer screen comparisons and
all Windows launcher completion checks pass. Windows ARM64 completes its
console smoke, including the completion test that previously failed.

## Compiler-probe timeout correction

The Windows failures occur approximately 63 to 71 seconds after the new tests
begin. The original assertion helper hides the actual caught condition, so
the failing fixture and missing diagnostic fragment cannot be read directly
from those logs. The 60-second startup sleeper is implicated by timing and
by the reproduced process-management defect below.

The [R Windows launcher source](https://svn.r-project.org/R/tags/R-4-5-0/src/gnuwin32/front-ends/rcmdfn.c)
starts Rterm through `system(cmd)`. In
[processx 3.10.0](https://github.com/r-lib/processx/blob/v3.10.0/R/run.R),
the timeout path kills the root process, drains remaining output pipes, and
only then reaches deferred process-tree cleanup. A descendant can keep those
pipes open after the launcher dies. The parent can therefore wait through
the descendant's startup sleep and observe a result written after the deadline.

An isolated Linux reproduction used a waiting launcher and a child in a
separate process group to reproduce that handle ownership. With a two-second
deadline and a five-second startup sleep, the original code returned after
5.65 seconds with `Timed out: TRUE`, `Result file: present` and all eight
compiler queries recorded. This used the same processx 3.10.0 as hosted CI.

The parent now captures stdout and stderr in private files. It reads them
after `processx::run()` returns through process-tree cleanup, avoiding the
pipe EOF wait. The selected R executable, shared deadline, failed-status
rejection and missing-result requirement remain intact. Query failures are
not retried. Captured partial UTF-8 bytes are made printable before formatting.

The corrected reproduction returned after 2.14 seconds, preserved the child's
startup diagnostic, reported the result as missing and confirmed the started
descendant was no longer running. No private probe staging directory remained.
The failure helper now identifies its fixture and prints both missing
expected fragments and the actual caught error. The startup-timeout test
retains its missing-result assertion and checks elapsed time and a late-write
canary; it is still run on every Windows configuration.

## Windows input-helper lifetime correction

The R-devel failure occurs at `windows-console-smoke.ps1:194`. The transcript
contains the expected shell arguments, shell exit status zero and the real
shell-return prompt. Before sending Enter, the dedicated input worker tries
to attach again and receives Win32 16389 (`0x4005`). The target process is
explicitly reported as still running. This identifies failure in the test
transport at that stage; it does not establish a Windows kernel root cause.

The worker now retains its target process handle from startup to shutdown,
attaches lazily on its first input/readiness request, and keeps that one
console association for subsequent requests. A shell transition no longer
causes another attach/detach cycle. Each operation still checks the retained
target, observes actual console mode, and writes each key record once.

The existing bounded retry of Win32 error 1 applies only during initial
attachment. Error 16389 remains a failure if initial attachment encounters it.
The helper calls
[SetConsoleCtrlHandler](https://learn.microsoft.com/en-us/windows/console/setconsolectrlhandler)
after attaching to ignore Ctrl+C in that helper process. Its input and output
control pipes were saved before attachment. The target's Ctrl+C handling is
unchanged. Microsoft's
[console lifetime documentation](https://learn.microsoft.com/en-us/windows/console/freeconsole)
requires care with remaining attached clients; the existing host already
stops and joins this helper before closing ConPTY and draining final output.
Shutdown detaches and releases the retained target exactly once.

## Local verification and remaining gate

- Both complete R scripts, `test-fix-check-flags.R` and
  `test-check-profile.R`, pass with R 4.5.0 and processx 3.10.0 on Linux.
  They include real child startup exit 23, a default-CPPFLAGS failure with
  exit status 19, missing/corrupt results, timeout enforcement, private-file
  cleanup, original-profile byte preservation and compiler provenance guards.
- The isolated descendant reproduction fails under 0.7.0.9026 and exhibits
  bounded cleanup under this revision, with the started child's liveness
  checked after return.
- All 20 actual C# attachment/session tests pass under PowerShell 7.6.6.
  They cover one attachment across repeated requests, a hypothetical second
  attachment error 16389, target death, unsuccessful initial acquisition,
  Ctrl+C setup failure, operation errors without replay and idempotent cleanup.
- All ten final-output completion cases and 13 Windows screen-state cases pass.
- All 31 terminal-harness safeguards pass, including the updated worker-lifetime
  assertions. The modified worker parses successfully in PowerShell.
- The full check-driver regression script passes with processx 3.10.0. The
  persistent-repair/failure script also passes with processx 3.8.6, covering
  the older supported dependency series.
- All seven documentation checks pass. R CMD build creates the genuine source
  tarball; the strict archive gate validates all 160 source files and the
  installed guide. That exact tarball compiles and installs successfully, and
  the installed package reports version 0.7.0.9027.

These portable C# tests exercise the actual session logic with controlled
native API results. They do not execute Win32 APIs. The live Windows console
and launcher probes must still pass in the next hosted run, along with all
four Windows compiler-repair gates. No green GitHub result for 0.7.0.9027 is
claimed here.

All 57 production files under `R/`, `src/` and `inst/launch/` are unchanged. This
revision changes test/developer infrastructure, version metadata and its
documentation. The workflow matrix and all live validation gates are retained.

---

# Validation of prismrepl 0.7.0.9026

## Evidence and limits

[Run 49265521726](https://github.com/alekrutkowski/prismrepl/actions/runs/49265521726)
checked version 0.7.0.9025 at commit
`3c15bc2a8b3a58dc895cd9cd75bceb9f4ed4d814` on 14 December 2026.
Its complete GitHub job metadata reports eight successful jobs, three failures
and one cancellation. The preceding run 49257001682 had eleven successful
jobs and one failure. The overall workflow result therefore deteriorated.

All eleven package checks that ran report `Status: OK`; their eleven exact
source archives validate. The five completed POSIX jobs pass 74 of 75 terminal
scripts. Three of four Windows console probes pass. Both independent Windows
transports pass in all four configurations, and all eight Windows launcher
scenarios pass. The previous final-output launcher failure did not recur.

| Job                         | Observed failure or cancellation                                      | Evidence status                                                   |
| --------------------------- | --------------------------------------------------------------------- | ----------------------------------------------------------------- |
| macOS Intel, R release      | Explorer screen differs after cancelling a value filter               | Premature baseline capture is reproducible with delayed frames     |
| Windows ARM64, R release    | `AttachConsole` returns Win32 error 1 before the completion Tab is sent | Transport failure observed; exact OS cause is not established       |
| Windows x64, R 4.5.0        | Compiler/profile subprocess fails without its captured error           | Original child error was discarded; three-second limit is a risk   |
| macOS ARM64, R release      | Job never acquires a hosted runner                                     | GitHub explicitly reports runner capacity constraints              |

The cancelled job has no steps or runner assigned. GitHub's annotations say
it was not acquired by a hosted runner after repeated attempts and mention
macOS ARM64 capacity constraints. This was not an executed package failure.

The exact tested GitHub commit was downloaded and all 320 files matched the
delivered 0.7.0.9025 repository ZIP byte for byte.

The failed explorer and compiler/profile implementations were byte-identical
in the delivered 0.7.0.9024 and 0.7.0.9025 ZIPs. The Windows input worker and
ConPTY host were also unchanged. The new final-output helper is called after
`:quit`; the ARM64 failure occurs earlier, while entering a completion example.
The source comparison identifies failures in existing test/probe paths.
The earlier individual fixes had not stabilized all CI checks.

## Corrections in this revision

### Explorer synchronization

The navigation fixture sends two PageDown events and four Up events. Its old
predicate accepted any row from 240 through 249, so it could save the screen
at an intermediate row such as 248 instead of the final row 244. The later
filter cancellation correctly restored row 244 and then failed the premature
comparison. The probe now waits for row 244 and complete synchronized frames.
Resizing similarly waits for a complete redraw at the new dimensions before
saving the second cancellation baseline. Both exact screen-equality checks
remain in place.

Two deterministic regressions replay delayed intermediate selections and a
fragmented resized frame. Both reject the original behavior from 0.7.0.9025
and pass with the correction. The actual explorer integration probe also passes
under the local R 4.5.0 Linux runtime, including filtering, resizing, arrays,
unchanged data and terminal restoration.

### Windows attachment and evidence

The supplied ARM64 artifact ends at prompt 29 while the first character of
the completion example is being rendered. The workflow records a failure to
attach the isolated input worker before writing the Tab record. Neither the
old exception nor that capture records the child's final process state.

A [merged DisplayCAL workaround](https://github.com/eoyilmaz/displaycal-py3/pull/994)
documents the same intermittent `AttachConsole` error with a still-running
child and successful short retries. It does not identify the Windows kernel
root cause. This revision applies a narrow bounded attachment policy for
error 1, before any input is written, while retaining target-process liveness
checks. Other errors, target exit and an exhausted retry window still fail.
The input operation itself is not retried. The Windows workflows run portable
regressions for this policy before the existing live transport and R probes.

The host now includes the target PID, running/exited state, exit code when
available, and a bounded plain-text transcript tail in input failures. When
the child has exited, the host attempts the existing final output drain first.
Diagnostic failures are appended without replacing the original input error.
This preserves useful evidence directly in the workflow log as well as in
the uploaded raw transcript.

### Compiler/profile subprocesses

Each parent probe already had a 30-second total deadline. It additionally gave
each of eight `R CMD config` queries only three seconds. The artificial inner
limit is removed; startup and all queries share the same bounded parent budget,
with process-tree cleanup retained. There are no compiler-probe retries.

A failed query identifies its active/default mode, variable, exit status and
captured output. The parent includes its child exit status, timeout flag,
result-file state and bounded stdout/stderr. Query-start markers identify the
last operation even if the outer deadline expires. Unreadable, missing or
incorrectly typed result files still fail.

The original Windows child error cannot be recovered from the supplied log:
the old assertion discarded both captured streams and removed its staging
directory. The three-second deadline is therefore a plausible contributor,
not a proven explanation. This revision fixes that deadline design and the
loss of evidence without claiming an established Windows root cause.

## Local verification

- The package compiled and installed successfully with R 4.5.0 on Linux.
- The complete live explorer probe passed with its corrected synchronization.
- Both full offline R scripts, `test-check-profile.R` and
  `test-fix-check-flags.R`, passed. Their cases include real child startup exit
  23, a serialized default-CPPFLAGS failure with exit status 19, missing and
  corrupt results, diagnostic bounds, no query retries and private cleanup.
- A separate real query-timeout fixture confirmed that a started compiler
  descendant was terminated by the five-second outer deadline, its current
  active-CC query was retained in the error, and its staging directory was
  removed. The short startup-watchdog test is a separate, narrower check.
- All 31 terminal-harness safeguards and all seven documentation checks passed.
- All 12 Windows attachment-policy cases and the existing ten final-output
  completion cases passed in PowerShell 7.6.6. The attachment tests call the
  actual C# retry loop and cover recovery, failure, exit and non-repetition of
  input. Successful attachment is accepted even after a scheduling delay;
  the one-second window bounds retries, not already successful calls.
- The updated ConPTY host compiled with PowerShell 7.6.6. A separate managed
  diagnostic-path check retained the original exception, stripped terminal
  controls, set the failure flag and preserved the original cause when
  transcript capture itself failed.
- `R CMD build` produced the source tarball with genuine `Packaged` metadata;
  the strict archive gate accepted its 160 source files and exact installed
  guide. This replaces the earlier manually assembled convenience format.

The Windows retry policy uses controlled API results in its portable tests;
those tests do not execute Win32 APIs. The new hosted Windows and macOS matrix
has not run yet. The cancelled ARM64 macOS job also needs runner availability.
A green GitHub result for 0.7.0.9026 is not claimed.

All 57 pre-existing files under `R/`, `src/` and `inst/launch/` remain byte-for-byte
identical to 0.7.0.9025. This revision changes test/developer infrastructure,
version metadata and documentation. No platform, package test or live terminal
validation requirement was removed.

---

# Validation of prismrepl 0.7.0.9025

## Evidence from the failing run

[GitHub Actions run 49257001682](https://github.com/alekrutkowski/prismrepl/actions/runs/49257001682)
(attempt 1, commit `ab604efb6d0255ef98797b23e593fc999b18d630`,
version 0.7.0.9024, 14 December 2026) has one failed Windows launcher scenario:
x64 R release with workspace restoration disabled.

All 12 package checks report `Status: OK`, and all 12 exact checked source
archives validate. All 90 POSIX terminal scripts pass. All four Windows console
smoke probes now pass, including the shell-return, cursor-reset and primary-screen
restoration fixes from 0.7.0.9024. Both transport checks pass on all four Windows
configurations. Seven of the eight launcher scenarios report success.

The remaining launcher error says `Missing 'BASE_RETURN_21'` and reports
`Rterm exited with code 0`. Its own diagnostic transcript contains the intact
generated `BASE_RETURN_21` line. The final ordinary R expression therefore ran
successfully. `Wait-Text` took a snapshot before the marker arrived, then broke
immediately on process exit; a later snapshot used in its error message already
contained the missing result. The existing output drain ran only after that
premature assertion.

## Targeted correction

- Add shared `Assert-PrismSessionExit` in
  `tools/windows-session-completion.ps1`. It waits for the child to exit,
  invokes the existing `FinishOutput()` drain, takes the final snapshot, then
  requires both exit status zero and the generated marker. Exit timeouts,
  drain failures, nonzero exits and genuinely missing output still fail.
- Use that helper for the launcher, console and both independent transport
  completion paths. The final launcher expression still checks removal of
  the startup callback, generates its marker from the profile value, and
  executes `q("no")`. Offset-aware matching rejects earlier output.
- Add 10 deterministic PowerShell regression cases with a fake session that
  withholds final output until `FinishOutput()`. Both Windows workflows run
  them before the live probes. Failures are thrown so their aggregate probe
  runners record them and fail the job.
- Preserve package behavior: all 57 files under `R/`, `src/` and `inst/launch/`
  are byte-for-byte identical to 0.7.0.9024. Version metadata, documentation,
  test infrastructure and workflow commands are updated. The platform matrix
  and existing validation requirements remain enabled.

Microsoft's [pseudoconsole lifecycle documentation](https://learn.microsoft.com/en-us/windows/console/creating-a-pseudoconsole-session)
explains that closing the pseudoconsole can emit a final frame that must be
drained. A signaled child process alone is not proof of output completion.

## Local verification of 0.7.0.9025

- 10/10 completion regression cases executed successfully in PowerShell 7.6.6:
  late final output; empty or missing output; nonzero exit; exit timeout;
  drain exception; matching before and after the requested offset; terminal
  control normalization; and rejection of an echoed source expression.
- A deliberately mutated helper that reads the snapshot before draining fails
  the regression. Its failure also propagates through the same invocation
  pattern used by the aggregate CI runner.
- 29/29 terminal-harness safeguards, 13/13 Windows screen-replay fixtures,
  7/7 documentation checks and 12/12 source-archive guard tests pass.
- All 10 PowerShell scripts parse successfully with the PowerShell parser;
  both workflow YAML files parse.
- The full repository archive and all 160 source-package files are checked
  against the working files before delivery. The guide and version agree.

These local checks exercise the actual shared PowerShell completion helper,
but the fake session does not call Windows APIs. A fresh hosted Windows run
for 0.7.0.9025 remains pending. The 0.7.0.9024 results above are evidence for
the unchanged package implementation, not a claimed hosted result for this
new revision.

The full repository archive contains the workflow and harness correction.
The convenience source-format archive omits repository-only files and has
no fabricated `Packaged` metadata. Build with R CMD build before strict source
validation or a CRAN check.

---

# Validation of prismrepl 0.7.0.9024

## Evidence from the failing run

[GitHub Actions run 49248591433](https://github.com/alekrutkowski/prismrepl/actions/runs/49248591433)
(attempt 1, commit `a9784f7c9863776a2472e5b14b2ea568335d350c`,
version 0.7.0.9023, 14 December 2026) has four failing Windows console
integration steps. All 12 R package checks report `Status: OK`; all 12 exact
checked source archives validate. All 60 Ubuntu and 30 macOS terminal scripts
pass. The four raw ConPTY transports, four independent native input round
trips, four R paste/Unicode input probes and eight Windows launcher scenarios
also pass. These are results for 0.7.0.9023, not the new revision.

The remaining failures are:

| Configuration               | Failure                                                   |
| --------------------------- | --------------------------------------------------------- |
| Windows x64, R release      | Exact alternate-screen entry escape absent from capture   |
| Windows x64, R devel        | Exact alternate-screen entry escape absent from capture   |
| Windows x64, R 4.5.0        | Ctrl+C leaves the ordinary shell-return line reader waiting |
| Windows ARM64, R release    | Final cursor reset missing from ConPTY output              |

## Targeted changes

- Fix the Windows shell-return pause in `R/shell.R`. R 4.5.0's line editor
  handles Ctrl+C by clearing and redrawing the current input instead of
  returning to `readline()`'s caller. The pause now uses Prism's existing
  native reader for explicit Enter, Ctrl+C and EOF, without re-entering the
  fullscreen display. `on.exit()` restores its input handle on success,
  error or interrupt. The POSIX path and unsupported-native fallback retain
  `readline()`. The Windows integration test waits for the actual pause row
  and native input mode before sending either continuation key.
- Fix both production cursor-reset writers in `src/terminal.c`. Windows now
  emits `ESC ] 112 ; BEL`, including the empty-payload separator. Older
  Windows console parsers discard the delimiter-free command while still
  in the numeric-parameter state. POSIX keeps its existing sequence. Both
  buffered screen exit and cleanup use one shared constant. The live test
  still requires the final cursor operation to be a reset, and accepts its
  equivalent spellings with or without the separator.
- Replace exact alternate-screen escape detection with a visible-screen
  preservation test. A native-input handshake lets the host observe a seeded
  primary-screen marker before entering Prism. The marker must disappear
  from the actual fullscreen view and return after `:quit`. This detects
  painting over the primary screen and missing restoration while supporting
  ConPTY's differential redraws. Existing input, mode, color, resize and
  process-exit assertions remain enabled.
- Add screen-replay fixtures for both kinds of buffer transition, missing
  restoration, and cursor-reset spellings. Add a C-backed offline regression
  that compiles the actual production reset/write functions with small API
  stubs and exercises the legacy OSC parser rule. Both check and release
  workflows run it with their POSIX terminal safeguards. Add R shell-pause
  tests for continuation keys, ignored input, errors, interrupts and cleanup.
  No platform, package dependency or existing validation gate was removed.

## Local verification of 0.7.0.9024

The following checks passed:

- 28 terminal-harness/readiness tests, including the full subprocess tests.
- 13 Windows screen-replay fixtures.
- 3 compiled cursor-reset regressions covering Windows and POSIX branches,
  short writes, ordering, and untouched/inactive/already-reset cursors.
- 7 documentation checks, 12 source-archive guard tests and 11 release-manifest
  tests. Both workflow YAML files parse.
- Native parser checks for every Unicode scalar value and 100,000 malformed
  input cases under AddressSanitizer and UndefinedBehaviorSanitizer.
  LeakSanitizer cannot run under this execution environment's ptrace tracing;
  the successful local sanitizer run disabled leak detection only. The CI
  sanitizer configuration is unchanged.

The new R shell-pause regression cases are included but have not yet been run
on this revision. Live Windows ConPTY execution and the updated hosted matrix
remain pending. The C-backed cursor tests use API stubs and do not replace
that end-to-end gate. No successful hosted result for 0.7.0.9024 is claimed.

The full repository archive includes the workflow and terminal-harness fixes.
The convenience source-format archive contains the package's 160 source files
and excludes repository-only infrastructure. It is not an R CMD build output
and does not invent a `Packaged` field. Build it with R before a strict source
validation or CRAN check. The checked-source archive gate remains strict.

## Primary implementation references

- [R 4.5.0 Windows line editor](https://svn.r-project.org/R/tags/R-4-5-0/src/gnuwin32/getline/getline.c):
  `gl_char_init()` and the Ctrl+C case in `gl_getline()`.
- [R 4.5.0 console reader](https://svn.r-project.org/R/tags/R-4-5-0/src/gnuwin32/system.c):
  `ThreadedReadConsole()` and its signal handling.
- [Microsoft console parser, release 1.18](https://github.com/microsoft/terminal/blob/release-1.18/src/terminal/parser/stateMachine.cpp):
  `_EventOscParam()` and `_EventOscString()`.
- [Microsoft OSC dispatch, release 1.10](https://github.com/microsoft/terminal/blob/release-1.10/src/terminal/parser/OutputStateMachineEngine.cpp):
  `ResetCursorColor` dispatches `SetCursorColor(INVALID_COLOR)`.
- [Microsoft console dispatch, release 1.18](https://github.com/microsoft/terminal/blob/release-1.18/src/terminal/adapter/adaptDispatch.cpp):
  `SetCursorColor()` and `SetColorTableEntry()` forward the operation in ConPTY.

---

# Validation of prismrepl 0.7.0.9023

GitHub Actions run 48831570263 (attempt 1, 0.7.0.9022, 11 December 2026):
all 12 package checks report `Status: OK`. All 60 Ubuntu and all 30 macOS
terminal probes pass. The four raw ConPTY transports and the four R native
paste/Unicode/keyboard-record round trips pass. The independent native
transport and console probes fail when the newly added `GetConsoleCursorInfo`
call is made from the separate input worker. The ARM64 launcher passes both
workspace restoration scenarios. The release and devel x86-64 launchers show
ordinary R after `:quit` but do not expose the exact expected alternate-screen
exit sequence. The R 4.5.0 launcher is blocked by an incorrect ordinary-input
mode assumption (`mode=1`).

Targeted changes:

- Remove screen-buffer readback from the isolated Windows native input
  worker. Keep the successful direct keyboard-record input path. Query only
  the actual input mode, and replay the captured VT output on the host using
  the existing pure POSIX screen model plus differential-update operations.
  Preserve raw UTF-8 bytes and verify the current cursor row, complete frame
  and visible cursor together with native input readiness before typing.
- Recognize ordinary input modes by the absence of Prism's native-mode
  signature, including the observed mode 1. The launcher uses the proven raw
  ConPTY transport for ordinary R commands. Its return-to-R test waits for an
  actual ordinary prompt and non-native input mode instead of a specific
  forwarded DEC private-mode sequence. It still checks successful ordinary
  R evaluation, removal of the startup callback and clean process exit.
- Add nine offline screen-replay fixtures and run them in both Windows CI
  workflows before the live probes. These cover differential edits, erase and
  cursor operations, partial UTF-8 and VT controls, hidden cursors, resize,
  primary-screen redraws and the standalone native prompt. Keep strict
  terminal restoration and cursor-color reset assertions in the live test.
- No production R, C or launcher code, package dependencies, platform matrix,
  or existing validation gate has been changed. Python is used by the test
  harness only. The Windows startup behavior introduced in 0.7.0.9022 remains.

Local validation: 9 new screen-replay tests, 5 targeted Windows harness tests,
7 documentation tests, 12 source archive tests, 11 release manifest tests,
and the native key/mouse parser pass. Both workflow YAML files parse. The
full existing terminal-harness Python suite exceeded the local execution
limit during its subprocess exit/timeout test; no full-suite pass is claimed.
The changed C# and PowerShell harness needs execution on Windows, and the
new screen model still needs verification against live ConPTY output. The
previous revision's package-check and POSIX results are not results for this
revision. Build the convenience source archive with R CMD build before
checking it.

---

# Validation of prismrepl 0.7.0.9022

GitHub Actions run 48822274447 (attempt 1, 0.7.0.9021, 11 December 2026):
all 12 package checks report `Status: OK`. All 60 Ubuntu and all 30 macOS
terminal probes pass. The four raw ConPTY transport and four independent
native-record transport probes pass. The four Windows console probes fail
at different later stages: the R 4.5.0 x86-64 shell Ctrl+C return, the release
and devel x86-64 editor cancellation/recovery, and the ARM64 final cursor
reset. All four Windows launcher probes fail, with parts of commands
appearing in Rterm's own editor while Prism is active.

Targeted changes:

- Correct the Windows launcher itself. Rterm uses a separate reader thread
  while processing top-level idle events, so the former later callback can
  compete with that reader. The Windows startup wrapper now registers a
  one-shot top-level task callback: enter literal `0` (or `0L`) at the
  ordinary prompt after startup. Other first successful expressions keep R
  in control. No internal R startup functions or user profiles are changed.
  The probe checks default packages, restored workspace and .First, the
  ordinary prompt before activation, and callback removal after :quit.
  POSIX automatic startup is unchanged. Existing Windows users must copy
  the replacement installed startup script to their user-owned location.
- Keep raw VT transport and direct native-record transport independently
  tested. Add an independent active-screen-row query before the R probes.
  Verify the native editing mode, cursor visibility and actual input row
  before typing a new draft, including after cancellation and shell return.
  Send Enter and Ctrl+C to Rterm's ordinary reader as actual native key
  records once processed input is disabled; do not use raw ETX for that
  transition. Retain the shell status and editor recovery assertions.
- On Windows, reset a tinted cursor through the buffered Unicode frame
  before exiting the alternate screen. POSIX screen-exit behavior is
  unchanged. Drain the test host's output reader after child exit before
  checking the final OSC reset; retain the strict reset assertion and report
  observed cursor-control sequences if it fails. Add an R regression test
  for the screen-exit calls and screen ownership.
- No workflow matrix, dependency or validation gate has been removed. The
  only production R change is at screen exit, not the editing hot path;
  all compiled package C files are unchanged.

Local validation: 7 documentation, 12 source archive, 11 release manifest
and native parser tests pass. The full terminal-harness Python run passed
26 of 27 tests; the existing subprocess exit poll test exceeded its
three-second timeout on that run but passed on isolated rerun. Five targeted
Windows harness checks passed after the final changes. R regression tests,
C# compilation, the new native screen query and live Windows CI still need
execution on their respective platforms. The previous run's package checks
and POSIX results are not validation of this revision. Build the convenience
source archive with R CMD build before checking it.

---

# Validation of prismrepl 0.7.0.9021

GitHub Actions run 48811402271 (attempt 1, 0.7.0.9020, 11 December 2026):
all 12 package checks report `Status: OK`. All 60 Ubuntu and all 30 macOS
terminal probes pass, including the Intel macOS configuration. All four raw
Windows ConPTY transport checks pass. The three x86-64 console probes fail
at the new native paste round trip; the ARM64 probe reaches error recovery
but receives an incomplete expression. All four launcher probes fail. The
logs show literal fragments of the private Win32 input escape sequences in
R input, so the prior test transport is not reliable.

Targeted changes:

- Replace the private escape encoding with an isolated PowerShell worker
  that attaches to the target console, opens `CONIN$` and sends actual
  `KEY_EVENT_RECORD` structures using `WriteConsoleInputW`. Control messages
  use separate redirected pipes; the worker does not change the CI host's
  console mode or consume the target's input. It waits for native input mode
  and detaches after each request. Request, response and cleanup waits are
  bounded. Cooked-console raw VT transport is still independently exercised.
- Add a separate live native-record round trip, independent of R, using
  `ReadConsoleInputW` and strict checks of all character, key and modifier
  fields, including multiline paste markers and UTF-16 surrogate pairs.
  Retain the R paste, evaluation, modifier, launcher and restoration checks.
  Include the actual unexpected native paste event in error diagnostics.
- Keep the now-passing Linux and macOS workflows unchanged. No platform or
  validation gate is removed. All production R and C sources are unchanged.

Local validation: 7 documentation, 12 archive, 11 release-manifest and 4
Windows harness Python tests passed, as did the native key/mouse parser
suite. The full terminal-harness Python suite did not complete within the
local execution limits; no full-suite pass is claimed. The Windows worker,
its C# P/Invoke code and the live round trips need hosted Windows execution.
The preceding run's POSIX and package-check results are not results for this
revision. Build the convenience source archive with R CMD build before
checking it.

---

# Validation of prismrepl 0.7.0.9020

GitHub Actions run 48796741169 (attempt 1, 0.7.0.9019, 11 December 2026):
11/12 package checks report `Status: OK`. Both optional-reader checks and
all 75 POSIX terminal probes on four Ubuntu configurations and macOS ARM64
pass. The standalone cmd.exe ConPTY transport probe passes on all four
Windows runners. The subsequent Windows console and launcher probes fail:
the console captures a concatenated file-path paste without its newline or
bracketed-paste delimiters, and two jobs report a secondary DLL deletion
failure. The launcher begins sending input at the unnumbered startup prompt,
before the native editor is ready. Intel macOS fails before R installation:
Homebrew attempts a lengthy source build of CMake during the utilities
preflight and exhausts the step timeout.

Targeted changes:

- Use the Win32 input-record protocol for Windows native editor input, keeping
  raw VT transport for the cooked console. The encoder preserves UTF-16 code
  units, repeat counts, newlines and key modifiers. A live native-input
  assertion checks a multiline Unicode paste and Ctrl+J versus Enter before
  the REPL probe. The launcher waits for a numbered prompt. This is a
  test-host correction, not a change to the user's Windows paste behavior;
  Alt+V and `:im c` remain the reliable explicit clipboard alternatives.
- Wait for a terminated Windows child before deleting its private DLL and
  temporary directory, retry removal within a fixed bound, preserve the
  primary exception, and upload raw console and launcher transcripts from
  failed jobs. Checkpoint messages improve diagnosis.
- Intel macOS resolves the requested R version with the same R-hub service
  used by setup-r, installs the official R and matching Fortran binary
  installers, and verifies the exact version and native architecture.
  setup-r continues to configure the library and repositories. Avoid the
  unrelated Homebrew source builds on Intel; no PDF vignettes or shell
  configure scripts require those extra utilities, and both workflows
  already use --no-manual. ARM64 setup remains unchanged. All twelve check
  configurations and six native release targets remain enabled.

Local validation: 52 Python tests pass (7 documentation, 12 archive,
11 manifest and 22 terminal harness tests). Native key/mouse parser tests
and real Linux PTY restoration pass. Both workflow YAML files parse and
shell helper syntax passes. Production R and C sources are unchanged.
The new live Windows input-record probe and Intel macOS binary-install
workflow require hosted verification. No hosted success is claimed for
this revision. Convenience source archives must be built with R CMD build
before CRAN checking.

---

# Validation of prismrepl 0.7.0.9019

GitHub Actions run 48765866853 (attempt 1, 0.7.0.9018, 11 December 2026):
11/12 package checks reported `Status: OK`. All four Ubuntu configurations
passed 15/15 terminal probes, and both optional-reader checks passed. The
macOS ARM64 configuration passed 14/15 terminal probes. The Intel macOS
runner failed in setup-r before package installation, in its silent Homebrew
installation of qpdf, pkgconfig, checkbashisms and ghostscript. All four Windows
configurations passed package checks but both native terminal probes stopped
at the initial R prompt: the ordinary `>` was printed to the workflow log
and not captured in the ConPTY snapshot. The R 4.5.0 Windows probe compiled
its DLL against R 4.6.2 headers, confirming mixed R installations.

Targeted changes:

- The test-only ConPTY host explicitly requests fresh standard console handles
  with STARTF_USESTDHANDLES and zero handles, following Microsoft Windows
  Terminal's ConptyConnection::_LaunchAttachedClient implementation. A new
  independent cmd.exe round-trip transport probe checks the actual pipes
  before attempting R. The Windows-only Rterm invocation no longer passes
  the unsupported POSIX `--interactive` option. Failure diagnostics include
  process state and captured output length. Prompt tests allow ConPTY to
  omit the trailing blank after the prompt marker.
- Both workflows and Windows R probes resolve executables from the selected
  Rscript's R.home("bin") (with installation-local fallbacks), rather than
  independently resolving R.exe and Rterm.exe on PATH. The console-probe DLL
  is compiled with that installation's R.exe. All three Windows probes run
  independently; any failure fails the job.
- The macOS shell probe had already emitted SHELL_PTY_DONE and passed exact
  terminal restoration. Python 3.15's timed Popen.wait kqueue path timed out;
  subsequent killpg raised EPERM. The probe now polls the child and drains
  output until exit, checks exit status, and reaps before attempting signals.
  A disappearing process group is accepted only if the child has exited.
  No terminal-state or exit-status assertion is removed.
- Both workflows explicitly prepare setup-r's macOS utilities with visible
  Homebrew output, up to three attempts, and a 20-minute step timeout. Homebrew
  auto-update and installation cleanup are disabled during setup to avoid
  unnecessary runner-wide work. This mitigates the external setup failure;
  the logs do not identify which formula or operation failed, and successful
  installation still must be verified on Intel macOS. No platform is dropped.

Local validation: 48 Python tests passed (7 documentation, 12 source archive,
11 release manifest and 18 terminal harness tests). The terminal harness tests
include actual child exits, nonzero exit status, timeout and process-group
cleanup, plus static checks of Windows startup and workflow wiring. The native
key/mouse parser, real Linux PTY restoration, Python syntax, shell syntax and
workflow YAML parsing passed. All 56 production R and C source files match
0.7.0.9018 byte for byte. Runtime performance and dependencies are unchanged.
Hosted Windows ConPTY, PowerShell and macOS results remain
unverified for this revision. The source archive is a convenience archive;
run genuine R CMD build before using it for a CRAN check.

---

# Validation of prismrepl 0.7.0.9018

GitHub Actions run 48758622638 (attempt 1, 0.7.0.9017, 11 December 2026)
reported `Status: OK` in all twelve package checks. All four Ubuntu
configurations passed all fifteen live terminal probes. The four Windows jobs
failed before installation because `Get-Command R.exe -CommandType Application`
returned two executable paths, passed together as one command name. The macOS
ARM64 job passed 12/15 probes; Intel passed 11/15. Remaining failures:

- Both macOS shell probes attempted a terminal ioctl after their controlling
  session leader had exited (`ENOTTY`). The test now compares every restored
  termios field after `repl()` returns and before allowing R to exit. No flag
  masking, exception suppression or input flushing has been introduced.
- Both documentation probes expected midnight RGB values while the automatic
  theme was paper. The probe selects midnight explicitly and tests real mouse
  copy/paste through a private clipboard helper, without touching the desktop.
- The ARM64 fullscreen probe interpreted a queued 32-row frame against a
  24-row viewport. The Intel options probe inspected an incomplete resized
  frame. Synchronized updates and a complete new-height repaint handshake
  preserve geometry validation for old and new frames.
- The Intel files probe showed a continuation row instead of an executed
  `:files` command, consistent with submitting CR while the native reader
  was being reopened. Check the actual tty flags, bracketed-paste lifetime,
  active draft and completed paste before submitting. Use the same readiness
  guard in the affected documentation and fullscreen probes.

Both workflows and the Windows probe scripts now limit executable lookup to
one application. Both independent Windows terminal probes run before the
workflow reports aggregate failure. Package checks, archive gates, all
platform targets and live terminal probes are retained. The optional
synchronized-output setting is enabled in four probes; the remaining probes
continue exercising ordinary non-synchronized output. No production R or C
source code is changed.

Local validation: 43 Python tests (7 documentation, 12 archive, 11 release
manifest and 13 terminal-readiness fixtures); real Linux PTY restoration and
queued-input test; native key/mouse parser; Python syntax and workflow YAML;
56 unchanged runtime files. Offline fixtures verify partial synchronized
frames, delayed old-size frames, real invalid cursor coordinates, actual
native-mode readiness and clipboard helper byte round trips. Live R, Windows
PowerShell/ConPTY and macOS execution have not been repeated here. Windows
probe failures beyond the executable lookup were not reached in the supplied
logs. The convenience source archive still needs genuine R CMD build before
CRAN check; no build timestamp is fabricated.

---

# Validation of prismrepl 0.7.0.9017

The supplied GitHub Actions run 48331320112 (attempt 1, 0.7.0.9016)
contains twelve successful package checks and twelve successful exact-source
archive validations. The four Windows standard jobs stop at `R CMD INSTALL .`
in PowerShell, where `R` resolves to the `Invoke-History` alias. All four Ubuntu
standard jobs stop at `pty-shell.py` waiting for an unnumbered `r>` prompt.
Both macOS jobs stop at `pty-command-prefix.py`: the welcome hint has scrolled
out of view after the first-command import, but the live status row already
shows the correct prefix. The later context-help probe has the same outdated
prompt equality check as the shell probe. These are previous hosted results.

Corrections:

- Both workflows resolve `R.exe` explicitly in PowerShell, retaining the
  installation exit-code check. POSIX installation is unchanged.
- The shell and context-help probes use the existing numbered-prompt matcher.
  Native terminal-mode checks, fresh input checks, and evaluation assertions
  are retained. The prefix probe checks the welcome message on startup,
  still runs `/im` as the first command, and then checks the persistent status
  hint in both directions. The original transcript hint is not required to
  remain visible after imports.
- Both workflows run all independent POSIX terminal probes and report their
  individual exit codes even if an earlier probe fails. Any failed probe
  still fails the job. Windows probes and all package and archive gates remain
  enabled. The original platform matrices are unchanged.
- Four additional offline fixtures exercise the actual numbered prompt
  predicates, prefix status frames, aggregate probe failures and explicit
  PowerShell executable lookup. No production R or C code was changed.

Locally completed: 39 Python tests (7 documentation, 12 archive, 11 release
manifest and 9 terminal-readiness fixtures), native parser checks, workflow
YAML validation and archive integrity. Hosted terminal runs have not been
executed for this revision. Later Windows/Ubuntu/macOS integration assertions
were not reached in the supplied logs and may reveal additional issues.
The convenience source archive still needs a genuine R CMD build before a
CRAN check; no build metadata is fabricated.

---

# Validation of prismrepl 0.7.0.9016

The supplied GitHub Actions run 48324088196 (attempt 1, 0.7.0.9015)
shows that all ten standard R checks and both optional-reader checks finished
with `Status: OK` and zero failed assertions or test warnings. Between 7747
and 7768 assertions passed per job. All ten clock, scoped profile, check driver
and persistent compiler-flag repair tests passed. The ten standard jobs then
failed at the exact-source archive gate with the same missing member:
`inst/doc/guide.md`. The live terminal checks and later standard job steps were
not reached. These are results for 0.7.0.9015, not a hosted run of this revision.

The check action calls rcmdcheck with `build_args = "--no-manual"`. pkgbuild's
noninteractive source build removes `inst/doc` when cleaning generated vignette
outputs. See https://pkgbuild.r-lib.org/reference/build.html (the `clean_doc`
argument). The guide is a manually supplied Markdown asset, not a vignette.

- Move the guide to `inst/prismrepl-guide/guide.md` and update its generator,
  documentation checker, README retrieval example and source-archive guard.
  Exclude the obsolete guide path with `.Rbuildignore` so overlay updates of
  older checkouts cannot accidentally ship two guides. Vignette cleanup is
  unchanged. All guide chapters and dependency credits remain present.
- The archive guard still requires genuine R build metadata, safe archive
  members and the complete source layout. It now also checks the actual guide
  contents against the source checkout, allowing LF/CRLF differences. Tests
  reject missing, obsolete, empty, modified and stale guide files.
- An installed-package R test reads the guide using `system.file`, verifies
  its version, heading and acknowledgments, and fails if it was lost in
  packaging. The reader jobs also validate their exact checked archives;
  standard and native release jobs retain the existing gate.

Completed here: seven documentation checks, twelve source archive fixture
checks, eleven release manifest checks, five PTY readiness fixture checks
(35 Python tests), native key and mouse parser tests, guide synchronization,
workflow YAML parsing and source identity verification. All 56 production
R/C source files match 0.7.0.9015. No dependencies or runtime code changed.
Actual R builds, the new installed-guide R test, hosted CI and live terminal
probes remain unverified for this revision. The source-format convenience
archive has no fabricated build stamp; rebuild it with R before a CRAN check.

---

# Validation of prismrepl 0.7.0.9015

Based on the supplied R package checks run 48275887672, attempt 1, for
0.7.0.9014. All ten standard matrix jobs reached the offline clock test and
stopped at its combined options/environment/locale/timezone assertion; none
reached the package check. Both full-library optional-reader jobs reached
`Status: OK`: Windows 7754 passes, 0 failures, 2 warnings, 4 skips; Linux
7765 passes, 0 failures, 2 warnings, 2 skips. Both warnings are the Arrow
26.0 Feather read/write deprecations. These are previous-run results, not
results for the current candidate.

- Clock tests separate mocked verification from dependency initialization and
  real subprocess integration. The bounded direct-argument runner restores
  changed option/environment entries and the previous RNG state on success,
  timeout or error. Assertions remain strict and identify changed setting
  names without printing values. New injected-runner cases exercise the
  cleanup paths. TLS, freshness, source quorum, timeout and clock-skew
  requirements remain unchanged. The supplied log does not identify which
  individual setting changed; first-use dependency initialization and
  subprocess side effects are addressed separately.
- Feather imports use `arrow::read_ipc_file()`. The real fixture uses
  `arrow::write_ipc_file()` and explicitly requires warning-free writes and
  reads. Both APIs also existed before Arrow 26; in older versions they were
  aliases for the Feather functions. The current reader also supports legacy
  Feather V1 while upstream retains support. No warning suppression is used.
- The standard check workflow runs package validation before the four offline
  developer-tool checks. The latter run independently when architecture and
  dependency setup succeeded, even if a different check fails. No check is
  marked continue-on-error, and the original warning/error gates, platform
  matrices, source-archive gate and release workflow are retained.

Completed here: 6 documentation tests, 10 source archive tests, 11 release
manifest tests, 5 PTY readiness tests (32 Python tests total), native key and
mouse parser tests, YAML parsing and workflow matrix/condition inspection.
Only the Feather registry entry changes in production R; native code and
mandatory dependencies are unchanged. The new R tests and subsequent hosted
workflow stages have not been executed for 0.7.0.9015. The supplied run did not
reach live terminal probes or the standard source-archive checks, so their
status cannot be inferred. No measured performance equivalence is claimed.
The convenience source-format tarball must still be rebuilt with `R CMD build`
before checking. No fabricated build metadata is inserted.

---

# Validation of prismrepl 0.7.0.9014

Targeted corrections to the supplied GitHub Actions logs, especially check run
48104306416 (0.7.0.9013) and native release run 48100061565 (0.7.0.9012).
The earlier logs establish that the check-clock and persistent-profile failures
predate the 0.7 enhancement series. Changes:

- The two optional-reader jobs use ordinary `R CMD check --no-manual` with the
 complete installed library and preflight all import reader namespaces.
 `--as-cran` forces Suggests-only isolation and excludes Enhances, even when
 dependency installation succeeded. The ten standard checks and six release
 builds keep their original `--as-cran` arguments and warning/error gates.
- The XPT test checks the numeric values and compares the complete imported
 data frame with `haven::read_xpt()`, retaining the metadata in haven 2.6.0.
- Windows clock reads use direct bounded subprocess arguments, preferring an
 available isolated Python and falling back to PowerShell Stopwatch with a
 ten-second startup bound. Mixed clock sources, malformed results, timeouts,
 stale time evidence and the original total evidence window remain rejected.
- Check-profile paths resolve existing ancestors even if the leaf file or
 directory does not yet exist; empty flag fields are not flags. These address
 the observed Makevars/profile identity and unrelated-known-flags failures.
 Existing safety, backup and undo assertions remain in place.
- New offline regression cases cover these behaviors. Repeated local reader
 check directories are excluded from builds and Git. The installed guide is
 present and the historical source-archive missing-guide safeguard remains.

Executed in this revision: six documentation tests, ten source-archive fixture
tests, eleven release-manifest tests, five PTY readiness fixture tests (32
Python tests total), native key/mouse parser tests, and YAML parse/matrix
inspection. Production R and C source bytes are unchanged. No new runtime
dependencies. The clock/profile R tests, reader integration tests, R CMD check,
live PTY/ConPTY probes and GitHub release builds remain to be executed on their
target runners. The log messages do not distinguish clock startup timeout
from malformed command output; the implementation addresses both plausible
causes without bypassing the verification. The supplied convenience archive
has not been built by R CMD build and must be rebuilt before CRAN checks.

---

# Validation of prismrepl 0.7.0.9013

This revision audits and repairs documentation against the original 0.6.10
README, the 0.7.0.9012 repository, the command registry and DESCRIPTION.
Restores dependency acknowledgments and original inspiration/provenance credits,
adds optional-reader and model-adapter credits, updates installation and release
instructions, cross-links current workflows and regenerates the installed guide.
The six new offline documentation checks verify local links and heading anchors,
required acknowledgments, all declared dependency credits, the 45 command/alias
pairs, current archive examples and guide consistency. CI now runs the guard
before the Linux release check and build. Security guidance, contribution and
submission instructions, and the manual terminal checklist have been updated.
The retained figures remain historical renderer captures, not new screenshots.

Completed checks: all six documentation tests, guide synchronization check,
10 source-archive fixture tests, 11 release-manifest tests, five PTY readiness
fixture tests, and native key/mouse parser tests. Runtime R and C sources,
NAMESPACE, Rd pages, and the R regression suite are unchanged from 0.7.0.9012;
DESCRIPTION changes only its development version. No new runtime dependencies.
No R regression execution, comparative performance measurement, or live terminal
check was performed for this documentation-only revision. The prior 0.7.0.9012
R test correction still awaits a complete check log. The convenience source
archive has no invented Packaged timestamp; use R CMD build before checking.
External reference sites were consulted for new reader/model package credits;
the offline link guard checks local Markdown destinations and anchors, not
availability of all third-party websites.

---

# Validation of prismrepl 0.7.0.9012

The supplied Windows and Ubuntu R 4.6.2 checks of the genuinely built
0.7.0.9011 package passed all checks except testthat (three failures on each
platform) and the expected CRAN incoming-feasibility NOTE. Windows reported
7,723 passing assertions and Ubuntu 7,734. The visible final error in both
logs was test-array-viewer.R:178:3, attempting to load structural children
while the node still selected Preview. The complete failure output was not
provided.

Static inspection identified two incorrect synthetic Shift+Tab events in
that file. They sent key="backtab", modifiers=character(), even though
both native terminal implementations deliver key="tab", modifiers="shift".
The configured key lookup maps this real chord to complete_previous, which
.viewer_action maps to the internal backtab action. The artificial key never
switches views. This accounts plausibly for one error in the slice round-trip
case and the failure plus error in the list-array case, but the other two
reported failures cannot be independently confirmed from the truncated logs.

Both tests now send the real event. Their original assertions are retained;
additional assertions check the active view, original child indices, NULL
and environment cells, nested list drill-down and the preserved array slice
when returning to Preview. A separate viewer-records test checks the actual
Shift+Tab chord, ordinary Tab and a remapped backward-view shortcut. The POSIX
PTY probe now exercises the native CSI Z sequence and list-array drill-down.
Production R and C sources and all dependencies are byte-for-byte unchanged
from 0.7.0.9011, so the change does not add runtime work.

Actually completed for this revision: native parser test, all 10 source archive
fixture tests, 11 release manifest tests and five PTY readiness fixture tests;
syntax parsing of all 24 Python tools. The updated R regression suite, live
PTY/ConPTY probes and R CMD check have not been executed for 0.7.0.9012.
If any assertions still fail, retain the full tests/testthat.Rout.fail file.
The convenience source-format archive uses USTAR with no fabricated Packaged
field; rebuild with R before a CRAN check, as in previous versions.

---

# Validation of prismrepl 0.7.0.9011

Multidimensional ordinary arrays and contingency tables open in Preview as a
matrix of dimensions 1 and 2. Extra dimensions are selected with d/D and their
positions changed with comma/period or jumped to the endpoints with </>.
Dimension names and available labels remain visible. List arrays use safe
cell summaries and retain Children; one-dimensional arrays use their
available dimnames and the existing vector view. Empty dimensions are handled
explicitly. Basic console views and automatic bounded previews show the first
slice. The original arrays remain unchanged.

The cached descriptor retains the ordinary underlying storage and updates only
the slice offset. Normal page rendering reads selected cells directly; it does
not deliberately extract a whole plane, flatten the array, or build every slice.
Sorting, filtering and column-profile results are scoped to one slice and
invalidated when the slice changes; the user's settings carry across slices.
Large filter searches retain the existing deferred editing behavior. No editor,
terminal-native code or dependency changes. The first unclassing of an explicitly
classed array and R's own storage representation can still incur allocations.

Twelve new testthat cases cover all slices of 3D/4D/5D fixtures against base
subscripts, Unicode and dimension labels, independent axis/row/column navigation,
zero extents, singleton arrays, list arrays, known display classes, passive
custom classes, sorting and filtering, cache invalidation, deferred large
filters, contingency tables, bounded rendering and cached redraws. The former
flat-array filter assertion now checks first- and last-slice behavior. POSIX
PTY and Windows ConPTY probes exercise actual four-dimensional array navigation.
A new tools/benchmark-arrays.R compares cached and uncached matrix/data-frame/
array previews and measures slice changes; the old flattened array preview and
the new table preview are different uncached workloads.

Actually completed: native parser test, 10 source archive fixture tests,
11 release manifest tests and five PTY readiness fixture tests. An independent
Python calculation of 15,000 coordinates across ranks 3 through 7 agreed with
NumPy's column-major indexing; this validates the offset formula, not execution
of the R implementation. Updated Python probes pass syntax parsing. The R
regression suite, full R CMD check, live terminal integration tests and measured
performance comparisons remain pending. The convenience source archive uses
USTAR with no fabricated Packaged field; run R CMD build before checking.

---

# Validation of prismrepl 0.7.0.9010

The built-in import and install commands now recognize standalone unquoted
subcommands: `:import clipboard` / `:im c` and `:install refresh` / `:i r`.
The previous double-hyphen forms remain accepted and complete when explicitly
typed. The same canonical names and abbreviations work with all six supported
prefixes. Command completion and help prefer the new spelling; quoted arguments,
ordinary package lists, archive paths and shell arguments remain literal. Bare
import is still paste-ready and never reads the clipboard. Basic mode recognizes
all three clipboard spellings as its first path line without waiting for a
terminating blank line. The existing two-second timeout and subprocess cleanup
are unchanged.

Five new testthat cases cover exact subcommand recognition, mocked clipboard
staging, mocked package-index refresh and installation dispatch, completion
(including empty CRAN indexes and package-name collisions), and command-reference
labels for all prefixes. Existing basic-console and timeout tests now exercise
all clipboard spellings. No new dependencies, native changes or additional work
in the ordinary editor keystroke or render paths. Subcommand matching runs only
on command dispatch, explicit Tab completion and basic import path entry.

Actually completed: native parser test, 10 source archive fixture tests,
11 release manifest tests and five PTY readiness fixture tests. New R tests,
full R CMD check and live terminal tests remain pending. The convenience source
archive uses USTAR, and all package files are compared against the repository.
As before, use R CMD build before checking; no Packaged field is fabricated.

---

# Validation of prismrepl 0.7.0.9009

The user's Windows R 4.6.2 `R CMD check --as-cran` of a genuinely built
0.7.0.9008 archive passed the full testthat suite, examples, compiled-code
checks and both manuals, with zero errors and zero warnings. Its two NOTEs
were CRAN incoming feasibility (new submission and development version)
and one leftover `Rscript...` temporary file. The latter is consistent
with the real clipboard timeout test, which deliberately kills Rscript -e.
Windows R creates a temporary input file for -e and removes it during normal
R shutdown; a killed process cannot perform that cleanup.

Clipboard readers now run with a private temporary directory, supplied to
the subprocess through TMPDIR, TMP and TEMP. The parent removes that owned
directory on exit, including on timeout or a launch error. The parent
process environment and unrelated files are untouched. The two-second
process timeout and process-tree cleanup are preserved. No dependencies or
compiled code changed; ordinary editing and bracketed paste do not use this
path. There is only a directory creation and cleanup cost on explicit
clipboard reads.

The real timeout regression still uses Rscript -e to exercise the Windows
failure mechanism and now checks that the child's scratch directory is
removed. A new deterministic test covers successful, failed, timed-out and
failed-to-start processes, nested leftover files, literal arguments, output
preservation and environment isolation. The exact detritus NOTE has not
been reproduced independently; the updated R tests and full Windows check
remain to be executed. Source archives remain convenience archives requiring
R CMD build before checking. No synthetic Packaged field is inserted.

---

# Validation of prismrepl 0.7.0.9008

## Bare import and clipboard responsiveness

A bare import command previously called `.stage_clipboard()` synchronously
before restoring the editor. On Windows, the native GetClipboardData call
can request delayed rendering from another application. The reported first
`/im` hang is consistent with that code path, but the original live failure
has not been reproduced. A bare command now stages an import draft with the
preferred prefix and never consults the clipboard. Basic mode collects
literal path lines until a blank line and rejects a batch exceeding its
configured limits without evaluating a partial batch. Explicit clipboard
staging remains available via `:import --clipboard`. The Windows Unicode
clipboard reader runs in an isolated Rscript process; other read providers
use the existing processx dependency. Both use a two-second process timeout.
The existing native writer is unchanged. Normal keystroke processing and
terminal bracketed paste do not launch a helper.

## Exact imported names

Import plans now use literal basenames, including spaces, punctuation,
Unicode, case and filename extensions. R's deparser quotes non-syntactic
symbols with backticks. Numeric suffixes remain the collision-protection
mechanism. The same change applies to every registered import format.
Existing Excel list-of-data.tables semantics are unchanged.

## Verification

Eight additional R testthat cases cover literal basename and deparse/parse
round trips, real imports, duplicate names, bare imports for all prefixes,
failed clipboard reads, basic-mode path collection and limits, a deliberately
stalled subprocess, worker reply validation and temporary-file cleanup, and
literal helper arguments with invalid or oversized bytes. Existing import
assertions now use exact filename bindings. POSIX basic, inline and fullscreen
probes and the Windows ConPTY probe exercise /im as the first command and
check the real imported values. Documentation and the installed guide are
updated. No new dependencies or native code changes.

Actually completed: native parser test, ten source-archive fixture tests,
eleven release-manifest tests, five prompt-readiness fixture tests, syntax
parsing of all 24 Python tools, and archive integrity/file-content comparison.
The new R tests, live terminal integration tests, full R CMD check and
comparative performance measurements are pending. Explicit Windows clipboard
reads may have additional process-startup latency; ordinary editing and
bracketed paste do not incur that cost. The convenience source archive uses
USTAR and contains 157 files; no R-generated Packaged metadata is fabricated.
Use R CMD build on the extracted repository before checking.

---

# Validation of prismrepl 0.7.0.9007

The main console in fullscreen, inline and basic mode now shows `[N] r>`
with aligned continuation prompts. The numbered recall ledger records every
nonempty submission (including duplicate expressions) in chronological order,
retaining the latest history_limit submissions. IDs are stable during a
session, even when older entries expire. Recall resolves the ledger as it
existed before recording the recall command itself, so the oldest retained
entry can still be recalled at the retention boundary. Navigation and saved
history remain deduplicated and their existing format is unchanged.

Numbered prompt strings are computed once per draft, not per keystroke. The
additional bounded character-vector bookkeeping occurs once per submission.
No native code or package dependencies changed. Five additional testthat cases
cover duplicate submissions, eviction, Unicode/multiline history, filtering,
invalid IDs, recall without execution, and prompt alignment/cursor positioning.
The existing transcript recoloring test now also checks retained numbered
prefixes. POSIX basic, inline and fullscreen probes and the Windows ConPTY
probe verify numbering and recall. Three other POSIX probes and readiness
fixtures require the new exact numbered prompt. Blank and cancelled drafts do
not consume a number; cancellation in inline/basic mode is explicitly marked.

Actually completed: native parser test, ten source-archive fixture tests,
eleven release-manifest tests, five prompt-readiness tests, syntax parsing of
all 24 Python tools, and archive integrity/file-content comparison. The new
R testthat cases, full R CMD check, live terminal integration probes and
comparative performance measurements are pending. This convenience source
archive uses USTAR and the previous 156-file inventory; R-generated Packaged
metadata is intentionally not fabricated. Build using R CMD build before a
CRAN check, or use tools/build-prismrepl-source.R.

---

# Validation of prismrepl 0.7.0.9006

Long single logical lines now wrap in both native editor layouts. The short
inline path retains the existing compact renderer. ASCII wrap geometry is
vectorized, Unicode row boundaries are preallocated, and the native paste
buffer grows only on demand. A paste exceeding the configured capacity is
fully drained and rejected, never evaluated as a truncated prefix. The
ordinary basic-mode host reader is unchanged; explicit clipboard staging
bypasses it. Clipboard reads are still subject to the 8 MiB safety cap and
availability of a supported system clipboard provider.

New features: multiline import (including clipboard staging via an empty
import command), `:paste`, undoable whole-draft clearing, and horizontally
pannable full names in the structural explorer. No new dependencies.

Six additional testthat cases exercise long ASCII and Unicode expressions,
actual evaluation, full rejection of oversized pastes, clear and undo/redo,
clipboard staging, all command prefixes, multiline real-file imports and
full-name explorer navigation. POSIX native tests now send a paste exceeding
1 MiB and an oversized paste followed by another key. The Windows ConPTY
probe includes evaluation of a 12,000-character string and clearing a
multiline draft. The benchmark includes the actual inline renderer and
long-line geometry. These new R and live terminal tests and comparative
performance measurements remain pending.

The native key parser and all 25 Python checker/readiness fixture tests
passed. Python scripts were syntax checked. The convenience source archive
uses USTAR, follows the previous package file inventory with the added test,
and lacks R-generated Packaged metadata. Build with R CMD build before a
CRAN check; tools/build-prismrepl-source.R is included in the repository.

---

# Validation of prismrepl 0.7.0.9005

## Evidence from the user's 0.7.0.9004 checks

On R 4.6.2, Ubuntu 26.04.1 reported 6563 passed assertions, 1 failure, 7
skips and no test warnings; Windows 11 reported 6552 passed assertions,
1 failure, 9 skips and no test warnings. Both passed installation, examples,
compiled code and the PDF/HTML manual checks. Both failed the exact same
workspace inventory assertion in test-enhancement-imports.R. Some optional
reader tests were skipped (including unavailable fst, qs2 and readODS).
The two check NOTEs on each platform concern incoming feasibility and
source preparation metadata. The previous PAX, ICU and LaTeX failures are
absent from these logs.

## Correction

R/evaluate.R deliberately stores the last successfully evaluated expression
in `.Last.value` in the supplied environment. The import command uses the
normal evaluation pipeline, and a batch of assignments returns the last
assigned workbook. Existing evaluator and custom-command tests rely on this
behavior. The Excel test now checks the exact set of four expected bindings
and verifies that `.Last.value` is identical to the last imported workbook.
The base-format import test also checks the exact workspace inventory, last
value and preservation of that value after a failed missing-file preflight.
All prior data and collision assertions remain intact. No production R or C
code or dependency declarations changed (other than the version number).

The native parser and Python fixture checks were rerun, and archive file
inventories and bytes were compared with the previous revision. The revised
R assertions and full check are pending. Optional readers must be available
for strict reader validation. Performance measurements remain pending; this
is a test-only behavioral correction, with unchanged runtime implementation.
The downloadable source-format USTAR archive is not an R CMD build artifact;
no R-generated Packaged timestamp has been fabricated.

---

# Validation of prismrepl 0.7.0.9004

XLSX and XLSM imports now return a named list of data.tables. The import
plan uses one workbook load, preserves worksheet order and original names,
skips chart-only tabs, and keeps empty and hidden worksheets. The generated
assignment is self-contained and continues to protect existing workspace
names. Both required optional packages are checked before batch evaluation.
No mandatory dependency, native code, editor, or rendering path changed.

Regression tests cover single-sheet workbooks, real multi-sheet workbooks,
Unicode and special-character names, hidden and empty worksheets, headers
without observations, numeric, logical, text and date columns, missing
values, chart-only tabs, multiple workbooks, and dependency preflight.
The small XLSX fixture was generated locally with openpyxl and reopened to
verify its sheet inventory. The optional genuine XLSM fixture test was
updated to compare every worksheet to its upstream reader result.

Archive and fixture integrity were checked. The R regression tests, R CMD
build/check and performance comparison remain pending. The convenience
source-format tarball uses USTAR headers, without fabricated R build metadata.
This change has no new work on the normal editing/rendering path; total
Excel import time necessarily depends on the number and size of sheets.

---

# Validation of prismrepl 0.7.0.9003

## Evidence from the user's 0.7.0.9002 checks

Both R 4.6.2 checks compiled and installed the package and passed all
examples. Windows reported 6488 passing assertions, 7 failures and 9 skips;
Ubuntu reported 6496 passing assertions, 8 failures and 7 skips. Ubuntu's
previous ICU and LaTeX failures are resolved. Windows still has a MiKTeX
Inconsolata font error; the manual without index and HTML manual passed.
Ubuntu still reports the inherited/nonportable compiler flag NOTE; its
provenance should be confirmed using the existing developer diagnostics.
The source-format archive lacks R-generated build metadata.

## Corrections based on source inspection

- `R/script-editor.R`: convert both ends of a literal match from one-based
  character offsets to inclusive zero-based grapheme indices. This corrects
  the search cursor, wraparound and find-all highlighting in both source
  editors. The six existing failed-cursor candidates (three assertions for
  each source editor) explain the remaining six common failures plausibly;
  the complete test log is needed to confirm their identities.
- `R/model-view.R`: align confidence bounds by coefficient name, accepting
  both numeric matrices and data frames (as returned by current fixest).
  Retain NA only for genuinely unavailable/unmatched bounds. Additional tests
  cover both bounds, heteroskedasticity-robust summaries, reordering,
  missing terms, empty tables and nonnumeric input.
- `tests/testthat/test-launch-profile.R`: test the ordinary profile with
  R_PROFILE_USER unset (withr NA), and on POSIX test the distinct empty
  setting that disables profile loading. No change to the startup wrapper.
- Keep all previous tests, including the six search cursor assertions and
  the fixest confidence interval assertion. Add direct boundary/Unicode
  tests and actual ANSI highlighting assertions. Document retrieving the
  complete failure log and running targeted tests.

## Current validation

Only source inspection and the local native/Python checks recorded in
`tools/validation/` are completed for this revision. The R regression suite,
live terminal integration tests and benchmark comparisons have not been
executed here. The downloadable USTAR archive is a source-format convenience
archive, not an R CMD build artifact. Build the package from the repository
with R before conducting the final CRAN-style check. These focused fixes add
no work to normal typing or rendering without an active find-all operation;
no measured performance claim is made. Full logs and subsequent test results
are required before claiming that every reported failure has been resolved.

---

# Validation of prismrepl 0.7.0.9002

This revision responds to the supplied R 4.6.2 Windows and Ubuntu check logs.
On Windows 0.7.0.9001 compiled, installed and passed 4837 assertions; one
assertion still expected the old Ctrl+Y yank action (now Alt+Y). Three tests
were skipped. The Ubuntu run showed the missing libicui18n.so.74 dependency
of stringi and missing pdflatex. The supplied excerpt does not establish that
all 213 Linux failures have the same cause. Both checks passed installation,
syntax, namespace and compiled-code checks. The Windows PDF font failure
concerns MiKTeX's Inconsolata installation.

## Changes and new checks

- Corrected the stale test in test-editor.R to exercise Alt+Y, with separate
  undo, redo, input-limit and legacy-preference tests.
- Added 40 test cases across test-enhancement-editing.R,
  test-enhancement-imports.R and test-enhancement-viewers.R, including a
  seeded randomized edit test and fixtures for optional readers.
- Corrected coefficient-free model rendering; no additional work was added to
  the normal typing or rendering paths. Existing native C code is unchanged.
- Extended existing native POSIX and Windows terminal probes and configured
  separate strict optional-reader CI jobs.
- Added a reproducible baseline/candidate comparator. See docs/testing.md.

## Results in this revision

| Check | Result |
| --- | --- |
| Native standalone parser | Passed, including all Unicode scalar values and 100000 malformed cases |
| Python archive/release/readiness fixtures | 25 passed (10 + 11 + 4) |
| Python developer scripts and workflow YAML | Parsed |
| New R test cases | Added; execution pending |
| Updated PTY and Windows ConPTY probes | Configured; execution pending |
| Comparative responsiveness | Pending actual measurements |
| R CMD build and check | Pending |

The source-format tarball is assembled with USTAR headers, eliminating the
PAX-header warnings. It is not an R CMD build artifact: Packaged metadata is
intentionally not fabricated. Rebuild with R before a full CRAN check. Genuine
POR and XLSM fixture tests may skip if the optional readers ship no samples;
all import extensions have unconditional routing tests. No zero-failure or
no-regression claim is made for this development revision.

---

# Validation of prismrepl 0.7.0.9001

This development repository adds shared editing, idle signatures, script editing,
file imports, table tools and model comparisons. The original C sources and
mandatory R dependencies remain unchanged. The source ZIP is a repository
archive, not an R CMD build artifact or a compiled release.

| Check | Result |
| --- | --- |
| Native standalone key/mouse parser | Passed, including all Unicode scalar values and 100,000 malformed cases |
| Python source archive checker fixtures | 10 passed |
| Python release manifest checker fixtures | 11 passed |
| Python PTY readiness helper fixtures | 4 passed |
| New R regression tests | Added; execution pending |
| R CMD build/check and live terminal probes | Pending |
| Baseline/candidate performance measurements | Pending; harness included |

The 0.7.0.9001 maintenance change removes the archived qs dependency, adds
.qdata import, and reports a clear migration error for old .qs files.
The new regression tests, including optional qs2 round trips, have not been
executed. Source and repository archives were checked for integrity and
matching shared source files.

The new behavior has received static review. Do not treat these checks as
confirmation of the R implementation, cross-platform behavior or a measured
performance improvement. Historical records below are retained for provenance.

---

# Validation of prismrepl 0.6.10

## Scope and artifact status

The complete 0.6.9 GitHub ZIP and source-format tarball were verified against
both original SHA-256 checksums. The package source in those two archives
matched byte for byte. Version 0.6.10 preserves the live-prefix hint fix and
adds a literal single-local-archive installation path and a replacement
explicit terminal launcher. Native C files and NAMESPACE are unchanged.
The ordinary REPL has no new Imports; the optional launcher adds `later`
(>= 1.4.6) to Suggests. The launcher script is used only when copied and
invoked explicitly by the user. Package installation does not edit profiles.

## Checks actually completed

| Check | Result |
| --- | --- |
| Previous archive SHA-256 verification | Both match |
| Prior source comparison | All 138 files match |
| Current source inventory | 142 files (four new files) |
| Current source comparison | All 142 files match the repository |
| Native C files and NAMESPACE | Unchanged |
| Python developer-script syntax | All 24 scripts parsed |
| Workflow YAML | Both files parsed |
| Source archive checker fixtures | 10 passed |
| Release manifest checker fixtures | 11 passed |
| PTY readiness helper fixtures | 4 passed |
| R testthat suite | Not executed |
| Actual local archive installation | Not executed |
| POSIX and Windows live startup probes | Configured, not executed |
| R CMD build and R CMD check | Pending |

The 25 offline developer-tool fixture results are in `tools/validation/`.
The new R tests cover literal Windows/Unix paths, all prefixes and aliases,
repository batches, archive type selection, safe installer call construction,
missing archives, archive-only path completion and isolated profile selection
in child R processes. POSIX and Windows terminal probes exercise the automatic
launcher with and without workspace restoration, including a `.First` restored
from the saved image, ordinary unqualified `install.packages` and `lm`, and
return to base R. Both workflows include the probes. The `later` idle-callback
mechanism is documented by its upstream package; actual operation in this
release on a native Windows console still needs the terminal verification.
The README documents a manual dispatch fallback and the ordinary direct R
call. Neither previous R check logs nor historical figures are represented
as newly executed results.

## Source-format tarball

File: `prismrepl_0.6.10.tar.gz`

SHA-256: `426794e52e6cb53773e83f83e126f2d32c70f13f10f7adabfdb8eda921c3bb88`

The downloadable tarball is a source-format archive assembled from the
verified 0.6.9 source inventory and four new package files. It contains no
compiled objects, repository-only tools or fabricated R `Packaged` field.
It is intended for local installation/testing. It is not a final CRAN
submission artifact. The strict archive gate intentionally rejects it until
rebuilt by R; that gate has not been weakened.

From the parent of the extracted GitHub ZIP directory:

```sh
R CMD build prismrepl
python3 prismrepl/tools/check-source-archive.py prismrepl_0.6.10.tar.gz --description prismrepl/DESCRIPTION
R CMD check --as-cran prismrepl_0.6.10.tar.gz
```

Run the terminal launch probes on the installed candidate, including the
Windows host used for regular work, and retain the actual check results.
Review and submit only the R-built and checked archive. The existing
compiler-flag and clock diagnostic tools are unchanged in behavior.
No external publication or CRAN submission has been performed.
