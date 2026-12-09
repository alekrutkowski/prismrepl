# Compatibility, development and credits

## Compatibility and practical limits

R 4.5.0 and newer use the same editor, rendering, completion and inspection
features. The native R 4.6 binding inspector is retained on R 4.6 and newer.
On R 4.5, a compatibility path uses exported metadata helpers and supported R
interfaces to distinguish delayed, active, missing and ordinary bindings. An
already-evaluated promise whose value is the missing-argument sentinel remains
a value. Inspection does not run active bindings or force delayed expressions.
The appropriate implementation is selected at compilation time.
Use a binary built for your R major/minor series, or compile the source archive
with that R version. The release workflow produces binaries for the current
R release; older R users can install the same source package.

Full-screen mode needs an interactive terminal with supported input and ANSI
output. `ui = "auto"` chooses it when available. `ui = "fullscreen"` requires
it; `ui = "inline"` keeps terminal scrollback and the native editor. Switch live
with `:ui inline` or `:ui fullscreen`. Basic mode uses the host's line editor:

```r
prismrepl::repl(config = prismrepl::repl_config(ui = "inline"), mode = "basic")
```

The terminal's size determines layout. Truecolor, 256-color, 16-color and plain
text paths are available. Automatic color detection respects `NO_COLOR`;
explicit `color = TRUE` overrides it. `unicode = FALSE` uses simple decoration
characters while retaining Unicode input. Use `:doctor` for diagnostics.

R evaluation is synchronous on its main thread. <kbd>Ctrl+C</kbd> can interrupt R code,
but a native extension that does not check interrupts can remain busy. Ordinary
R output and conditions are captured for the transcript. External programs,
direct writes to OS stderr, interactive menus, debuggers or some custom console
integrations can need inline mode. Package installation commands deliberately
use the ordinary terminal while their subprocesses run.

Terminal font width, emoji rendering, IME behavior and reserved shortcuts vary.
Prism measures graphemes and display cells, but an emulator's rendering can
differ for unusual glyph sequences. Clipboard access also depends on the
host and installed helpers. Tests in this repository distinguish simulated
screen cells, real POSIX PTYs and native Windows ConPTY coverage.

The GitHub workflows cover Linux, Windows and macOS, each on x86-64 and ARM64.
A configured job is not a claim that it has run locally. Review the current
[validation record](../VALIDATION.md) before publishing a release.

## GitHub and CRAN development

The repository includes:

- `DESCRIPTION`, generated `NAMESPACE`, roxygen2 source comments and Rd pages;
- registered native routines, portable C sources and no vendored executables;
- offline unit tests, real POSIX PTY integration, and C sanitizer tests;
- a Windows ConPTY test for output-mode lifetime, UTF-8, conditions, input and resize;
- CI for Linux, Windows and macOS on x86-64 and ARM64;
- extra R-devel checks on Linux and Windows, and the minimum supported R version
  on Linux and Windows;
- a six-target binary release workflow with architecture verification,
  per-artifact build manifests and SHA-256 checksums;
- submission notes, a release checklist and this installation guide.

