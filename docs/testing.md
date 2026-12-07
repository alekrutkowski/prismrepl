# Testing and performance validation

[Documentation index](../README.md)

## Build and check from the repository

Run in the extracted repository directory's parent (adjust the folder name as needed):

```sh
R CMD build prismrepl-main
R CMD check --as-cran --no-manual prismrepl_0.7.0.9005.tar.gz
```

Remove `--no-manual` once LaTeX is working to check the complete PDF manual.
The convenience source-format download lacks R-generated `Packaged` metadata;
rebuild with R before a release/CRAN check. The repository's strict archive gate
continues to require an actual R-built archive.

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

Run the full suite afterwards. Version 0.7.0.9003 corrects zero-based grapheme
search offsets, accepts named numeric confidence bounds from matrix and data
frame results, and tests normal startup with R_PROFILE_USER genuinely unset.
The ordinary REPL typing path is unchanged by these fixes. Version 0.7.0.9004
adds named lists of data.tables for XLSX and XLSM workbooks. Tests cover
reader preflight, sheet order and names, hidden and empty sheets, chart-only
tab exclusion, typed cell values, single-sheet and multiple-workbook imports.
Version 0.7.0.9005 corrects the expected workspace bindings in the Excel batch
integration test: `.Last.value` is an intentional evaluation result, not a
leaked temporary. Tests check its value explicitly for Excel and base-format
imports and verify that failed preflight leaves it unchanged. No runtime code
changed in this revision.

## Test coverage of the 0.7 features

| Area | Automated checks |
| --- | --- |
| Shared editing | Native chords, undo/redo branches, randomized grapheme edits, byte/line metadata, autopairs, input limits, history, completion, preference migration |
| Signatures | Nested and named arguments, comments, strings, disabled hints, promises and active bindings, idle scheduling, native POSIX integration |
| Reindent | Pipes, nested blocks, multiline strings, parse equivalence, idempotence, undo/redo |
| Source editor | Find-next wraparound, find-all, literal replace/replace-all, empty replacement, rejected oversized edit, explicit save/discard/stage, encoding, BOM, newline style, external modification |
| Imports | Registry and safe assignment construction for every extension, paths and quoting, multiple files, name collisions, missing files, real fixtures and metadata, compressed files |
| Table explorer | Stable sorting, original row positions, pagination, column navigation, filters, profile cache, deferred large searches, cancellation, matrices and data.table immutability |
| Model viewer | Native lm/glm/fixest statistics, confidence intervals, missing/aliased terms, coefficient-free models, narrow widths, explicit safe binding selection |
| Native terminals | POSIX full-screen and inline signature/undo/redo, Windows ConPTY undo/redo through actual input and evaluation |

Tests using optional packages skip when they are unavailable in ordinary checks.
The separate Windows/Linux reader CI jobs set `PRISM_REQUIRE_IMPORT_READERS=1`
and explicitly install optional readers including Arrow, fst, qs2 and readODS.
A missing required reader is then an error rather than a skip. Genuine POR and
XLSM fixture tests still explicitly skip if those sample files are absent from
the installed upstream packages; extension routing is always tested. No external
files or network services are needed during test execution.

## Compare responsiveness against the 0.6 baseline

Use the same R build, machine and settings, ideally an idle machine. Install the
baseline and candidate into separate libraries and use the candidate's identical
benchmark script for both. In Bash, with the working directory at the repository:

```sh
mkdir -p "$HOME/prism-benchmark/baseline" "$HOME/prism-benchmark/candidate"
R CMD INSTALL -l "$HOME/prism-benchmark/baseline" /path/to/prismrepl_0.6.10.tar.gz
R CMD INSTALL -l "$HOME/prism-benchmark/candidate" /path/to/prismrepl_0.7.0.9005.tar.gz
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

## Local environment issues in the supplied 0.7.0.9001 check logs

On Ubuntu, the installed stringi shared object needs a missing ICU 74 library.
Reinstall stringi from source against the current system ICU (install
`libicu-dev`, `pkg-config`, and `build-essential` first), or use the package's
bundled ICU with `configure.args = "--disable-pkg-config"` to reduce dependence
on future system ICU upgrades. Test `library(stringi); stringi::stri_info()` in a
fresh R session before rerunning package checks. See the upstream
[installation instructions](https://github.com/cran/stringi/blob/master/INSTALL).

The missing `pdflatex`, MiKTeX Inconsolata font and HTML Tidy reported in the
logs are separate toolchain problems. On Ubuntu install `texlive-latex-base`,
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
