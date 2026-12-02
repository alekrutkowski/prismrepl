# Validation of prismrepl 0.6.8

Validated on 2 December 2026. These results identify the exact delivered source
archive. The GitHub ZIP includes matching source files, documentation, workflows
and the evidence linked below.

## Exact source archive

- File: `prismrepl_0.6.8.tar.gz`.
- Built with `R CMD build` using R 4.6.2.
- Build timestamp: `2026-12-02 09:00:53 UTC`.
- Source files: 138, without compiled objects or repository-only material.
- SHA-256: `2022bbd70b55e0e539d6900d433fef0d339aecd38a3db5f13d7f537d37cdb9bc`.

The [build log](tools/validation/R-CMD-build.log) and
[archive gate](tools/validation/source-archive.log) identify the artifact.
All 137 packaged source files other than DESCRIPTION match the GitHub checkout
byte for byte. R adds build metadata to DESCRIPTION. Checking did not modify
the source archive. `.Rbuildignore` excludes repository-only documentation,
workflows, developer tools and validation evidence from the CRAN package.

## Complete checks of the final archive

Both checks ran on Linux x86-64, Debian 13, with examples, native-code checks,
the full test suite, PDF generation and HTML validation enabled. PDF generation
used `R_RD4PDF=times,hyper`.

| Result                       | R 4.5.0, audited clock | R 4.6.2, ordinary check |
| ---------------------------- | ---------------------- | ----------------------- |
| rlang version                | 1.1.5                  | 1.3.0                   |
| Errors                       | 0                      | 0                       |
| Warnings                     | 0                      | 0                       |
| NOTEs                        | 1: New submission      | 1: New submission       |
| Passed test assertions       | 4,224                  | 4,224                   |
| Test warnings or failures    | 0                      | 0                       |
| Skipped tests                | 0                      | 0                       |
| Future file timestamps       | OK                     | OK                      |
| Compilation flags            | OK                     | OK                      |
| Examples                     | OK                     | OK                      |
| PDF manual                   | OK                     | OK                      |
| HTML manual                  | OK                     | OK                      |
| Check directory and detritus | OK                     | OK                      |

Evidence:

- R 4.5.0: [check log](tools/validation/R-4.5.0-audited/00check.log),
  [test results](tools/validation/R-4.5.0-audited/testthat.Rout),
  [compilation](tools/validation/R-4.5.0-audited/00install.out),
  [dependency versions](tools/validation/R-4.5.0-dependencies.txt),
  [clock and environment audit](tools/validation/R-4.5.0-audited/preflight.txt).
- R 4.6.2: [check log](tools/validation/R-4.6.2-ordinary/00check.log),
  [test results](tools/validation/R-4.6.2-ordinary/testthat.Rout),
  [compilation](tools/validation/R-4.6.2-ordinary/00install.out),
  [dependency versions](tools/validation/R-4.6.2-dependencies.txt).

The NOTE contains the maintainer identity and `New submission`. These local
checks do not constitute a CRAN acceptance decision.

## Terminal launcher and documentation

The README retains the attached terminal-launch recipe for Bash/Linux/WSL2
and PowerShell/Windows, including its exact executable commands. It adds
navigation, WSL installation context, a Windows environment-variable reference
and an explicit explanation of early-startup behavior. All five Bash code
blocks pass `bash -n`; the added internal heading links resolve uniquely.
The installed `inst/doc/guide.md` exactly matches the current README-derived
guide transformation.

The [launcher probe](tools/validation/launch-profile.log) used real Linux
pseudo-terminals with both R 4.5.0 and R 4.6.2, loading the final archive's
installed package. The startup file contained exactly `prismrepl::repl()`.
The alias used a scratch profile path with spaces in place of the real home
path. It forwarded `-q`, opened the full-screen console and evaluated R code.
`:quit` returned to ordinary R, which completed workspace restoration and
package attachment. A later normal R session used its ordinary project
profile. The parent shell environment and real user profiles were unchanged.