The project repository is
[alekrutkowski/prismrepl](https://github.com/alekrutkowski/prismrepl), also
recorded in `DESCRIPTION`. The repository ZIP includes the development tools
and GitHub Actions workflows.

```r
install.packages(c("testthat", "withr", "roxygen2", "rcmdcheck"))
roxygen2::roxygenise()
testthat::test_local()
rcmdcheck::rcmdcheck(args = c("--as-cran", "--no-manual"), error_on = "warning")
```

Package tests use temporary preferences for the full test suite and restore
the caller's environment afterwards. Your saved theme, AI provider and shortcuts
do not affect test expectations, and the tests do not edit your preferences.
Persistence tests use their own temporary files. Run
`Rscript tools/test-settings-isolation.R` to check the suite's setup and cleanup.
Rendering tests use explicit palettes whenever they compare colors. After
installing the checkout, run `Rscript tools/test-appearance-independence.R`
to repeat the rendering tests with simulated light and dark desktop defaults.
This catches assumptions about the host's appearance without changing actual
theme detection or the user's saved settings. Both CI workflows run this probe.
After installing the current checkout, run `Rscript tools/test-cran-worker.R`
to exercise real background processes against a temporary local repository.
It verifies success, failure, cancellation, timeout, repository switching,
namespace unload and normal R exit without using the network. Both CI workflows
run this probe on their installed package.

For CRAN, build the submission archive with R. From the repository root:

```sh
R CMD build .
python3 tools/check-source-archive.py prismrepl_0.7.0.9016.tar.gz
R CMD check --as-cran prismrepl_0.7.0.9016.tar.gz
```

To rebuild a trusted convenience source archive without the full checkout, use
`Rscript --vanilla tools/build-prismrepl-source.R SOURCE.tar.gz [OUTPUT_DIR]`
(replace the path and omit the brackets). The helper runs the current R builder,
verifies the generated metadata and writes to `built/` next to the input by
default. It refuses to overwrite an existing destination.

Use `python` if that is your Python 3 executable, as on many Windows installs.
The archive check verifies the build timestamp, metadata, source contents and
that the generated installed guide matches the checkout (apart from LF/CRLF
line endings). The guide is stored in `inst/prismrepl-guide/guide.md` because it
is not a vignette. The noninteractive `pkgbuild` build path can remove
`inst/doc` while preparing vignettes; the normal `R CMD build` and GitHub
Actions/rcmdcheck paths now use the same dedicated guide location. In an
installed package, read it with
`system.file("prismrepl-guide", "guide.md", package = "prismrepl", mustWork = TRUE)`.
When updating an older checkout, remove the superseded `inst/doc/guide.md`;
`.Rbuildignore` also excludes any leftover copy.
Submit the same checked `prismrepl_<version>.tar.gz` file unchanged. Repeat the build
and check after any source or metadata edit. R's build process applies
`.Rbuildignore`; manually compressing the checkout does not apply those rules.
The GitHub ZIP contains the README, figures, workflows and developer logs. The
CRAN tarball includes the installed guide and omits those repository-only files,
so its documentation has no broken links to excluded figures. See
[RELEASE.md](../RELEASE.md) for PowerShell commands and the submission checklist.
The submission notes in `cran-comments.md` are included in the GitHub bundle
and supplied separately; they are intentionally excluded from the source
tarball. Paste the relevant notes into the CRAN form's Optional comment field.
Static tools may also flag operations that are the purpose of an interactive
console, such as printing its prompt, changing directory, or installing a
package at the user's request. The
[submission comments](../cran-comments.md) explain the intended interactive
behavior and distinguish such findings from a failed `R CMD check` test.
That guide also lists the Ubuntu/WSL documentation tools needed for a complete
check with PDF and HTML validation, and explains compiler-flag and external
clock NOTEs.

### One-time setup for Ubuntu's inherited compiler flag

If an ordinary `R CMD check --as-cran` reports
`-mno-omit-leaf-frame-pointer`, use the supplied setup tool once for the R
installation you check with, then continue using the ordinary check command:

```sh
Rscript --no-init-file --no-site-file tools/fix-check-flags.R --apply
R CMD check --as-cran prismrepl_0.7.0.9016.tar.gz
```

The standalone download `prismrepl-fix-check-flags.R` contains the same tool
and its helper. Replace `tools/fix-check-flags.R` with that filename when you
are working without a repository checkout. Use the matching `Rscript` and
`R` executables. The tool requires `processx`, already a prismrepl dependency.

The tool first verifies that the exact flag comes from the selected R build,
using its default compiler settings with user and site Makevars disabled.
It then adds only that inherited flag to R's documented
`_R_CHECK_COMPILATION_FLAGS_KNOWN_` setting in the selected check environment
file, normally `~/.R/check.Renviron`. It prints the actual path, preserves
existing contents and recognized flags, saves a backup when needed, and
verifies the result in a fresh matching R process. Repeating the setup does
not duplicate the entry. A flag found only in local Makevars does not qualify.
[R Internals](https://cran.r-project.org/doc/manuals/r-release/R-ints.html#Tools)
documents this setting specifically for flags inherited from the R build;
[R Startup](https://stat.ethz.ch/R-manual/R-devel/library/base/html/Startup.html)
describes check environment file selection.

Compiler flags, optimization settings, Makevars and package source stay
unchanged. Compilation-flag checking remains enabled. This setup changes no
clock or timestamp-check setting and runs only when you invoke the developer
tool explicitly. Installing or loading prismrepl does not perform the setup.
A user check profile can be shared by several R installations: rerun the tool
when you switch or rebuild R so the inherited-flag evidence is checked again.

For a read-only inspection or to undo the setup, use:

```sh
Rscript --no-init-file --no-site-file tools/fix-check-flags.R --inspect
Rscript --no-init-file --no-site-file tools/fix-check-flags.R --undo
```

### Optional audited check when R cannot verify the current time

The separate message `unable to verify current time` concerns R's external
clock lookup. If its services are unavailable, the optional audited driver
verifies UTC independently before running the complete check:

```sh
Rscript --no-init-file --no-site-file tools/check-package.R prismrepl_0.7.0.9016.tar.gz
```

The standalone `prismrepl-check.R` includes the driver and its helpers in one
file. It reports a fresh output directory containing the complete check log
and a `preflight.txt` audit. Use the `Rscript` belonging to the R version you
want to check, with its normal `processx` dependency installed.

At least two independent HTTPS time sources must agree, with certificate
verification enabled. After verification, a temporary child-process profile
replaces R's duplicate remote-time lookup. The actual future-file timestamp
check retains its normal five-minute allowance, and compilation-flag checking
remains enabled. The driver preserves the effective existing profile and
records its temporary settings in the audit.

**The audited driver does not persist these settings.** Its temporary profile
is removed on exit. Use the one-time setup above for subsequent ordinary
checks to recognize a verified inherited compiler flag. A bare `R CMD check`
still uses R's own remote-clock services. The source archive, compiler command
and file timestamps are unchanged by either tool. Retain the audit when using
the driver and disclose the local configuration in submission comments; CRAN
uses its own environment.

For additional read-only configuration diagnostics:

```sh
Rscript --no-init-file --no-site-file tools/check-environment.R
```

Add `--network` for bounded probes of the public time services. The diagnostic
leaves the configuration unchanged. `--no-manual` is useful during development;
the final submission check includes the manual. Developer tests cover the
setup tool and the audited driver's profile, clock and failure handling.

### Binary release workflow

Tagging `v0.7.0.9016` builds six compiled packages and creates a **draft** GitHub
Release only if every target passes its check and build. `workflow_dispatch`
builds downloadable CI artifacts without creating a release. Its R-version
selector also supports the latest R 4.5 patch or exact R 4.5.0, so older-R users
can obtain matching native builds for all six targets. Tagged releases use the
current R release. The tag must
match `DESCRIPTION`. Windows binary jobs must pass the ConPTY test before their artifacts are released.
Review the draft and the terminal smoke checklist before
publishing it.

Linux compiled packages depend on the R series and system ABI used to build
them. They are not universal Linux binaries. Install an appropriate Linux
archive with `R CMD INSTALL`; use the source package when your ABI differs.
On Windows and macOS, use the corresponding archive for your R series and
architecture with `install.packages(..., repos = NULL, type = "binary")`.
Runtime dependencies still need installation separately.

Windows ARM64 builds use the community R distribution supported by
[r-devel/windows-arm64](https://github.com/r-devel/windows-arm64) and current
`r-lib/actions`. That R distribution is not an officially supported R Core
Windows release. Available runners and toolchains are documented by
[GitHub](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
and [r-lib/actions](https://github.com/r-lib/actions/releases).

CRAN acceptance is a review decision. Check with current R-devel/release,
resolve check results, review terminal behavior on your target systems, and
submit only after the release checklist is complete. See the
[CRAN policies](https://cran.r-project.org/web/packages/policies.html) and
[Writing R Extensions](https://cran.r-project.org/doc/manuals/r-release/R-exts.html).

## Licence, author and acknowledgments

Copyright 2026 Alek Rutkowski. MIT licence; see [LICENSE.md](../LICENSE.md).
Author and maintainer: Alek Rutkowski, <alek.rutkowski@gmail.com>.

This package contains original terminal/editor code. It is inspired by the
interactive workflow of Julia's REPL; it is not affiliated with Julia, radian,
Posit, or the AI providers documented in the help guide, and contains no copied source from
those REPLs.

The following projects make this package possible. All named upstream authors,
maintainers and contributors are gratefully acknowledged. Their authors and
contributors retain their own copyrights and licences. Dependencies are
installed separately; their source is not bundled here.

### Required R components

| Dependency                       | Contribution and attribution                                                                                           | Licence/reference                                                                  |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| R base/methods/stats/utils/tools | R Core Team; evaluation, parser, object metadata, S4 slots and Rd rendering                                            | [R](https://www.r-project.org/), GPL-2/GPL-3                                       |
| cli                              | Gábor Csárdi, Posit and contributors; ANSI utilities and capability checks                                             | [cli](https://cli.r-lib.org/), MIT                                                 |
| processx                         | Gábor Csárdi, Winston Chang, Posit, Ascent Digital Services and contributors; managed completion and clipboard workers | [processx](https://processx.r-lib.org/), MIT + LICENSE                             |
| rlang                            | Lionel Henry, Hadley Wickham, Posit and contributors; exported binding helpers for R 4.5 compatibility                 | [rlang](https://rlang.r-lib.org/), MIT                                             |
| stringi / ICU                    | Marek Gagolewski, Bartek Tartanus, Unicode/ICU and contributors; Unicode segmentation                                  | [full licences](https://raw.githubusercontent.com/gagolews/stringi/master/LICENSE) |
| utf8                             | Patrick O. Perry, Kirill Müller, Unicode Inc.; validation and width                                                    | [utf8](https://krlmlr.github.io/utf8/), Apache-2.0 and supplied notices            |

### Optional integrations and data readers

| Dependency | Contribution and attribution                                                                                                       | Licence/reference                                                                        |
| ---------- | ---------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| later      | Winston Chang, Joe Cheng, Charlie Gao, Posit and contributors; optional top-level startup scheduling                               | [later](https://later.r-lib.org/), MIT                                                   |
| remotes    | R community authors and contributors; optional GitHub package installation                                                         | [remotes](https://remotes.r-lib.org/), MIT + LICENSE                                     |
| jsonlite   | Jeroen Ooms and contributors; JSON import and developer renderer export                                                            | [jsonlite](https://cran.r-project.org/package=jsonlite), MIT + LICENSE                   |
| data.table | Matt Dowle, Arun Srinivasan, Tyson Barrett and contributors; delimited data import and by-reference conversion of Excel worksheets | [data.table](https://cran.r-project.org/package=data.table); MPL-2.0 or upstream LICENSE |
| openxlsx2  | Jordan Mark Barbone, Jan Marvin Garbuszus, openxlsx authors and contributors; XLSX/XLSM workbook and worksheet reading             | [openxlsx2](https://cran.r-project.org/package=openxlsx2); MIT + LICENSE                 |
| readxl     | Hadley Wickham, Jennifer Bryan, Posit and contributors; legacy XLS reader                                                          | [readxl](https://cran.r-project.org/package=readxl); MIT + LICENSE                       |
| readODS    | Gerrit-Jan Schutten, Chung-hong Chan and contributors; OpenDocument spreadsheets                                                   | [readODS](https://cran.r-project.org/package=readODS); GPL-3                             |
| xml2       | Hadley Wickham, Jim Hester, Jeroen Ooms, Posit and contributors; XML parsing via libxml2                                           | [xml2](https://cran.r-project.org/package=xml2); MIT + LICENSE                           |
| yaml       | Jeremy Stephens, Kirill Simonov and contributors; YAML parsing via libyaml                                                         | [yaml](https://cran.r-project.org/package=yaml); BSD-3-Clause + LICENSE                  |
| RcppTOML   | Dirk Eddelbuettel and Mark Gillard; TOML parsing via toml++                                                                        | [RcppTOML](https://cran.r-project.org/package=RcppTOML); GPL (>= 2)                      |
| haven      | Hadley Wickham, Evan Miller, Danny Smith and Posit; Stata, SPSS and SAS readers via ReadStat                                       | [haven](https://cran.r-project.org/package=haven); MIT + LICENSE                         |
| R.utils    | Henrik Bengtsson and contributors; compressed delimited-file support for fread                                                     | [R.utils](https://cran.r-project.org/package=R.utils); LGPL (>= 2.1)                     |
| arrow      | Apache Arrow project and contributors; Parquet and Feather readers                                                                 | [arrow](https://cran.r-project.org/package=arrow); Apache-2.0                            |
| fst        | Mark Klik and contributors; compressed data-frame serialization                                                                    | [fst](https://cran.r-project.org/package=fst); AGPL-3 or upstream LICENSE                |
| qs2        | Travers Ching and contributors, including the Zstandard authors; QS2 and QDATA serialization                                       | [qs2](https://cran.r-project.org/package=qs2); GPL-3                                     |
| foreign    | R Core Team and contributors; DBF reader                                                                                           | [foreign](https://cran.r-project.org/package=foreign); GPL (>= 2)                        |
| fixest     | Laurent Bergé and contributors; regression-model summaries, fit statistics and confidence intervals                                | [fixest](https://cran.r-project.org/package=fixest); GPL-3                               |

### Development, tests and figures

| Dependency              | Contribution and attribution                                                                                                      | Licence/reference                                                                    |
| ----------------------- | --------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| ps                      | Jay Loden, Dave Daeschler, Giampaolo Rodola', Gábor Csárdi and Posit; process inspection in worker lifecycle probes               | [ps](https://ps.r-lib.org/), MIT + LICENSE                                           |
| pkgload                 | Hadley Wickham, Winston Chang, Jim Hester, Lionel Henry, Posit and R Core contributors; source-mode development probes            | [pkgload](https://pkgload.r-lib.org/), MIT + LICENSE                                 |
| testthat                | Hadley Wickham, Posit, R Core and contributors; development tests                                                                 | [testthat](https://testthat.r-lib.org/), MIT                                         |
| withr                   | Jim Hester, Lionel Henry, Kirill Müller, Kevin Ushey, Hadley Wickham, Winston Chang, Posit and contributors; scoped test settings | [withr](https://withr.r-lib.org/), MIT                                               |
| roxygen2                | Hadley Wickham, Peter Danenberg, Gábor Csárdi, Manuel Eugster and Posit; documentation generation                                 | [roxygen2](https://roxygen2.r-lib.org/), MIT                                         |
| rcmdcheck               | Gábor Csárdi and contributors; development checks                                                                                 | [rcmdcheck](https://rcmdcheck.r-lib.org/), MIT                                       |
| r-lib/actions           | R community maintainers; CI setup and checking                                                                                    | [r-lib/actions](https://github.com/r-lib/actions), MIT                               |
| GitHub Actions          | GitHub and contributors; checkout and artifact transfer                                                                           | [actions](https://github.com/actions), individual MIT licences                       |
| Pillow                  | Alex Clark and contributors; optional developer-only figure rendering                                                             | [Pillow](https://github.com/python-pillow/Pillow/blob/main/LICENSE), MIT-CMU         |
| DejaVu Sans Mono        | DejaVu contributors; optional local font for developer figures                                                                    | [DejaVu](https://dejavu-fonts.github.io/License.html), Bitstream/DejaVu/Arev notices |
| Python standard library | Python Software Foundation and contributors; optional developer-only PTY/release scripts                                          | [Python](https://docs.python.org/3/license.html), PSF licence                        |


Optional clipboard helpers are installed separately: [wl-clipboard](https://github.com/bugaevc/wl-clipboard), [xclip](https://github.com/astrand/xclip), and [xsel](https://github.com/kfish/xsel). Their upstream licences apply; no helper source is bundled. Native Windows clipboard support uses Microsoft's documented Win32 APIs.

The optional Git executable is used for repository inspection under its own
[GPL-2.0 licence](https://git-scm.com/about/free-and-open-source). AI provider
names identify optional external web destinations. These services are not
runtime dependencies, bundled clients, or an affiliation. Their product names
and marks belong to their respective owners. The [`searcher` documentation](https://cran.r-project.org/package=searcher) by
James Balamuta is acknowledged as a reference for browser URL conventions;
its code is neither used nor bundled.

The full upstream author lists, citation information, and licence files are
available from the linked project or CRAN pages. These credits cover direct
runtime, optional and developer dependencies, not every transitive dependency.
For installed R packages, `citation("packageName")` and
`packageDescription("packageName")` provide version-specific attribution.
The retained renderer figures have their own [provenance and credits](../tools/figures/README.md).

[Documentation index](../README.md) · [New features](new-features.md)
