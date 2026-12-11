# Installation and screen

## Install and start

Use R 4.5.0 or newer. Install the five external runtime dependencies, then the
source archive:

```r
install.packages(c("cli", "processx", "rlang", "stringi", "utf8"))
install.packages("prismrepl_0.7.0.9022.tar.gz", repos = NULL, type = "source")
prismrepl::repl()
```

Building the source package requires a C compiler and the R development tools
for your platform. Windows users need the matching
[Rtools](https://cran.r-project.org/bin/windows/Rtools/). Linux users need the
R development components; macOS users need the command-line build tools.
The release workflow builds compiled packages for six platform/architecture
combinations. Dependencies must still be installed separately.

On Windows, start **Rterm.exe inside Windows Terminal**, then call
`prismrepl::repl()`. For example, if Rterm is on your PATH, run
`Rterm.exe --vanilla` from PowerShell. The Windows R GUI is a different host
and uses the basic fallback. On Linux or macOS, start interactive R in a terminal.

From an unpacked repository you can also install with `R CMD INSTALL .`.
If your download is a ZIP containing a `.tar.gz`, extract the inner file first.
For a real CRAN-style check of a convenience archive, rebuild it with R; see
[build instructions](development.md#github-and-cran-development).
Loading or attaching the package does not start the console or change your
`.Rprofile`, terminal settings, global condition handlers or history files.
`:quit`, or `:q`, returns to the ordinary R prompt without closing R.

### Optional data readers and integrations

The five runtime packages above are sufficient for normal REPL use. Install
only the extra readers needed for your files. For common imports:

```r
install.packages(c("data.table", "openxlsx2", "readxl", "haven",
                   "jsonlite", "xml2", "yaml", "RcppTOML", "R.utils"))
```

For optional additional formats, install `readODS`, `arrow`, `fst`, `qs2` or
`foreign` if available for your R version and platform. `fixest` supplies
its own estimation and model-summary methods. `remotes` enables `:installgh`;
`later` enables automatic startup on Linux and macOS. The importer never installs
packages automatically. See [all supported formats](new-features.md#import-files-directly)
and [credits](development.md#licence-author-and-acknowledgments).

### Launch Prism directly from a terminal

Create a `prismr` command to start R and open Prism **after R's normal
startup**. On Linux and macOS, the launcher uses the optional
[`later`](https://later.r-lib.org/reference/later.html) package to schedule
Prism at R's top-level prompt. On Windows, type `0` and press Enter at the
ordinary R prompt to activate Prism. Windows does not require `later`.
Normal calls to `prismrepl::repl()` do not need `later` on any platform.

**If you already use `prismr`, replace the old `start_prismrepl.R` file.**
The old one-line profile (`prismrepl::repl()`) entered Prism too early, before
R restored the workspace or attached its default packages. Windows wrappers
that used a deferred `later` callback could also compete with Rterm's own
keyboard reader. Installing this package alone does not overwrite your
launcher or your profiles.

#### Prepare the startup script (both platforms)

Start ordinary R once, install the optional launcher dependency on POSIX,
and copy the new startup script from the installed package. The following code uses the
Windows user-profile directory (the usual PowerShell `$HOME`) or the Unix home
directory. Back up your existing script first if you customized it.

```r
if (.Platform$OS.type != "windows") install.packages("later")
home <- if (.Platform$OS.type == "windows") Sys.getenv("USERPROFILE") else path.expand("~")
stopifnot(nzchar(home), dir.exists(home))
file.copy(
  system.file("launch", "prismr.R", package = "prismrepl", mustWork = TRUE),
  file.path(home, "start_prismrepl.R"),
  overwrite = TRUE
)
```

Automatic POSIX startup needs `later` version 1.4.6 or newer. Install Prism
and, on POSIX, `later` in the same R installation you will launch. The script is also
available as `inst/launch/prismr.R` in the GitHub source folder; you can copy
it directly instead. WSL2 uses its own Linux home, R installation and shell
configuration, independently of native Windows.

#### Linux (including WSL2)

Open `~/.bashrc` in a text editor, for example:

```bash
nano ~/.bashrc
```

Remove any older `alias prismr=...` line and add this Bash function:

```bash
unalias prismr 2>/dev/null || true
prismr() {
    PRISMREPL_PREVIOUS_PROFILE="${R_PROFILE_USER-}" \
    R_PROFILE_USER="$HOME/start_prismrepl.R" R "$@"
}
```

Save the file (in Nano, <kbd>Ctrl+O</kbd>, <kbd>Enter</kbd>, <kbd>Ctrl+X</kbd>)
and reload it:

```bash
source ~/.bashrc
```

```bash
R                    # Ordinary R session
prismr               # R with Prism
prismr -q            # Quiet R startup, then Prism
prismr --no-restore  # Do not restore a saved workspace
```

#### Windows (PowerShell)

Open Windows Terminal with a PowerShell tab. Create the PowerShell profile if
needed, then open it in a text editor:

```powershell
if (!(Test-Path $PROFILE)) {
    New-Item -ItemType File -Path $PROFILE -Force | Out-Null
}
notepad $PROFILE
```

Replace your previous `prismr` function with the following. Choose the
appropriate `Rterm.exe` path for your R version and architecture:

```powershell
function prismr {
    & "C:\Program Files\R\R-4.6.2\bin\x64\Rterm.exe" `
        "PRISMREPL_PREVIOUS_PROFILE=$env:R_PROFILE_USER" `
        "R_PROFILE_USER=$HOME/start_prismrepl.R" @args
}
```

For native ARM64 installations, adjust the executable path accordingly. If
`Rterm.exe` is on your PATH, use a version-independent function instead:

```powershell
function prismr {
    & Rterm.exe "PRISMREPL_PREVIOUS_PROFILE=$env:R_PROFILE_USER" `
        "R_PROFILE_USER=$HOME/start_prismrepl.R" @args
}
```

Save the file and reload the profile:

```powershell
. $PROFILE
```

If local profile execution is blocked, review your organisation's security
policy before changing it. The PowerShell arguments are forwarded unchanged
by `@args`:

```powershell
prismr
prismr -q
prismr --no-restore
```

When the launcher displays its activation message, enter `0` at R's ordinary
prompt. The first successfully evaluated expression must be the literal `0`
(or `0L`); any other first expression leaves ordinary R in control. You can
always enter `prismrepl::repl()` directly instead. This one-key Windows
activation avoids an input race in Rterm without changing R's internals.

#### How it works

The shell wrapper supplies `R_PROFILE_USER` for that child process and passes
any existing selection in `PRISMREPL_PREVIOUS_PROFILE`. The new startup script
restores that selection and sources the original user or project profile in
`.GlobalEnv`, rather than calling Prism immediately. With no explicit prior
profile, it chooses `.Rprofile` in the starting directory, then R's home
profile. R itself subsequently restores `.RData` when requested, runs `.First()`
and attaches the configured default packages. On POSIX, the one-shot `later`
callback opens Prism when R reaches the top-level prompt; a brief ordinary
`>` prompt may appear first. On Windows, a one-shot top-level task callback
activates Prism only after the explicit first expression `0` has finished.
Rterm's separate console reader is then idle. The callback is removed after
that first task; it does not activate again after `:quit`. The launcher does
not modify R's internal startup functions or force a
particular set of default packages. In particular, if you deliberately set
`options(defaultPackages = character())`, the launcher does not attach `utils`
or `stats` against your wishes.

The older shell definition still works with the replacement script when you do
not already use an explicit `R_PROFILE_USER`, but updating the shell definition
is recommended so a custom profile selection is preserved. The wrapper does
not edit your `.Rprofile`, `.Renviron` or environment persistently. Normal R
launches do not use it. If a custom `.Renviron` overrides `R_PROFILE_USER`, the
wrapper may be bypassed; run ordinary R and call `prismrepl::repl()` in that case.

On POSIX, the callback relies on the terminal host processing `later`'s idle
events. If Prism has not appeared at the ordinary prompt, and the startup script ran with
`later` installed, enter `later::run_now()` to dispatch the pending callback.
If you prefer no extra dependency, launch ordinary R and run
`prismrepl::repl()` at its prompt. Do not manually dispatch pending `later`
callbacks from within your startup profile or `.First()`.

`:quit` (or `/quit`, etc.) returns to the ordinary R prompt, with your current
workspace and attached packages still in place. Noninteractive invocations do
not start Prism. `--vanilla` or `--no-init-file` bypass the launcher profile,
and therefore start R without Prism. See the official
[R startup documentation](https://search.r-project.org/R/refmans/base/html/Startup.html)
and [later callback documentation](https://later.r-lib.org/reference/later.html).
Windows uses [R's top-level task callbacks](https://search.r-project.org/R/refmans/base/html/taskCallback.html).

### A first session

Type these in Prism's input area, one at a time:

```text
x <- datasets::iris
:objects
:doc mean
:h package
:theme white
:quit
```

The first line is R code. A line beginning with `:` is a Prism command.
In `:objects`, choose `x` and press <kbd>Enter</kbd> to inspect it, then press <kbd>Escape</kbd> to
close the explorer. In documentation, `/` opens search. In the command palette,
type words such as `install package`, choose a result, then finish the staged
command at the prompt. No selected command runs until that final <kbd>Enter</kbd>.

## The screen and session pane

The main pane contains the transcript and a multiline input field. The header
shows session state, while the footer shows useful shortcuts. The display
follows the actual terminal size; a narrow window hides the sidebar and wraps
input and conditions to the available width.

The sidebar has three modules:

| Module    | What it shows                                                             | What a click stages                             |
| --------- | ------------------------------------------------------------------------- | ----------------------------------------------- |
| WORKSPACE | R process RAM, object names, types/classes, dimensions and optional sizes | `:view NAME`, or `:objects` for more items      |
| PACKAGES  | Attached packages                                                         | `:docs PACKAGE`, or the full package list       |
| FILES     | Parent folder, subfolders and files in the current directory              | `:cd PATH` for folders, `:files PATH` for files |

A click stages a command for review in the input field. A drag selects text.
The sidebar refreshes after each submitted expression or command, so it follows
assignments, package attachment and changes to the working directory.

Each module ends with a compact command hint bar: `:objects inspect  :rm select`,
`:packages list  :detach select`, or `:files browse`. The command labels use an
accent color and the explanations use the footer's text style, with the same
two-space separation as hints elsewhere. These bars remain visually separate
from object, package and file entries. A short sidebar click stages a command;
it still needs <kbd>Enter</kbd> in the main input field before execution.

Use `:sidebar` to choose whether to show the pane, or apply `:sidebar off` or
`:sidebar on` directly. `:status` opens a field selector: <kbd>Space</kbd> toggles a field,
`a` selects or clears all fields, and <kbd>Enter</kbd> applies the selection, including
an empty selection. You can also enter `:status process_memory directory git objects packages memory`
or `:status none` directly. These display choices last for the current session.

**Total R memory is shown by default** as `R RAM: ... MiB` or `GiB`, both in
the status line and at the top of WORKSPACE. The `process_memory` field reports
the operating system's current resident-memory estimate for this R process,
including R itself, loaded libraries and native allocations. It includes shared
resident pages, excludes swapped-out memory and other processes, and is not a
lifetime peak. It refreshes when the prompt returns after an expression or
command, using one snapshot for both locations. Reading the counter neither
forces garbage collection nor starts a subprocess. The native counters use the
[Windows working set](https://learn.microsoft.com/en-us/windows/win32/api/psapi/ns-psapi-process_memory_counters),
[Linux resident pages](https://www.kernel.org/doc/html/latest/filesystems/proc.html),
or the equivalent macOS task information.

The separate, optional `memory` field shows the approximate sum of workspace
`object.size()` results and per-object sizes. Shared storage can be counted
more than once, and some native allocations are absent from that sum. Object
size calculation stays off by default. Use `:status process_memory directory git`
for the default status fields, or add `memory` to display both measurements.
If a process-memory counter is unavailable, Prism says so explicitly.

Git inspection is read-only and uses an optional Git
executable. It reports branch and tracked-file changes without refreshing on
every keystroke.

[Documentation index](../README.md) · [New features](new-features.md)
