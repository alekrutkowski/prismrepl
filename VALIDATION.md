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
