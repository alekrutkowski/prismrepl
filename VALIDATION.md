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