The timing caveat in the README is intentional: this profile-based recipe
starts Prism before R completes initialization. R's startup documentation also
cautions about interactive startup code. A normal R session followed by
`prismrepl::repl()` remains documented for users who need their ordinary
startup completed first. Windows command syntax was checked against official
R and PowerShell documentation; this report does not claim a native Windows
launcher run.

## Windows path regression coverage

The real-file prefix test creates a temporary directory, normalizes that
directory with `normalizePath(..., winslash = "/", mustWork = TRUE)`, and only
then constructs its input and expected filename. Its exact assertions for
spaces, quoting and all six command prefixes remain in place. The existing
`withr::local_tempdir()` cleanup scope is retained.

R documents that [file.path()](https://stat.ethz.ch/R-manual/R-devel/library/base/html/file.path.html)
inserts `/` on Windows, while
[normalizePath()](https://stat.ethz.ch/R-manual/R-devel/library/base/html/normalizePath.html)
lets the caller select consistent Windows separators. Normalizing the fixture
before completion gives the test an intentional presentation style.

`tests/testthat/test-command-prefix-windows.R` includes 60 assertions through the
public `complete_r()` entry point. It tests all six prefixes with unquoted and
double-quoted mixed Windows paths, checking:

- The exact completed path, with consistent backslashes and preserved spaces.
- The replacement start and end offsets.
- The reconstructed command, including its original prefix and quotes.
- The literal path returned by command parsing.
- The normalized directory passed to file enumeration.

The test clones the completion helper into a private environment with a Windows
platform value and deterministic directory entries. A local namespace binding
is restored at test exit. It does not change base `.Platform`, write files or
skip execution on non-Windows systems. These assertions passed as part of both
complete archive checks.

## Clock and compiler settings

R 4.6.2 used ordinary `R CMD check --as-cran`, without a clock override.
R 4.5.0 used [tools/check-package.R](tools/check-package.R). The driver verified
UTC from fresh, certificate-verified HTTPS Date responses from CRAN,
Google and Cloudflare. All three responses were accepted and are recorded in the audit.
After successful independent verification, the temporary child profile set:

```text
_R_CHECK_COMPILATION_FLAGS_=TRUE
_R_CHECK_SYSTEM_CLOCK_=FALSE
_R_CHECK_FUTURE_FILE_TIMESTAMPS_=TRUE
_R_CHECK_FUTURE_FILE_TIMESTAMPS_LEEWAY_=5m
```

Only R 4.5.0's duplicate external-clock lookup was replaced for that check.
The future-file comparison and compilation-flag checks remained enabled.
The audit records the observations, effective settings, archive checksum and
successful exit status. No source timestamp, compiler flag, installed R file
or persistent user configuration was changed.

Neither R build supplied `-mno-omit-leaf-frame-pointer`, and no known-flag
exception was added. The existing explicit Ubuntu/WSL setup tool remains in
[tools/fix-check-flags.R](tools/fix-check-flags.R), with its scope documented in
[RELEASE.md](RELEASE.md). Package installation does not run that setup.

## Source, documentation and execution scope

A byte comparison against the release input confirms that 39 of 41 R
implementation files are identical and the other two differ only in version
labels. All seven native source/build files, 54 test files, 31 Rd files and
NAMESPACE are byte-identical. See the
[source-scope record](tools/validation/source-scope.log). No runtime dependency
was added. Runtime command, path, history, persistence and rendering behavior
is preserved.

The README, installed guide and installation examples identify version 0.6.8.
All 14 renderer captures were regenerated from the current compositors and the
installed final archive; their JSON records version 0.6.8. See
[tools/figures](tools/figures), the [render log](tools/validation/render-demo.log)
and the [PNG generation log](tools/validation/figures.log).

Native execution reported here was Linux x86-64. The Windows-specific R logic
was exercised deterministically on that host; a native Windows check of this
archive has not been run here. The existing GitHub workflow runs the complete
suite on Windows x86-64 with release, devel and explicit R 4.5.0, and Windows
ARM64 with release. Those jobs require their own execution. Native WSL2, macOS,
ARM64 and R-devel results are not claimed. The GitHub ZIP is a source checkout.
