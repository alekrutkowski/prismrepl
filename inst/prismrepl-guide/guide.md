# Prism REPL guide

Version 0.7.0.9022.

Generated from the repository documentation. Developer-only links open the source repository.

## Contents

- [Capabilities at a glance](#capabilities-at-a-glance)
- [Install and start](#install-and-start)
- [Editing R expressions](#editing-r-expressions)
- [Packages and files](#packages-and-files)
- [Editing functions with :edit](#editing-functions-with-edit)
- [Compatibility and practical limits](#compatibility-and-practical-limits)
- [Numbered recall, editing, import, table and model reference](#numbered-input-and-recall)
- [Licence, author and acknowledgments](#licence-author-and-acknowledgments)

## Capabilities at a glance

- `:help`, or `:h`, is a searchable command palette. Search names, aliases,
  descriptions and groups. Choosing a command puts it in the input field;
  **you review it, supply arguments, and press <kbd>Enter</kbd> to execute it**.
- Every command has an unambiguous one-letter or two-letter alias. Submitted
  console commands and ordinary R expressions share the same searchable history.
- Choose a persistent command prefix with `:prefix /`. The supported prefixes
  are `:`, `/`, `;`, `,`, `@` and `$`; menus and hints follow your saved choice.
- R syntax highlighting includes rainbow delimiters, a distinct highlight for
  the matching pair at the cursor, and automatic insertion of closing brackets
  and quotes. All three options start on and can be changed independently.
- <kbd>F1</kbd> opens local documentation for the function at the cursor, including
  namespace-qualified names. Closing help restores the draft and cursor.
  <kbd>F2</kbd> shows the effective shortcut cheatsheet.
- The object explorer stops at atomic vectors, including data-frame columns.
  Tables support sorting, filtering, column profiles and horizontal navigation;
  multidimensional arrays have labeled matrix slices. Full-name mode exposes
  long object names. Column headings and rows share display-cell positions.
- Numbered input prompts make `:recall NUMBER` predictable within a session.
  The native editor supports long wrapped lines, undo/redo and whole-draft clearing.
- `:open` edits local R scripts; `:import` imports pasted paths; `:models` compares
  fitted regressions. XLSX/XLSM worksheets are kept in a named list of data.tables.
- Messages, warnings and errors keep all their lines in one labeled card.
- `:attach`, `:install`, `:installgh`, `:source`, `:files` and `:edit` cover
  common package, file and function-editing tasks.
- `:shell`, or `:sh`, runs a system shell command directly, without wrapping
  it in an R string. Shell pipes, redirects and ordinary argument quotes work.
- The sidebar has WORKSPACE, PACKAGES and FILES modules. Each module receives
  visible space even when another list is long, with a distinct command hint bar.
- Documentation has bold headings, italics, styled links and highlighted R code.
  Search highlights every occurrence and can jump between individual matches.
- Drag to copy visible text anywhere in full-screen views. <kbd>Ctrl</kbd>+drag selects a
  rectangle. Right-click pastes into the active editor, palette or search field.
- Colored keyboard hints use the same spacing and appearance across editors,
  the palette, documentation, object browsing and file browsing.
- Initial theme selection follows the desktop's light or dark preference when
  it can be detected. Theme choices, editing options, AI provider and keyboard
  remappings are remembered. Option menus mark and focus the current choice;
  <kbd>Enter</kbd> applies it. Theme changes repaint the complete interface.
- Error explanations can use Mistral, ChatGPT, Claude and other web providers,
  or a custom URL template. Prompt generation is local and explicitly optional.

The renderer assembles buffered frames, updates changed rows and caches visible
transcript content. Terminal resizing keeps the editor, transcript and optional
session pane within the available space.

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
[build instructions](https://github.com/alekrutkowski/prismrepl/blob/main/docs/development.md#github-and-cran-development).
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
packages automatically. See [all supported formats](#import-files-directly)
and [credits](#licence-author-and-acknowledgments).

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

## Editing R expressions

Type R code normally. Strings, comments, raw strings, numbers, keywords,
operators and function calls have distinct syntax colors. <kbd>Enter</kbd> submits a
complete expression. If it is syntactically incomplete, <kbd>Enter</kbd> continues on a
new line. <kbd>Ctrl+J</kbd> always inserts a newline without submitting.

Multiline expressions remain one editable history entry. <kbd>Up</kbd> and <kbd>Down</kbd> move
through visually wrapped rows; at the edge of the buffer they recall history.
<kbd>Left</kbd>/<kbd>Right</kbd> and <kbd>Backspace</kbd> move or delete whole graphemes, including combining
marks. Wide characters count by terminal cells when placing the cursor.
Click in the input field to place the cursor precisely. Bracketed paste inserts
text without executing it; review pasted code before pressing <kbd>Enter</kbd>.

| Default shortcut                             | Action                                                    |
| -------------------------------------------- | --------------------------------------------------------- |
| <kbd>Enter</kbd>                             | Submit a complete expression or console command           |
| <kbd>Ctrl+J</kbd>                            | Insert a newline                                          |
| <kbd>Shift+Enter</kbd>                       | Additional newline shortcut when reported by the terminal |
| <kbd>Tab</kbd> / <kbd>Shift+Tab</kbd>        | Complete names / cycle candidates in the other direction  |
| <kbd>Ctrl+R</kbd>                            | Search whole history entries; repeat to cycle matches     |
| <kbd>Ctrl+P</kbd> / <kbd>Ctrl+N</kbd>        | Recall previous / next history entry                      |
| <kbd>Ctrl+Left</kbd> / <kbd>Ctrl+Right</kbd> | Move by word                                              |
| <kbd>Home</kbd> / <kbd>End</kbd>             | Move to the start / end of the logical line               |
| <kbd>Ctrl+A</kbd> / <kbd>Ctrl+E</kbd>        | Move to the beginning / end of the expression             |
| <kbd>Ctrl+K</kbd> / <kbd>Ctrl+U</kbd>        | Cut to line end / line start                              |
| <kbd>Ctrl+W</kbd> / <kbd>Alt+Y</kbd>         | Cut previous word / reinsert the last cut                 |
| <kbd>Alt+U</kbd>                             | Clear the entire draft (undo with Ctrl+Z)                 |
| <kbd>Alt+V</kbd> / <kbd>Ctrl+V</kbd>         | Insert clipboard text without submitting                  |
| <kbd>Ctrl+Z</kbd> / <kbd>Ctrl+Y</kbd>        | Undo / redo the current text buffer                       |
| <kbd>F4</kbd>                                | Reindent the current R buffer                             |
| <kbd>Ctrl+C</kbd>                            | Cancel pending input; during evaluation, interrupt R      |
| <kbd>Ctrl+D</kbd>                            | Exit on empty input; otherwise delete forward             |
| <kbd>Ctrl+Shift+M</kbd> or <kbd>Alt+M</kbd>  | Insert the selected pipe operator                         |
| <kbd>PageUp</kbd> / <kbd>PageDown</kbd>      | Scroll the transcript                                     |
| <kbd>Ctrl+L</kbd>                            | Request a full redraw                                     |
| <kbd>F1</kbd>                                | Open documentation for the function at the cursor         |
| <kbd>F2</kbd>                                | Open the effective shortcut cheatsheet                    |

Press <kbd>F2</kbd> in the main console to open the full shortcuts view immediately.
It lists the effective bindings, including your saved remappings. Scroll with
the arrow and paging keys, or press `/` to search shortcut names and descriptions.
<kbd>Escape</kbd> or `q` closes the view and restores your unfinished expression and
cursor position. Opening the cheatsheet does not submit the expression.

`:keys` shows the current bindings; choosing an action with <kbd>Enter</kbd> stages its
`:bind ACTION ` command for editing. The `max_paste` and `max_lines` settings
bound the entire editable expression, including typing, completion, recall and
paste. A rejected insertion preserves the previous buffer and explains why.

### Long input and clipboard

Both native layouts soft-wrap long logical lines, with a viewport that follows
the cursor. Up and Down move between visual rows; Home and End move to the
start and end of the logical line, and Ctrl+A/Ctrl+E go to the ends of the draft.
Wrapping never inserts line breaks into the source. There is no 4095-byte
per-line limit in the native editor. The existing default limits are 100,000
UTF-8 bytes and 2,000 logical lines per draft; raise them in `repl_config()`
when necessary. The native paste buffer grows only as needed and rejects
oversized bracketed pastes in full instead of accepting a partial command.

Use Alt+U to clear all logical lines, even with the cursor in the middle.
Ctrl+Z restores the cleared draft. Ctrl+U still cuts to the start of the
current logical line, and Ctrl+C cancels the draft entirely.

Alt+V (or Ctrl+V when the terminal forwards it) reads the system clipboard
and inserts the text without submitting. `:paste` stages a new draft for
approval. It works in basic mode too, bypassing the host's line reader for
the clipboard text. On Linux, clipboard reading requires a supported provider
(`wl-paste`, `xclip`, `xsel`) or Prism's internal copied selection; it is bounded
by the configured byte limit and an additional 8 MiB clipboard safety cap.
For WSL or a remote terminal without a clipboard provider, use native
bracketed paste when supported, or source a saved file. Unbracketed host paste
may send embedded newlines as Enter keystrokes; use explicit clipboard staging
when pasting several lines in an environment that does not distinguish paste
from typing. On Windows, some terminal or ConPTY input paths can strip
bracketed-paste delimiters before the native Windows input reader receives
them. Use Alt+V or `:im c` for reliable multiline clipboard imports in that
case. The basic host line reader itself is not replaced.


### Function help at the cursor

Move the cursor onto a function name and press <kbd>F1</kbd>. For example, type
`stats::lm(mpg ~ wt, data = mtcars)`, move onto `lm`, and press <kbd>F1</kbd> to read its
installed R documentation. Plain names, namespace-qualified names, backtick
names and documented operators are supported, even in incomplete or multiline
input. The right edge of a name also counts as being on that name. Text inside
comments and strings is ignored. Resolving a topic never runs the draft or
forces a workspace binding.

The rich documentation viewer keeps its search, highlighted matches and
scrolling controls. Press <kbd>Escape</kbd> or `q` to close it and resume exactly where
you were typing. The same shortcut works inside `:edit`. When no local topic is
available, a small editor hint explains the result and the draft remains intact.
Basic mode uses the host editor, so `:doc NAME` remains available there.

Both shortcuts can be saved with `:bind function_help F1` and `:bind help F2`.
Existing saved default F1-cheatsheet mappings migrate to this arrangement;
custom assignments are retained. `:keys` is always available to inspect or
change the effective mappings.

For idle-time argument hints (and how to disable them), see
[live function signatures](#live-function-signatures).
For shared undo limits and formatting behavior, see
[shared editing](#shared-editing).

### Matching pairs and rainbow colors

**Cursor pair highlighting, rainbow colors and automatic pairing all start
on.** They are independent. Cursor pair highlighting marks both ends of the
pair at the cursor with a contrasting background, bold text and an underline.
It works with rainbow colors switched off and follows the current theme,
including the plain white and black themes.

Move onto either end, or immediately after it, to highlight `()`, `[]`, `{}`,
single or double quotes, and backtick names. For a raw string such as
`r"--(literal text)--"`, the whole opening `r"--(` and closing `)--"` are
highlighted together. The bracket forms `r"[text]"` and `r"{text}"` work too.
Comments, escaped quotes and literal brackets inside strings do not create
false pairs. An unfinished delimiter has no matching highlight. For a pair
spanning several rows, each endpoint is highlighted when it is visible.
The editor caches pair positions while the text is unchanged, so moving the
cursor does not rescan the whole expression.

Rainbow colors identify nesting levels of `()`, `[]` and `{}`, including the
brackets in `[[...]]`. Matching single quotes, double quotes, backticks and raw
string wrappers share a color. String contents and comments retain their own
syntax styling; punctuation inside them does not become R structure. Colors
come from the current theme and disappear when color output is disabled.

When you type `(` in ordinary R code, Prism inserts `)` and leaves the cursor
between them. Brackets, braces and quotes work the same way. Typing an
automatically inserted closer steps over it, and <kbd>Backspace</kbd> between an empty
generated pair removes both characters. Pairing respects escapes, comments and
literal string contents. It avoids inserting a pair in the middle of a name
or directly before an existing word. Console commands and their paths remain
literal, as do pasted text, completion candidates and recalled history.

```text
:match off
:ma on
:rainbow off
:ra on
:autopair off
:au toggle
```

Use `:match`, `:rainbow` or `:autopair` without arguments to choose `on`, `off` or
`toggle`. The current setting is marked and focused; <kbd>Enter</kbd> applies and saves
the choice for future sessions. <kbd>Escape</kbd> or `q` cancels without changing it.
Changes repaint the editor immediately; rainbow changes also recolor visible
R source in the transcript. These features apply to the
native inline and full-screen editors, including `:edit`; basic mode uses the
host R console's editor.

**<kbd>Enter</kbd> still submits syntactically complete visible code**, even when the
cursor is between a generated pair. Use <kbd>Ctrl+J</kbd> to add a newline while building
a multiline call or function. In the separate function editor, <kbd>Enter</kbd> always
inserts a newline and <kbd>Ctrl+S</kbd> validates and saves.

### Completion

<kbd>Tab</kbd> completes visible R names, function arguments, safe `$` members and file
paths inside quoted R strings. Namespace completion uses already-loaded
namespaces and does not load packages just to inspect them. Promises and active
bindings are not evaluated for completion.

Colon commands have their own completion: command names and aliases, installed
package names for `:attach` and `:docs`, CRAN names or local archive paths for `:install`, theme names,
AI provider names for `:ai`, settings values such as `on`, `off` and `toggle`,
and unquoted paths for `:source`, `:cd` and `:files`. For `:install`, use an
explicit path such as `./`, `~/`, or `C:\` to switch Tab from repository
name completion to local package archives.
<kbd>Tab</kbd> inserts a shared prefix or a candidate; further <kbd>Tab</kbd> presses cycle candidates.

### History, including console commands

Each input prompt shows its session-local history number in square brackets:

```text
[1] r> x <- 41
[2] r> x + 1
[1] 42
[3] r> result <- sum(
    +    1, 2, 3
    +  )
[4] r> :recall 2
[5] r> x + 1
```

`:recall 2` stages the complete source of submission 2 for editing; press
Enter to run it. `:history` shows the same numbers, and `:history theme`
filters the list without renumbering. Numbers are assigned to complete
submitted expressions (including console commands and errors), not to
individual logical or wrapped rows. Empty and cancelled drafts do not consume
a number. The displayed prefix is never included in the R expression.

Numbered recall retains the most recent `history_limit` submissions, including
repeated commands. Numbers never change or identify a different expression
within a session; an expired number reports an error. Repeating an expression
gets a new number. Arrow-key navigation, Ctrl+R search and persisted history
retain their existing deduplication behavior. On restart, restored history is
numbered from 1, and new submissions continue after it.

History is kept in memory by default. Opt into a file if you want it across R
sessions:

```r
prismrepl::repl(config = prismrepl::repl_config(
  history_file = file.path(tools::R_user_dir("prismrepl", "data"), "history.rds"),
  history_limit = 2000L
))
```

The saved file preserves complete UTF-8 expressions and merges sessions under
a short write lock. Remember that submitted code and commands can contain
sensitive values; choose a history path accordingly.

## Command palette and short aliases

Enter `:help` or `:h`. Start typing immediately: the search checks command
names, aliases, groups and descriptions. With multiple words, all words must
match somewhere in that combined text. For example, `workspace function`
finds function editing without requiring you to remember `:edit`.

Use arrows or <kbd>PageUp</kbd>/<kbd>PageDown</kbd> to choose a result. Press <kbd>Enter</kbd> or click it to
close the palette and put its command in the main input field. Commands needing
arguments include a trailing space, ready for typing. Supply or adjust the
arguments and press <kbd>Enter</kbd> to approve execution. <kbd>Escape</kbd> closes the palette
without staging anything. <kbd>Ctrl+U</kbd> clears the query. **<kbd>Tab</kbd> switches between
logical groups and alphabetical order**, while retaining the selected command
when possible. You can start with a filter, for example `:h package`.

The table below lists all 45 built-in commands. It uses
the default `:` prefix; substitute any supported prefix, such as `/help`. Aliases
mean exactly the same thing as their full command names; collisions use two letters.

| Command                                      | Alias | Group              | Purpose                                                                                                                         |
| -------------------------------------------- | ----- | ------------------ | ------------------------------------------------------------------------------------------------------------------------------- |
| `:help [TEXT]`                               | `:h`  | Discover           | Search commands and descriptions; choose one to place it in the input for approval.                                             |
| `:keys`                                      | `:k`  | Discover           | Browse shortcuts; <kbd>Enter</kbd> places the selected :bind command in the input.                                              |
| `:commands [TEXT]`                           | `:co` | Discover           | Browse your saved custom R-function commands; choose one to place it in the input.                                              |
| `:doc TOPIC [PACKAGE]`                       | `:d`  | Discover           | Read styled function documentation; also ?mean or ?stats::lm.                                                                   |
| `:docs PACKAGE`                              | `:ds` | Discover           | Browse an installed package's documentation index.                                                                              |
| `:objects [TEXT]`                            | `:o`  | Workspace          | Explore workspace bindings, optionally filtering their names.                                                                   |
| `:view NAME`                                 | `:v`  | Workspace          | Inspect an object's structure, values, attributes and slots.                                                                    |
| `:edit NAME`                                 | `:ed` | Workspace          | Edit a function in a small editor; validate and save explicitly with <kbd>Ctrl+S</kbd>.                                         |
| `:open PATH`                                 | `:op` | Files              | Open or create an R script for editing.                                                                                         |
| `:models NAME [NAME ...]`                    | `:mo` | Workspace          | Inspect and compare regression models.                                                                                          |
| `:rm [NAME ...]`                             | `:r`  | Workspace          | Remove named objects, or select a batch interactively.                                                                          |
| `:packages`                                  | `:p`  | Packages           | List attached packages and loaded namespaces.                                                                                   |
| `:attach PACKAGE ...`                        | `:a`  | Packages           | Attach installed packages in order with library(); stop at the first error. <kbd>Tab</kbd> completes each package name.         |
| `:detach [PACKAGE ...]`                      | `:de` | Packages           | Detach named packages, or select a batch; retain namespaces.                                                                    |
| `:install PACKAGE ... \| ARCHIVE \| refresh` | `:i`  | Packages           | Install repository packages or one local archive. Tab completes names or paths; `refresh` (or `:i r`) refreshes the CRAN index. |
| `:installgh USER/REPO`                       | `:ig` | Packages           | Install a GitHub package with remotes::install_github(); no quotes needed.                                                      |
| `:files [PATH]`                              | `:f`  | Files              | Browse directories and preview text files; stage a source command for an R script.                                              |
| `:import [PATH ... \| clipboard]`            | `:im` | Files              | Import paths on one or several lines; without paths, open a paste-ready draft; `clipboard` (or `:im c`) stages clipboard paths. |
| `:paste`                                     | `:pa` | History and errors | Stage complete clipboard text for review.                                                                                       |
| `:source PATH`                               | `:so` | Files              | Run an R script in this workspace. Unquoted path spaces and single backslashes are preserved.                                   |
| `:cd [PATH]`                                 | `:c`  | Files              | Change working directory; with no path, show the current directory like :pwd.                                                   |
| `:pwd`                                       | `:pw` | Files              | Show the current working directory.                                                                                             |
| `:git`                                       | `:g`  | Files              | Show tracked-file Git status for the current directory.                                                                         |
| `:shell COMMAND`                             | `:sh` | Files              | Run a system shell command without R-string quoting; preserve shell quotes, pipes and redirects.                                |
| `:history [TEXT]`                            | `:hi` | History and errors | Browse submitted R expressions and console commands; optionally filter literal text.                                            |
| `:recall NUMBER`                             | `:re` | History and errors | Place a numbered history entry in the input for editing and approval.                                                           |
| `:trace`                                     | `:tr` | History and errors | Show the most recent error's captured call trace.                                                                               |
| `:explain [copy] [minimal]`                  | `:e`  | History and errors | Show an AI explanation link, or copy its prompt; minimal omits source and call trace.                                           |
| `:theme [NAME\|auto]`                        | `:t`  | Appearance         | Choose a theme or desktop appearance; <kbd>Enter</kbd> applies, saves, and repaints.                                            |
| `:ui [fullscreen\|inline]`                   | `:ui` | Appearance         | Choose the full-screen interface or inline editing; <kbd>Enter</kbd> applies for this session.                                  |
| `:sidebar [on\|off]`                         | `:si` | Appearance         | Choose whether the WORKSPACE, PACKAGES and FILES pane is shown in this session.                                                 |
| `:status [FIELD ...]`                        | `:s`  | Appearance         | Select status fields with <kbd>Space</kbd>, then <kbd>Enter</kbd>; explicit fields or none are also accepted.                   |
| `:clear`                                     | `:cl` | Appearance         | Clear the retained transcript or terminal display.                                                                              |
| `:prefix [CHARACTER]`                        | `:pr` | Preferences        | Choose and save the preferred command prefix used by menus, hints and staged commands.                                          |
| `:pipe [\|> \| %>%]`                         | `:pi` | Preferences        | Choose with <kbd>Enter</kbd> and remember the operator inserted by the pipe shortcut.                                           |
| `:bind [ACTION [KEY ...]]`                   | `:b`  | Preferences        | Choose an action to stage its remapping command; explicit keys save it, and reset restores defaults.                            |
| `:unbind [ACTION]`                           | `:u`  | Preferences        | Choose an action with <kbd>Enter</kbd> to disable its shortcuts and save the preference.                                        |
| `:mouse [on\|off]`                           | `:m`  | Preferences        | Choose and remember mouse clicks, dragging, copying, pasting and scrolling.                                                     |
| `:match [on\|off\|toggle]`                   | `:ma` | Preferences        | Highlight the matching bracket or quote pair at the cursor; save the choice.                                                    |
| `:rainbow [on\|off\|toggle]`                 | `:ra` | Preferences        | Choose and remember matching-parenthesis, bracket, brace and quote colors.                                                      |
| `:autopair [on\|off\|toggle]`                | `:au` | Preferences        | Choose and remember automatic matching delimiters and generated-closer skipping.                                                |
| `:ai [PROVIDER\|custom URL]`                 | `:ai` | Preferences        | Choose and save the error-explanation provider with <kbd>Enter</kbd>; Custom can stage a URL for editing.                       |
| `:settings [reset]`                          | `:se` | Preferences        | Choose a preference to edit; URL setup and reset commands are placed in the input for approval.                                 |
| `:doctor`                                    | `:dr` | Session            | Show terminal, color, clipboard and platform diagnostics.                                                                       |
| `:quit`                                      | `:q`  | Session            | Return to the ordinary R prompt without quitting R.                                                                             |

Use `prismrepl::repl_commands(details = TRUE)` for the same registry from R.
For commands taking several names, separate names with spaces; quote names
that contain spaces. File commands treat the entire remainder as one path.

### Choose a command prefix

The default command prefix is `:`. To make slash your preferred prefix, submit:

```text
:prefix /
```

The choice is saved with your other preferences. Menus, sidebar hints, footer
hints and commands placed in the input now use slash. For example:

```text
/help
/objects
/theme white
/commands
```

Use `:prefix` or `/prefix` without an argument to open the prefix menu. Move
with <kbd>Up</kbd>/<kbd>Down</kbd>, then press <kbd>Enter</kbd> to apply and save
the focused choice. <kbd>Escape</kbd> cancels. `:pr` is the short alias.
You can also supply a readable name instead of the character:

| Character | Name        | Example for choosing it |
| --------- | ----------- | ----------------------- |
| `:`       | `colon`     | `/prefix colon`         |
| `/`       | `slash`     | `:prefix slash`         |
| `;`       | `semicolon` | `/prefix semicolon`     |
| `,`       | `comma`     | `/prefix comma`         |
| `@`       | `at`        | `/prefix at`            |
| `$`       | `dollar`    | `/prefix dollar`        |

All six prefixes remain accepted in every session, so existing history entries
keep working when you change your preference. For example, `:help`, `/help`
and `;help` open the same palette. The saved choice controls the form used in
Prism's interface. The retained welcome hint and the AI copy-prompt hint
use the current prefix when redrawn. Earlier submitted commands and ordinary
R output retain their original spelling. Completion keeps the prefix you actually typed: <kbd>Tab</kbd>
after `/he` completes `/help` even if your preferred prefix is colon.

These characters cannot begin a standalone R expression. Other starts are
rejected as settings, including letters, digits, `.`, quotes, `#`, `+`, `-`,
`!`, `~`, `?`, and the backslash used by R's anonymous-function shorthand.
R's [operator syntax](https://stat.ethz.ch/R-manual/R-devel/library/base/html/Syntax.html)
and [expression grammar](https://cran.r-project.org/doc/manuals/r-release/R-lang.html#Infix-and-prefix-operators)
describe the distinction between unary and binary operators.

A command is recognized only at the first non-whitespace character of the
whole input. Ordinary R code keeps its meaning, including `x / 2`, `x$column`,
`object@slot`, `+x`, `!x`, `~x`, `?mean`, comments, quoted strings and multiline
expressions. In viewers and menus, <kbd>/</kbd> still starts the local search
or filter; command prefixes apply to the main console input.

Custom commands and aliases automatically work with every supported prefix.
A command registered as `greet` can be called as `/greet Ada Lovelace`, with
the same argument rules, history and condition display. Its saved definition
does not need to be registered again.

You can inspect the choices or save a default directly from R:

```r
prismrepl::repl_command_prefixes()
prismrepl::repl_settings(command_prefix = "/")
```

An explicit `repl_config(command_prefix = "/")` overrides the saved preference
for that session. `persist = FALSE` keeps console changes temporary, and
`settings_file = NULL` disables preference-file access. Use `/prefix colon`
to return to the default appearance; `:settings reset` also restores colon.

### Selecting command options

Run an option command without its value, such as `:ai` or `:pipe`, to open
its menu. Single-setting menus mark the current choice with `(current)` and
focus it initially. <kbd>Up</kbd>/<kbd>Down</kbd> or a mouse click moves the focus; **<kbd>Enter</kbd> accepts
the focused entry**. Moving or clicking alone leaves the setting unchanged.
The footer shows effective navigation keys when you have remapped them.

Press `/` to search names and descriptions. While the search field is active,
<kbd>Enter</kbd> finishes the search; press <kbd>Enter</kbd> again to accept the focused entry.
<kbd>Escape</kbd> first cancels an active search. Outside search, <kbd>Escape</kbd> or `q` closes
the menu without applying a choice.

| Menu command                      | What accepting an entry does                                                                                                   | Persistence                        |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------- |
| `:theme`                          | Applies the theme and repaints; the last entry, `auto`, reads desktop appearance again.                                        | Saved when persistence is enabled  |
| `:ai`                             | Applies a provider; Custom uses its saved URL or stages `:ai custom ` for a new template.                                      | Saved after a complete choice      |
| `:prefix`, `:pipe`, `:mouse`      | Applies the preferred command prefix, pipe operator or mouse on/off setting.                                                   | Saved when persistence is enabled  |
| `:match`, `:rainbow`, `:autopair` | Applies on, off or toggle to the selected editing preference.                                                                  | Saved when persistence is enabled  |
| `:ui`, `:sidebar`                 | Applies the console layout or shows/hides the session pane.                                                                    | Current session only               |
| `:status`                         | <kbd>Space</kbd> toggles one field, `a` selects/clears all, and <kbd>Enter</kbd> applies the batch; selecting none is allowed. | Current session only               |
| `:bind`, `:bind ACTION`, `:keys`  | Stages `:bind ACTION ` so you can type a key and submit it; the reset entry stages `:bind reset`.                              | Saved after submitting the command |
| `:unbind`                         | Disables the selected action's shortcuts immediately.                                                                          | Saved when persistence is enabled  |
| `:settings`                       | Opens a setting's menu, stages custom-URL/reset commands, or displays saving/file information.                                 | Follows the selected setting       |

For a binding, type the shortcut after the staged command, for example
`:bind newline F4`, then press <kbd>Enter</kbd> to apply it. The `:bind ACTION` form
opens just that action's entry. In `:settings`, Custom AI URL stages the saved
template for editing, or an empty `:ai custom ` prefix; Reset preferences
stages `:settings reset` for explicit submission. Save changes and Preferences
file are informational rows.

In a plain interactive console, single-choice menus accept a number and
`0` cancels. The `:status` menu lets you toggle fields by number and choose
**Apply selection** when finished; `0` cancels the whole batch. Noninteractive
calls print the options without waiting for input or changing settings.

## Packages and files

### Attach, install and detach packages

```text
:attach data.table ggplot2 tidyr
:a data.table ggplot2 tidyr
:install data.table cli utf8
:install ./my package_1.0.tar.gz
:installgh r-lib/cli
:packages
:detach data.table ggplot2 tidyr
:de data.table ggplot2 tidyr
```

Both `:attach` and `:detach` accept several package names separated by spaces.
Their short aliases are `:a` and `:de`. <kbd>Tab</kbd> completes the current package name
at every position in the list.

`:attach xxx yyy` calls `library(..., character.only = TRUE)` for each unique
package in the order entered. A single name still works. Attachment stops at
the first error, with earlier successful attachments retained, just like
sequential `library()` calls. It does not install missing packages. Completion
uses installed names without reading the full installed-package metadata table.
`:install xx yy zz` calls `install.packages(c("xx", "yy", "zz"))`,
with your configured repositories. An unset CRAN mirror uses
`https://cloud.r-project.org`, avoiding an unexpected mirror menu.

You can also install **one local package archive** directly, without R-string
quoting. The complete remainder is treated as the path, including internal
spaces, apostrophes and single Windows backslashes. Matching outer quotes are
optional:

```text
:install C:\Users\Alek\Downloads\autopar_0.2.2.tar.gz
:i "C:\Users\Alek\My Downloads\autopar_0.2.2.tar.gz"
:install ./my package_1.0.tar.gz
:install ~/Downloads/my_package_1.0.tar.gz
```

A `.tar.gz` uses `utils::install.packages(..., repos = NULL, type = "source")`.
R's installer handles source archives and compatible Unix binary tarballs.
Windows `.zip` and native macOS `.tgz` binary packages select `type = "binary"`
on their supported platform; incompatible archive types receive a clear error.
R remains responsible for checking package contents, installed dependencies,
architecture and compiler requirements. Install dependencies separately if
needed: a local archive installation does not resolve them from CRAN.
A bare filename ending in `.tar.gz`, `.zip` or `.tgz` is also treated as an
archive. A nonexistent file is reported before invoking the installer.

Install multiple repository package names as before; for local files, submit
one archive per command. Use `./`, `~/`, a directory path or an opening quote
for filesystem Tab completion. The path completion lists directories and
supported package archive extensions, without contacting the CRAN index.


On the first <kbd>Tab</kbd> after `:install`, Prism starts a background R process to obtain
the CRAN package names using R's `available.packages()`. The editor remains
responsive and explains that the index is being prepared. Press <kbd>Tab</kbd> again
shortly. The plain-text name cache is reused across sessions and refreshed after
24 hours; cached names remain usable while it refreshes. `:install refresh`
(or `:i r`) retries or explicitly refreshes the index. The former
`:install --refresh` spelling still works. Subcommands are recognized only as
standalone, unquoted arguments: use `:install "refresh"` to install a package
with that literal name. No download happens merely from
loading the package or constructing a configuration. Completion lists CRAN names;
R's installer still decides compatibility, dependencies and binary availability.

The background index worker is managed by `processx`. Its temporary files are
removed after it finishes or is cancelled, and an outstanding worker is stopped
when the REPL closes or its namespace unloads. Changing repositories cancels the
old job before starting another; an old result cannot replace the current cache.
Cancellation and ordinary refresh errors leave the previous valid cache available.

`:installgh user/repo` calls `remotes::install_github("user/repo")`; quotes are
optional. The usual `user/repo/subdir` and `user/repo@ref` forms also work.
Install the optional `remotes` package first with `:install remotes` if needed.
Installer prompts retain their usual behavior. During package installation the
full-screen display is temporarily suspended, so compiler output and interactive
questions use the ordinary terminal. Prism resumes when the installer returns;
the detailed installation output remains in terminal scrollback.

`:packages` distinguishes attached packages from loaded namespaces. Detaching
removes the named packages from the search path while retaining their
namespaces. Packages already detached are reported without failing the batch.
Use `:detach` without names for a batch selector. Core packages are protected.
<kbd>Space</kbd> selects rows, `a` selects all/none, <kbd>Enter</kbd> accepts, and a confirmation is
requested unless you explicitly disabled confirmations. `:rm` uses the same
pattern for deleting workspace bindings.

### Your own persistent commands

You can turn an R function into a named console command with
`repl_add_command()`. The definition is saved by default and is available in
later Prism sessions. Run the registration as ordinary R code, either inside
Prism or before opening it:

```r
prismrepl::repl_add_command(
  "where", function() getwd(),
  description = "Show my current working directory"
)

prismrepl::repl_add_command(
  "greet", function(name) paste("Hello,", name),
  description = "Greet a person by name", alias = "gr"
)

prismrepl::repl_add_command(
  "compare", function(left, right) paste(left, "versus", right),
  description = "Put two labels beside each other"
)

prismrepl::repl_add_command(
  "join", function(...) paste(c(...), collapse = " | "),
  description = "Join any number of labels"
)
```

You can then submit:

```text
:where
:greet Ada Lovelace
:gr Ada  Lovelace
:compare "North region" "South region"
:join first "second item" third
```

Every supplied argument reaches the function as a **single character string**.
For example, `123`, `TRUE`, `NA`, `x=y` and `$HOME` remain those literal strings.
The command parser does not turn them into numbers, logical values, missing
values, named arguments or environment-variable substitutions. Convert an
argument inside your function when you need another type.

| Function signature      | Argument handling                                                       |
| ----------------------- | ----------------------------------------------------------------------- |
| `function()`            | No arguments; submit the command name alone.                            |
| `function(text)`        | The entire remaining text is one string; internal spaces are preserved. |
| `function(left, right)` | Whitespace separates arguments; quote an argument containing spaces.    |
| `function(...)`         | Zero or more whitespace-separated or quoted strings.                    |
| `function(first, ...)`  | The first string fills `first`; additional strings enter `...`.         |

The whole-remainder rule applies only to a function with exactly one formal
argument that is not `...`. Thus `:greet Ada  Lovelace` retains the two spaces
between the names. You can also surround that entire argument with a matching
pair of quotes. Only that complete outer wrapper is removed; quotes within
otherwise unquoted text remain literal. For commands with several arguments,
single quotes, double quotes or backticks group a string containing spaces.
Place the opening quote at the start of an argument, and separate the next
argument with whitespace after the closing quote. Apostrophes inside bare
words, such as `don't`, remain literal.

Backslashes remain literal, so Windows paths do not need R-string escaping,
including a quoted directory path ending in a backslash. There are no
backslash escape sequences. To include a quotation mark inside a grouped
argument, choose another quote style, for example `'She said "hello"'`.
Unclosed quotes are reported before the command runs.

An explicit `""` or `''` supplies an empty string. With no argument text, no
argument is supplied, allowing an R default such as `function(name = "world")`
to take effect. Normal R argument matching handles required and excess
arguments. Arguments are positional; formal parameters after `...` should
have defaults if they are needed by the function.

Custom names and optional aliases appear in <kbd>Tab</kbd> completion and the searchable
`:help` palette. Descriptions are searchable too. Use `:commands` or `:co` to
browse only your custom commands. Choosing an entry stages it in the input;
you can supply arguments and press <kbd>Enter</kbd> to run it. Custom commands enter
history and use the same object previews, labeled messages, warning blocks,
errors and tracebacks as ordinary R expressions.

#### Review, replace or remove definitions

```r
prismrepl::repl_custom_commands()

prismrepl::repl_add_command(
  "greet", function(name) paste("Welcome,", name),
  description = "Welcome a person", alias = "gr", replace = TRUE
)

prismrepl::repl_remove_command("greet")
```

Replacement is explicit. A custom name or alias cannot take over a built-in
command, a built-in alias, or another custom command's name or alias. Names
start with a letter and can contain letters, digits, underscores and hyphens;
matching is case-insensitive.

If a saved name or alias conflicts with a built-in introduced by an upgrade,
the console explains which name is unavailable and keeps other commands usable.
The saved definition remains visible in `repl_custom_commands()` and can be
removed with `repl_remove_command()`. A conflicting alias does not disable its
otherwise valid full command name. Reading the registry never rewrites it.

#### Persistence and function environments

Definitions are saved in a separate `commands.rds` registry. Check its path
with `repl_commands_file()`. It normally sits beside the selected preferences
file. Registration and removal write the registry; merely opening the console,
listing commands or completing a name does not execute the command body.

Ordinary R closures retain their captured local values. For example, this
command retains its prefix when you start another R session:

```r
greeting <- local({
  prefix <- "Welcome to the project,"
  function(name) paste(prefix, name)
})
prismrepl::repl_add_command("project-greet", greeting)
```

References to objects in `.GlobalEnv` continue to mean objects in the current
R session. The registry does not save your entire workspace. Recreate those
objects after restarting R, or capture the constants you need in a small local
environment as above. Prefer explicit package calls, such as
`utils::head()` or `data.table::fread()`, inside reusable commands. Open
connections and other operating-system resources need to be reopened in the
new session. The registry is limited to 16 MiB, including captured data; keep
large datasets outside command definitions. Changes to a captured environment
while a command runs are retained for this R process, and are saved again only
if you re-register the function.

For a separate registry, pass the same path when defining commands and when
configuring the console:

```r
path <- file.path(tempdir(), "project-commands.rds")
prismrepl::repl_add_command("where", function() getwd(), file = path)
cfg <- prismrepl::repl_config(commands_file = path)
# In an interactive R session:
# prismrepl::repl(config = cfg)
```

Use a persistent path instead of `tempdir()` when you want to retain that
registry. A relative `commands_file` path is resolved when the configuration
is created, so `:cd` keeps using that registry. `PRISMREPL_COMMANDS_FILE` can
select the default path. Using
`file = NULL` for registration and `commands_file = NULL` in the configuration
selects an in-memory registry for the current R session.

Set `external = TRUE` when registering a function that needs ordinary terminal
input or output, for example an interactive external program. Prism temporarily
leaves its full-screen interface for that command. Press <kbd>Enter</kbd> or <kbd>Ctrl+C</kbd> at the
return prompt to restore the interface afterward.

### Directory navigation, previews and sourcing

```text
:pwd
:cd
:cd C:\Users\Alek\My R project
:files
:source my/path/folder with spaces/my file.R
:source C:\Users\Alek\My R project\analysis.R
```

`:cd` without an argument is equivalent to `:pwd`. With an argument it changes
the working directory. For `:cd`, `:files` and `:source`, the whole remainder
of the line is a single path. **Internal spaces and single backslashes are
preserved**; they are not parsed as R string escapes. Matching surrounding
single quotes, double quotes or backticks are also accepted. Both `/` and `\`
work as path separators on Windows; the path must exist on the current OS.

`:source PATH` runs the script in the REPL's evaluation environment, matching
ordinary `source()` in the global workspace when using the default `repl()`.
Syntactically valid assignments made before a runtime error remain, as they do
with R's own `source()`. Selecting a script in a browser never runs it by itself.

`:files [PATH]` opens a small file explorer. <kbd>Enter</kbd> or double-click opens a folder
or a read-only text preview. <kbd>Backspace</kbd> returns to the parent folder, `/` filters
names, and <kbd>Escape</kbd> returns from a preview or closes the browser. `c` stages
`:cd` for the displayed directory. `s` stages `:source` for the selected R
script. Return to the prompt, review that command and press <kbd>Enter</kbd> to run it.
Large text previews and directory listings are bounded; binary files are
identified without trying to display them as text. R script previews use
syntax highlighting. Browsing does not modify files.

Text recognition uses the contents, including their encoding, rather than a
filename-extension whitelist. UTF-8 text, UTF-16 and UTF-32 with byte-order
markers, and strongly recognizable UTF-16 text without a marker are supported.
This includes Windows `.ini` and `.log` files containing Unicode text. CRLF
line endings are displayed normally. Ambiguous binary contents remain blocked,
and malformed text receives a decoding notice. A byte limit preserves complete
characters at the cutoff; the original file is never converted or rewritten.

### System shell commands

Use `:shell COMMAND`, or its short alias `:sh`, to run a command directly:

```text
:shell git status
:sh git status --short > changes.txt
```

There is no outer R string to quote or escape. Everything after the command
name is passed to the shell as command text, preserving internal spaces,
quotes, backslashes, variable references, pipes and redirection. Individual
arguments still use the shell's usual quoting rules. For example, Windows
paths containing spaces use ordinary double quotes and single backslashes:

```text
:sh type "C:\Users\Alek\My R project\notes.txt"
```

The same Prism command works across operating systems, while the commands
available inside the shell follow that system's conventions:

| Task                        | Windows default shell | Linux or WSL2 shell |
| --------------------------- | --------------------- | ------------------- |
| List names in this folder   | `:sh dir /b`          | `:sh ls`            |
| Show a detailed folder list | `:sh dir`             | `:sh ls -lah`       |

On Linux and other Unix-like systems, Prism uses R's `system()` to run the
command through the system shell, normally `/bin/sh`. On Windows it uses
R's `system2()` to invoke the Windows command processor selected by `COMSPEC`,
falling back to `cmd.exe`. This uses Windows command-processor syntax
independently of `R_SHELL` or the Windows Terminal profile used to start R.
To use PowerShell explicitly, for example, enter
`:sh powershell -NoProfile -Command Get-Date`. R describes the platform
differences in its
[`system()` documentation](https://stat.ethz.ch/R-manual/R-devel/library/base/html/system.html).

The child process inherits R's current directory and environment. A `cd` or
environment assignment inside that child does not persist in R; use Prism's
`:cd` to change the REPL's directory. Prism waits for the command to finish,
displays a nonzero exit status clearly, and retains the status in `.Last.value`
when the evaluation workspace permits that assignment.

In full-screen mode, Prism temporarily restores the ordinary terminal so the
command's output and interactive input work normally. After completion, press
<kbd>Enter</kbd> to return to Prism; <kbd>Ctrl+C</kbd> also returns. The full output remains in
terminal scrollback. Inline and basic modes return directly without that pause.

Shell commands share the ordinary command history and can be recalled and
edited. The searchable palette stages `:shell ` for your approval, and <kbd>Tab</kbd>
completes the Prism command name. Shell command names and arguments are handled
by the shell when you execute them.

## Import local data files

`:im` opens a paste-ready import draft; `:im c` stages paths from the clipboard.
Use the [import reference](#import-files-directly) for the complete
format/reader table, multi-line path syntax, naming rules, Excel worksheet
behavior, dependency installation and safety limits.

## Structural object explorer

`:objects` starts at the workspace. `:objects model` filters its names, while
`:view model` starts at one exact ordinary binding. The breadcrumb shows your
current location. Each row has a name, type/class, shape or length, optional
size, and short value preview. In smaller windows, each object's details stay
together on wrapped rows rather than separating names from descriptions.

<kbd>Enter</kbd>, Right, or a double-click opens a child. Left or <kbd>Backspace</kbd> returns to its
parent. <kbd>Tab</kbd> cycles through **Children**, **Preview**, and **Attributes**. `/`
filters names in Children and Attributes, and values in Preview. `[` and `]`
change batches, and `s` toggles approximate sizes in structural views.
<kbd>F2</kbd> explains the explorer keys. Large containers are inspected in bounded
batches; size measurements are cached for visible records.

In Children and Attributes, press `n` to switch to full-name mode. All
names in the current batch retain their complete text. Use `h` and `l` to
pan horizontally and `H` and `L` to jump to the beginning and far right of
the batch. Up/Down, filtering, and opening a child still work normally.
Press `n` again to restore the compact detail table. Unicode names are
measured in display cells, and the original objects are unchanged. In the
Preview tab, `h`/`l` still navigate data columns instead.

For sorting, first-column filters and profiles, see
[table exploration](#table-exploration). To compare fitted
regressions, see [regression models](#regression-models).

### Filtering preview values

Open a data frame with `:view iris`, press <kbd>Tab</kbd> to select **Preview**, then press
`/`. The **Filter values:** field appears. Type `virginica` to keep rows with
that text in any column. Matching is literal and case-insensitive, including
Unicode text. The filter searches beyond the current preview batch, and it can
match a column that is not currently visible in a narrow terminal. Original row
numbers and row names are retained so you can locate results in the source.

Press <kbd>Enter</kbd> to keep the filter. Press <kbd>Escape</kbd> while editing to restore
the previous filter and scroll position. <kbd>Ctrl+U</kbd> clears the query, and
<kbd>Backspace</kbd> removes one Unicode character. Pasting into Preview starts or edits
the value filter; it never changes the object. A clear no-match message appears
when nothing qualifies. `[` and `]` page through matching rows, and resizing
keeps the filter active.

Atomic-vector and matrix previews support value filtering too. The explorer
caches the latest matching indices so ordinary redraws do not rescan the
object. Extending a query can narrow the previous matches, and formatting uses
bounded chunks. The first search of a very large object still needs to inspect
its relevant values and can take longer than a redraw.

Filters match safe value text before terminal-width clipping: full character
values, factor labels, Date values and formatted numbers. Higher-dimensional
arrays search the currently selected matrix slice, with row identifiers local
to that slice. List-column and list-array cells use their short preview
summaries; open a nested child to inspect its values in detail.
Function, environment and S4 Preview filters search their bounded explanatory
text. They do not evaluate bindings or call custom printing methods.

### Multidimensional arrays

Assign `cube <- datasets::Titanic`, then run `:view cube` to open the
four-dimensional contingency table as a matrix slice, with the first dimension
on rows and the second on columns. The heading gives
the position, extent and available name of each remaining dimension, for
example `Slice: *d3 1/2 Age (Child) | d4 1/2 Survived (No)`. The asterisk marks
which dimension the slice keys control. The original `dimnames` provide the
row, column and slice labels.

| Key       | Action                                                       |
| --------- | ------------------------------------------------------------ |
| `,` / `.` | Previous / next position in the selected dimension           |
| `d` / `D` | Select the next / previous dimension beyond rows and columns |
| `<` / `>` | Jump to the first / last position in the selected dimension  |
| `h` / `l` | Pan the columns                                              |
| `[` / `]` | Previous / next row batch                                    |
| `s` / `S` | Sort by the first visible column                             |
| `/` / `f` | Filter across all columns / the first visible column         |
| `m`       | Toggle column profiles                                       |

Sorting, filtering and profiles use the current slice only. Moving to a
new slice retains the filter and sorting choices but invalidates their results
and returns to the first row batch. Arrays of any rank of three or more are
supported, including ordinary list arrays with safe cell summaries. List-array
cells remain accessible in Children. One-dimensional arrays use a named vector
preview; two-dimensional arrays use the ordinary matrix viewer. Zero-sized
dimensions display empty rows or columns, or an explicit no-slices message.
In a basic console, `:view` shows the first slice without interactive navigation.
The ordinary bounded `preview_object()` output also shows the first slice of a
multidimensional array, including its shape and coordinates.

Slice navigation uses R's column-major storage offsets, without extracting or
copying entire planes on each move. Only the displayed rows and columns are
formatted. Sorting and filtering can still be expensive for a large slice;
large searches remain deferred until Enter. No array values are modified.

### Navigating object structure

Lists, data frames, environments, S4 slots, function formals, bodies and
closure environments can be inspected structurally. **Atomic vectors are
leaves**, including numeric, character and logical columns, factors and Dates.
Opening a data-frame column shows its values directly; <kbd>Enter</kbd> or Right does
not create an element child or another `[[1]]` breadcrumb. Long atomic-vector
previews use bounded `[` / `]` batches, with Home/End and continued <kbd>Up</kbd>/<kbd>Down</kbd>
navigation. Matrices and arrays also open as value previews, with multidimensional
arrays shown slice by slice. Attributes stay available through their tab.
List arrays retain structural children. List columns retain structural navigation into
their list elements; any atomic value reached there is again a leaf.

The explorer does not call arbitrary custom print, format, subset or str
methods. It labels unforced promises and active bindings and does not execute
them. This avoids running user code merely because a pane becomes visible.
Object sizes are approximate. They can cost time to compute for large objects,
so leave them off when you do not need them.

## Editing functions with :edit

Create or select an ordinary function in the workspace, then open it:

```text
f <- function(x) mean(x, na.rm = TRUE)
:edit f
```

The editor shows the function's source with R highlighting, wrapped Unicode
cursor movement and a compact shortcut bar. <kbd>Enter</kbd> inserts a newline here.
It does not execute the source.

| Shortcut                               | Function editor action                                   |
| -------------------------------------- | -------------------------------------------------------- |
| <kbd>Ctrl+S</kbd>                      | Validate and save the edited function in the workspace   |
| <kbd>Ctrl+X</kbd> or <kbd>Escape</kbd> | Close; discard edits made since the last successful save |
| <kbd>Ctrl+Z</kbd> / <kbd>Ctrl+Y</kbd>  | Undo / redo                                              |
| <kbd>Ctrl+F</kbd> or <kbd>Ctrl+W</kbd> | Find literal text, ignoring case                         |
| <kbd>F3</kbd>                          | Find all and highlight visible matches                   |
| <kbd>F6</kbd> / <kbd>F7</kbd>          | Replace next / replace all                               |
| <kbd>F4</kbd>                          | Smart reindent                                           |
| <kbd>Ctrl+N</kbd>                      | Jump to the next match                                   |
| <kbd>Tab</kbd>                         | Complete R names                                         |
| Click / wheel                          | Place the cursor / move through the source               |

Keep the editor contents as one `function(...)` expression. Do not add
`f <-` or a second expression. A successful save replaces `f` and keeps its
original lexical environment and custom attributes. Its body and default
arguments are not executed during validation. A parse error is shown in the
editor and leaves the old function intact. <kbd>Ctrl+S</kbd> does not write an `.R` file;
it changes the function in the current R workspace.

An inherited function is copied into your workspace when saved; package and
namespace bindings are not modified. Locked, active or deferred targets are
rejected with an explanation. If an attached function is still a lazy binding,
evaluate its name explicitly once before using `:edit`; the editor does not
force it for you. The save also checks that the target has not changed since
it was opened.

For editing an ordinary R script, see [script editing](#editing-scripts).
Both editors support shared undo/redo, literal search and replace, and reindentation.

## Documentation, search and conditions

`:doc mean`, `:doc stats::lm`, `?mean` and `?stats::lm` open function documentation.
`:docs stats` opens a package index. Documentation comes from the installed Rd
files and R's HTML renderer, converted to safe terminal text. Headings, bold
text, italics, lists, links and R code receive suitable terminal formatting.
It uses no browser or network. Fonts and emulators determine how italics look;
plain text remains readable when styling is disabled.

Press `/` to search. **Every occurrence is highlighted**, including repeated
matches on one line. <kbd>Enter</kbd> accepts the search. `n` jumps to the next occurrence;
`p` jumps to the previous one and wraps at the ends. The active occurrence has
a distinct highlight. Search is literal and case-insensitive; regular-expression
punctuation has no special meaning. A pasted query opens the search field.
Arrows scroll, <kbd>PageUp</kbd>/<kbd>PageDown</kbd> page, and <kbd>F2</kbd> shows the viewer's shortcuts.
Special characters are preserved without terminal overstrike backspaces.

Normal values appear as ordinary output. Each message, warning or error has
one clearly labeled **[MESSAGE]**, **[WARNING]** or **[ERROR]** block. Multiline
condition text stays inside that single block. Errors include captured user
calls in a readable order, and `:trace` brings the latest trace back for review.
Warnings are recorded and displayed immediately; Prism does not add them to
base R's deferred `warnings()` buffer. R's `options(warn = ...)` behavior is
respected for suppression and conversion to errors.

### AI explanation links and persistent provider choice

An error includes a link to your selected AI provider where the terminal
supports clickable OSC 8 links. **Mistral is the default.** To choose a different
provider, use `:ai`; the choice is saved with your other preferences and applies
to subsequent error links and requests for the most recent error.

```text
:ai
:ai chatgpt
:ai claude
:explain
:explain minimal
:explain copy
:explain copy minimal
```

`:ai` alone opens the provider menu with the active choice marked and focused.
Use <kbd>Up</kbd>/<kbd>Down</kbd> or a mouse click to focus a provider, then <kbd>Enter</kbd> to apply it.
<kbd>Escape</kbd> or `q` cancels without saving a change. After `:ai `, <kbd>Tab</kbd> completes
provider identifiers. `:explain` prints a URL for the latest error
using the currently selected provider. Add `minimal` to omit source code and
the call trace. Add `copy` to copy the explanation prompt to the clipboard and
print the destination URL, ready to open and paste. `:e` is the short form of
`:explain`; `:ai` is already a short, unambiguous command.

| Provider identifier | Name       | Browser destination or prompt template        | How the prompt reaches it |
| ------------------- | ---------- | --------------------------------------------- | ------------------------- |
| `mistral`           | Mistral AI | `https://chat.mistral.ai/chat?q={prompt}`     | Prompt in URL             |
| `chatgpt`           | ChatGPT    | `https://chatgpt.com/?q={prompt}`             | Prompt in URL             |
| `claude`            | Claude     | `https://claude.ai/new?q={prompt}`            | Prompt in URL             |
| `perplexity`        | Perplexity | `https://www.perplexity.ai/search?q={prompt}` | Prompt in URL             |
| `gemini`            | Gemini     | `https://gemini.google.com/app`               | Copy and paste            |
| `copilot`           | Copilot    | `https://copilot.microsoft.com/`              | Copy and paste            |
| `grok`              | Grok       | `https://grok.com/`                           | Copy and paste            |
| `deepseek`          | DeepSeek   | `https://chat.deepseek.com/`                  | Copy and paste            |
| `qwen`              | Qwen       | `https://chat.qwen.ai/`                       | Copy and paste            |
| `duckai`            | Duck.ai    | `https://duck.ai/`                            | Copy and paste            |
| `poe`               | Poe        | `https://poe.com/`                            | Copy and paste            |

The four prompt templates are best-effort browser conventions. Provider sign-in,
redirects and web updates can affect whether a prompt is filled or submitted.
Some services may submit immediately when you open the URL. If a page does not
fill the prompt, `:explain copy` provides the same local explanation request for
manual pasting. The other seven destinations deliberately contain no error text
in their URL; their error link is labeled **Open**, with a copy-and-paste hint.
No API key or API subscription is required by Prism.

For another service, save an HTTPS URL containing exactly one `{prompt}` marker:

```text
:ai custom https://chat.example.org/new?message={prompt}
```

Replace the example domain and path with the destination your service supports.
Prism inserts percent-encoded UTF-8 prompt text at that marker. The template
must have an ordinary HTTPS host, with no embedded credentials, whitespace or
tracking parameters. Switching to a built-in provider keeps the saved custom
template, so `:ai custom` or the menu's Custom entry can select it again.
If no custom template is saved, choosing Custom places `:ai custom ` in the
input field. Complete the HTTPS URL and submit it before the provider changes.
The Custom AI URL row in `:settings` also stages the template for editing.
You can inspect the registry or generate a prompt or link directly from R:

```r
prismrepl::repl_ai_providers()
prismrepl::ai_prompt("object 'x' not found", "mean(x)")
prismrepl::ai_link("object 'x' not found", "mean(x)", provider = "claude")
prismrepl::repl_settings(ai_provider = "chatgpt")
```

Prompt construction is entirely local. Prism does not open the browser, send a
request to a provider or write the clipboard merely because an error occurs.
For AI explanations, only `:explain copy` changes the clipboard. Opening a prompt URL
shares its contents with that provider and may retain them in browser history.
The generated prompt uses only the error, supplied source and captured calls;
it does not inspect workspace values or session history. Prompts are bounded
to 1800 characters by default and links to 8000 bytes. Truncation is marked.
To include only the error message by default:

```r
prismrepl::repl(config = prismrepl::repl_config(link_context = FALSE))
```

The URL conventions are cross-checked against the primary documentation for
the R package `searcher`: [Mistral](https://r-pkg.thecoatlessprofessor.com/searcher/reference/ask_mistral.html),
[Claude](https://r-pkg.thecoatlessprofessor.com/searcher/reference/ask_claude.html)
and [Perplexity](https://r-pkg.thecoatlessprofessor.com/searcher/reference/ask_perplexity.html).
The ChatGPT destination uses [OpenAI's current web address](https://help.openai.com/en/articles/9125172-the-chatgpt-home-page).
These links describe browser behavior; Prism has no service API integration.
Provider availability, account requirements and data handling remain under each
provider's control.

## Mouse selection and clipboard

With mouse handling enabled, drag over any visible transcript, editor, sidebar,
palette, object table, documentation page or file view to select its rendered
text. Releasing the button copies the selection. **<kbd>Ctrl</kbd>+drag** selects a
rectangle, which is useful for a table column. Copying strips terminal styling
and preserves complete Unicode graphemes. An ordinary short click retains its
contextual action, such as moving the editor cursor or staging a palette command.

Right-click pastes clipboard text into an editor, the palette filter, or a
viewer's search/filter field. Pasting never submits an expression or approves
a command. Read-only preview content is not modified. Selection is based on
currently visible cells; scroll first to reach other retained content.

Native Windows uses the Unicode system clipboard. Linux uses `wl-copy` /
`wl-paste` on Wayland, or `xclip` / `xsel` on X11 when installed. WSL can use
PowerShell's clipboard commands; macOS uses `pbcopy` / `pbpaste`. Helpers have
a short timeout. Explicit reads, including the native Windows Unicode read,
run in a separate process with a two-second timeout. This adds subprocess
startup overhead only for explicit clipboard access, and prevents a slow or
unresponsive clipboard owner from indefinitely blocking the editor. Terminal
bracketed paste does not use this helper. Large pasted text is checked against
the input limit.

If there is no system clipboard helper, Prism retains a session copy and can
send an OSC 52 copy request to a supporting terminal. A terminal can reject
that request, so the status does not claim system-clipboard success unless it
is confirmed. Clipboard reading then uses the last Prism selection, or you can
use the terminal's own paste shortcut, commonly <kbd>Ctrl+Shift+V</kbd>.

`:mouse off` restores normal host mouse behavior. Windows Terminal also supports
[Shift+drag to use host selection while an application handles the mouse](https://learn.microsoft.com/en-us/windows/terminal/selection).
The host's own rectangular selection normally uses Alt, whereas Prism's
application selection uses Ctrl. Host-reserved gestures and a configured
right-click context menu can intercept events before R sees them.

## Themes and persistent preferences

On a first session with no saved or explicit theme, Prism reads the desktop's
appearance and chooses **paper for light** or **midnight for dark**. Unknown
appearance also uses midnight. Windows detection reads the current user's
`AppsUseLightTheme` preference. Ubuntu/GNOME detection reads `color-scheme` and
uses the GTK theme as a fallback. A best-effort macOS appearance reader and
conventional GTK or terminal background hints provide other local fallbacks.

Detection is read-only, cached within the R process, and uses no network or
terminal-input queries. Optional desktop commands have a one-second timeout.
Loading the package or constructing `repl_config()` never writes preferences.
At the first actual REPL startup, the resolved theme is saved when persistence
is enabled. Later sessions use that saved choice, even if the desktop changes.
An explicit theme always takes precedence over the saved one.

Enter `:theme`, or `:t`, to open the theme picker. The current theme is marked
and focused initially. Use <kbd>Up</kbd>/<kbd>Down</kbd> or a mouse click to focus another theme.
**<kbd>Enter</kbd> applies and saves the focused choice, then redraws the whole screen.**
Moving the focus alone leaves the active theme unchanged. Outside the search
field, <kbd>Escape</kbd> or `q` closes the picker without applying a change.

Press `/` to search the theme names and details. The shared viewer highlights
matches and supports `n`/`p` navigation. While the search field is active, <kbd>Enter</kbd>
finishes the search; press <kbd>Enter</kbd> again to apply the focused theme. <kbd>Escape</kbd> from
the search field cancels the search before returning to normal picker controls.

You can also apply a known choice directly with `:theme NAME`, for example
`:theme white`, or use `:theme auto` to read the desktop appearance again and
remember the detected theme. The picker's last entry, `auto (desktop appearance)`,
performs the same detection when accepted with <kbd>Enter</kbd>. In a plain interactive
console, the picker uses a numbered menu; enter a number to choose or `0` to
cancel. When invoked by
noninteractive tooling, it prints the theme list and a `:theme NAME` hint
without waiting for input.

| Theme           | Appearance                         |
| --------------- | ---------------------------------- |
| midnight        | Dark neutral background            |
| black           | Exact black main/editor background |
| ocean           | Dark blue palette                  |
| forest          | Dark green palette                 |
| solarized-dark  | Dark Solarized-inspired palette    |
| paper           | Soft light background              |
| white           | Exact white main/editor background |
| solarized-light | Light Solarized-inspired palette   |
| mono            | Monochrome                         |

Theme changes invalidate transcript, source, condition, link and frame caches,
then repaint the whole screen. Existing output adopts the new theme too. Semantic
roles can be customized through `repl_theme()`; built-in theme selections are
persisted, while custom role overrides belong in your explicit R configuration.

The full-screen prompt and function editor choose a white or black insertion
cursor to contrast with their painted background. This includes the exact-black
and exact-white themes and custom background overrides. The cursor color is
updated when the theme changes, with no repeated color writes while typing.
Read-only viewers hide the insertion cursor and show their selected row instead.
Inline and monochrome modes retain the terminal's own cursor color. Leaving a
colored full-screen session restores the terminal profile's configured cursor
color, while preserving its shape and blink settings. Cursor tinting uses the
standard OSC 12/112 controls. Use a current Windows Terminal version for both
color changes and restoration; Microsoft documents
[cursor-color reset support in the 1.23 series](https://github.com/microsoft/terminal/discussions/18843).
Terminal hosts that ignore these controls may need a contrasting cursor
configured in their appearance settings.

Theme, command prefix, pipe, mouse, rainbow colors, cursor pair highlighting,
automatic pairing, AI provider, custom AI URL and shortcut changes are saved by default in
`file.path(tools::R_user_dir("prismrepl", "config"), "preferences.dcf")`.
`:settings` opens a preferences menu: select a setting to open its choices,
or select Preferences file to view the path. `:bind` and `:keys` show effective
shortcuts and stage the selected action's remapping command. Console layout
(`:ui`), sidebar visibility and status fields remain session-only. The file
contains data, not executable R code.
`PRISMREPL_CONFIG_FILE` overrides the path.

```text
:theme black
:theme auto
:pipe %>%
:ai claude
:rainbow on
:match on
:autopair on
:bind newline F4
:bind pipe Alt+P
:unbind history_search
:bind reset
:settings reset
```

`:settings reset` resets all persistent preferences together: a fresh desktop
theme choice, colon command prefix, native pipe, mouse on, rainbow on, cursor pair highlighting on,
automatic pairing on, Mistral
AI, no custom URL, and the default keyboard shortcuts. `:bind reset` resets only
the shortcuts. Both commands honor the persistence settings for the session.

A chord assigned to a new action is removed from its previous action. You may
bind several chords, for example `:bind newline Ctrl+J F4`. `:keys` and the
footers show effective bindings. Shared viewer navigation follows those
bindings; mode-specific operations such as palette sorting or function-editor
saving have their own documented keys.

**<kbd>Alt+Enter</kbd> has no default Prism binding** because Windows Terminal uses it
for fullscreen. <kbd>Ctrl+Shift+M</kbd> may also be reserved by Windows Terminal's mark
mode; use <kbd>Alt+M</kbd> or your own mapping. A shortcut captured by the terminal cannot
reach R until its host binding is changed. See the
[Windows Terminal action reference](https://learn.microsoft.com/en-us/windows/terminal/customize-settings/actions).

Start with `prismrepl::repl()` to use saved choices. Explicit arguments to
`repl_config()` override them. `persist = FALSE` reads preferences but does not
save command changes or the initial detected theme; `settings_file = NULL`
disables both reading and writing.

```r
cfg <- prismrepl::repl_config(
  theme = "white",
  pipe = "%>%",
  status = c("directory", "git", "objects", "memory"),
  mouse = TRUE,
  rainbow = TRUE,
  match_pairs = TRUE,
  autopair = TRUE,
  ai_provider = "claude",
  rows = 12L,
  keybindings = list(newline = c("Ctrl+J", "F4"))
)
prismrepl::repl(config = cfg)
```

For a custom AI destination, use `ai_provider = "custom"` together with
`ai_url = "https://chat.example.org/new?message={prompt}"`. For defaults that
should persist without starting the REPL, call `prismrepl::repl_settings()`
with the corresponding arguments, for example
`prismrepl::repl_settings(rainbow = FALSE, match_pairs = TRUE, autopair = TRUE)`.

The appearance reader follows the platform's application preferences described
in [Windows app settings](https://learn.microsoft.com/en-us/windows/apps/develop/settings/settings-common)
and the [GNOME interface schema](https://mail.gnome.org/archives/commits-list/2021-September/msg06894.html).
An explicit [GTK_THEME override](https://docs.gtk.org/gtk4/running.html) is also
recognized on Linux. These are appearance hints; a terminal profile can choose
a different background, which you can match with `:theme`.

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
[validation record](https://github.com/alekrutkowski/prismrepl/blob/main/VALIDATION.md) before publishing a release.

## Licence, author and acknowledgments

Copyright 2026 Alek Rutkowski. MIT licence; see [LICENSE.md](https://github.com/alekrutkowski/prismrepl/blob/main/LICENSE.md).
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
The retained renderer figures have their own [provenance and credits](https://github.com/alekrutkowski/prismrepl/blob/main/tools/figures/README.md).

## Numbered input and recall

Prompts display a session-local number, for example `[12] r> x <- 41`.
Enter `:recall 12` to stage the complete expression for editing. Multiline
expressions share one number; continuation rows are aligned without a second
number. `:history` uses the same IDs even after filtering or repeated commands.
IDs are never reassigned during a session. The last `history_limit` submissions
are recallable; older numbers expire. Blank and cancelled drafts do not advance
the number. Arrow-key history and the saved history format are unchanged.

## Shared editing

The REPL, `:edit` and `:open` share a bounded undo journal. Ctrl+Z reverses the
last text edit and Ctrl+Y reapplies it; a new edit clears redo. Pasting, replacing
all matches and reindenting are single transactions. Undo applies to the current
editable buffer, not to executed R code, file saves or other side effects. The
journal retains up to 100 edits and a soft budget of two million units of changed
text and grapheme counts. The most recent edit is retained even if it exceeds
that budget. Alt+Y is now the default yank (reinsert last cut) shortcut.

F4 reindents the complete buffer using two spaces per level. The tolerant R lexer
recognizes braces, parentheses, brackets, binary operators, `|>`, `%>%` and other
infix operators. Continued pipe stages stay at one continuation level:

```r
result <- data |>
  subset(age >= 18) |>
  transform(income = wage + benefits)
```

Reindent changes leading whitespace only and preserves multiline literal content.
It is not a full source formatter. F4 avoids the Ctrl+I/Tab ambiguity on legacy
terminals; `:bind` can remap the `reindent` action.

## Live function signatures

After approximately 200 ms without a key press, a small hint shows the innermost
open directly named function's formal argument names. For example, typing
`stats::lm(mpg ~ wt, ` can show `stats::lm(formula, [data], subset, weights, ...)`.
Brackets indicate the approximate active formal argument; named arguments are
matched by exact name. The hint is informational, with no evaluation of your
expression, no promise forcing, no namespace loading, and no formatting of
arbitrary defaults. It only uses already available ordinary function bindings.
Complex dispatch, partial matching and reordered named arguments can make the
highlight approximate. Hints are skipped for buffers exceeding 4096 bytes.

Disable live signatures with `options(prismrepl.signatures = FALSE)`.
F1 continues to show complete local help for the function at the cursor.

## Editing scripts

`:open /path/to/analysis.R` (alias `:op`) opens an existing local UTF-8 script or
creates an empty buffer for a new file. Paths with spaces are accepted; quote
ambiguous paths. The current editor limits (`max_paste`, `max_lines`) still apply.
The script editor shares syntax highlighting, completion and editing with `:edit`.

| Shortcut                             | Operation                                                    |
| ------------------------------------ | ------------------------------------------------------------ |
| <kbd>Ctrl+S</kbd>                    | Save file explicitly                                         |
| <kbd>Ctrl+X</kbd>, <kbd>Esc</kbd>    | Close; confirm discard if modified                           |
| <kbd>Ctrl+Z</kbd>, <kbd>Ctrl+Y</kbd> | Undo, redo                                                   |
| <kbd>Ctrl+F</kbd> (also Ctrl+W)      | Find literal text, case-insensitive                          |
| <kbd>Ctrl+N</kbd>                    | Next match, wrapping at end                                  |
| <kbd>F3</kbd>                        | Find all and highlight visible matches                       |
| <kbd>F6</kbd>                        | Replace next match                                           |
| <kbd>F7</kbd>                        | Replace every match in one undoable edit                     |
| <kbd>F4</kbd>                        | Smart reindent                                               |
| <kbd>F5</kbd>                        | Stage current script in the console for review and execution |

Search and replace accept literal strings, not regular expressions. Replace
prompts first for search text and then for replacement text. Empty replacement
removes matches. The same operations work when editing a function (except F5).
F5 closes the script editor and stages its current contents; it does not save or
execute the file. The editor uses one buffer. Save preserves the detected LF or
CRLF convention and UTF-8 BOM, if any, and checks for external modifications.
Mixed newline styles are normalized. Failed replacement attempts retain or
report the location of a recovery copy. Save is not an undoable filesystem action.

## Import files directly

```text
:import c:\my\path\to\some_file.xlsx
:import "C:\My Data\survey.xlsx" /tmp/other data.csv /tmp/results.rds
```

Alias: `:im`. Literal paths are accepted, including Windows backslashes and
unquoted spaces. Quote paths whose directory names contain a recognized file
extension followed by whitespace, or when otherwise ambiguous. Separate quoted
paths with spaces; pasted newlines also separate paths (including CRLF and
blank lines). For example, copy these three lines to the clipboard:

```text
C:\Data with spaces\survey.xlsx
"C:\Data\results.dta"
/tmp/notes.txt
```

Type `:import` (or `:im`) and press Enter to open a paste-ready draft.
Paste the paths with your terminal's paste shortcut or Alt+V, review them,
and press Enter to import. On Windows, prefer Alt+V or `:im c` for multiline
clipboard imports if the terminal does not preserve bracketed paste. With a
slash command prefix, use `/im` or `/im c`.
Opening this draft does not access the clipboard. If you want Prism to
read the clipboard explicitly and stage all its text at once, use
`:import clipboard` (or `:im c`). The former `:import --clipboard` spelling
still works. Explicit reads run in a separate process with a
two-second timeout; a failed read does not execute or insert anything.
Alternatively, type `:import` followed by the paths in the same draft,
using Ctrl+J to insert newlines. In basic console mode, enter path lines
and finish with a blank line; enter `clipboard` or `c` instead to stage the
clipboard immediately. Quoted arguments remain literal paths.
The path list is parsed
and preflighted as a batch; paths are not evaluated as R code. File readers receive
literal strings, never shell commands or parsed path expressions. For the first
example the generated expression is equivalent to:

```r
some_file.xlsx <- local({
  wb <- openxlsx2::wb_load("c:/my/path/to/some_file.xlsx")
  sheets <- unname(openxlsx2::wb_get_sheet_names(wb))
  charts <- which(wb$is_chartsheet[openxlsx2::wb_get_order(wb)])
  sheets <- sheets[setdiff(seq_along(sheets), charts)]
  stats::setNames(lapply(sheets, function(sheet) {
    x <- openxlsx2::read_xlsx(wb, sheet = sheet)
    if (is.null(x)) return(data.table::data.table())
    data.table::setDT(x)
    x
  }), sheets)
})
```

XLSX and XLSM imports always create a named list of data.tables, even when
there is only one worksheet. Worksheet names (including spaces and Unicode)
and workbook tab order are preserved. Hidden worksheets are included, empty
worksheets become empty data.tables, and chart-only tabs are excluded.
The workbook is loaded once, then reused for each worksheet. The resulting
data frames are converted by reference with `data.table::setDT()`, avoiding
an additional full copy of each sheet. Formula values follow the reader's
normal behavior: Excel formulas are not recalculated during import.
Both `openxlsx2` and `data.table` are needed for this format; they remain
optional dependencies. Access a sheet by its name or position, for example:

```r
names(some_file.xlsx)
some_file.xlsx[[1L]]
some_file.xlsx[["Sheet 2"]]  # if this sheet exists
```

Object names preserve the exact basename, including the extension, spaces,
punctuation, case and Unicode characters. Non-syntactic names are enclosed in
backticks in the generated R code, e.g.:

```r
`2026 survey-data.csv` <- data.table::fread(file = "C:/Data/2026 survey-data.csv", data.table = TRUE)
`2026 survey-data.csv`[1:5]
```

Name collisions still receive numeric suffixes (e.g. `2026 survey-data.csv.1`)
rather than overwriting existing bindings.
All paths and reader availability are checked before evaluation. The generated
code is printed, then executed in the current workspace. Reader packages are
optional, loaded only when explicitly importing, and never installed automatically.
A batch stops if a reader errors; earlier successful imports remain available.

| Format              | Reader / result                                                                                              |
| ------------------- | ------------------------------------------------------------------------------------------------------------ |
| CSV, TSV, TAB, PSV  | `data.table::fread()`; data.table                                                                            |
| XLSX, XLSM          | `openxlsx2::wb_load()`, `read_xlsx()` and `data.table::setDT()`; named list of all worksheets                |
| XLS                 | `readxl::read_xls()`                                                                                         |
| ODS                 | `readODS::read_ods()`                                                                                        |
| RDS                 | `readRDS()`                                                                                                  |
| RDA, RData          | `load()` into isolated environment, return a named list                                                      |
| TXT, LOG            | `readLines()`; character vector, one element per line                                                        |
| JSON                | `jsonlite::read_json(simplifyVector = FALSE)`; nested list                                                   |
| XML                 | `xml2::read_xml()` and `as_list()`; nested list, XML attributes and namespaces retained by xml2's conversion |
| YAML, YML           | `yaml::read_yaml(eval.expr = FALSE)`                                                                         |
| TOML                | `RcppTOML::parseTOML()`                                                                                      |
| Stata DTA           | `haven::read_dta()`; labelled values, modern Stata formats supported by haven                                |
| SPSS SAV, ZSAV, POR | `haven` format-specific readers                                                                              |
| SAS SAS7BDAT, XPT   | `haven` format-specific readers                                                                              |
| Parquet, Feather    | `arrow::read_parquet()`, `arrow::read_ipc_file()`                                                                              |
| FST                 | `fst::read_fst()`                                                                                            |
| QS2                 | `qs2::qs_read()`                                                                                             |
| QDATA               | `qs2::qd_read()`                                                                                             |
| DBF                 | `foreign::read.dbf()`                                                                                        |

Legacy `.qs` files cannot be read by `qs2`. The old `qs` package was archived
and is not supported on R 4.6. Convert legacy files using an R 4.5 or earlier
installation with the archived package, saving them as `.rds` or `.qs2`.
See the [qs2 migration announcement](https://github.com/qsbase/qs2/issues/24).

Common compressed delimited files, text and statistical files are supported
where their reader accepts the compression. Delimited .gz/.bz2 imports require
R.utils. Decompress unsupported archive combinations before importing. Import
only trusted serialized files. Select individual sheets or customize advanced
reader options by editing and running ordinary R code. Legacy XLS and ODS
imports still use their default-sheet readers.
The local-only import command is not a general file download mechanism.
Quote paths that contain an ambiguous supported extension followed by whitespace,
or that would otherwise be confused with the `clipboard` or `c` subcommand.
Install only the optional readers you need; see
[optional reader installation](#optional-data-readers-and-integrations).

Reader reference documentation: [openxlsx2](https://janmarvin.github.io/openxlsx2/),
[data.table](https://rdatatable.gitlab.io/data.table/reference/fread.html),
[jsonlite](https://jeroen.r-universe.dev/jsonlite),
[xml2](https://xml2.r-lib.org/reference/as_list.html),
[haven](https://haven.tidyverse.org/reference/read_dta.html),
[RcppTOML](https://cran.r-project.org/package=RcppTOML),
[arrow](https://arrow.apache.org/docs/r/).

## Table exploration

Open a data frame, data.table, matrix or array with `:view object`, then enter
its Preview tab (matrices and arrays start there). Existing paging and structural
browsing remain available.

| Key      | Action                                                |
| -------- | ----------------------------------------------------- |
| `h`, `l` | Move first visible column left or right               |
| `s`, `S` | Sort by first visible column, ascending or descending |
| `u`      | Clear sorting                                         |
| `f`      | Filter first visible column                           |
| `/`      | Filter values across columns                          |
| `m`      | Toggle column profiles                                |

Column filtering supports literal substring matches, `is.na`, `!is.na` and numeric
predicates such as `>= 100`, `!= 0` and `< 3.5`. Sorting and filtering use original
row indices and do not reorder the source object. Missing values sort last. Factor
sorting follows level order; non-scalar/list columns and integer64 columns are
not sortable. Profiles show class, missing counts and percentages, and numeric
minimum, mean and maximum for up to eight columns at a time; they describe all
rows, regardless of filter. The first expensive operation can still take time.

For previews exceeding 250,000 cells, filter editing is deferred until Enter,
rather than scanning the table after each character. Sorting uses base R's
compiled radix ordering and retains its row-index result. Profiles are computed
on demand and cached. Navigation formats only the current page; no table-wide
formatted copy is retained.

### Multidimensional array slices

An array with three or more dimensions opens as a two-dimensional matrix of its
first two dimensions, with a slice heading for all remaining dimensions. Press
`,` / `.` to change position in the selected dimension, `d` / `D` to select the
next / previous extra dimension, or `<` / `>` to jump to its first / last value.
For example, assign `cube <- datasets::Titanic`, then use `:view cube` to
browse Age and Survived independently.
Rows, columns and slice coordinates use available dimension names and labels.
Existing table operations apply within the current slice; settings carry over
but caches are invalidated when changing slices. Only the visible cells are
formatted. Ordinary list arrays also support the slice view, with short cell
summaries and their original Children tab. See [the array viewer reference](#multidimensional-arrays).

## Regression models

`:models fit` opens a structured regression view. `:models model1 model2 model3`
(alias `:mo`) compares up to eight ordinary local model bindings. The initial
adapters cover `lm`, `glm` and `fixest` fits. View model formulas, sample size,
R-squared measures where available, AIC/BIC, residual degrees of freedom,
coefficients, standard errors, test statistics, p-values and 95% confidence
intervals. Multiple models align coefficients by exact term name and report
estimate (standard error), with separate detailed sections. lm intervals use
classical t critical values; glm uses Wald intervals; fixest uses its own methods.
Missing/unavailable statistics are indicated by a dash. Summaries are computed
once when the viewer is opened; resizing does not recompute the models.

This explicit command invokes model-specific methods. Compare models only when
outcomes, units, estimation samples and covariance estimators make that meaningful.
Unlike the passive structural explorer, this specialized view is not a guarantee
against dispatch to custom methods.

## Performance and validation

The package keeps the same mandatory Imports and native terminal layer. The undo
journal records local changed spans and bounds retained history; signature lookup
runs after a pause and caps input size. Expensive import, model and table work is explicit, with no mandatory extra
package. Explicit clipboard reads and CRAN-index completion use bounded
subprocesses; ordinary typing does not launch them.

Run `tools/benchmark-enhancements.R` with the original package installed, then
again with the development package installed, in otherwise comparable sessions.
See [benchmark instructions](https://github.com/alekrutkowski/prismrepl/blob/main/docs/testing.md#compare-responsiveness-against-the-06-baseline)
for separate libraries, comparison thresholds and array benchmarks:

```sh
Rscript tools/benchmark-enhancements.R baseline.tsv
Rscript tools/benchmark-enhancements.R candidate.tsv
```

The shared workloads measure typing, sustained editing, cursor movement, rendering
and a million-row preview. Candidate-only workloads measure sorting, numeric
filtering and signature calculation. Compare median and range, investigate changes
and repeat on Windows and Linux with representative data. This harness reports
measurements rather than asserting an unmeasured speed guarantee. See the
[validation record](https://github.com/alekrutkowski/prismrepl/blob/main/VALIDATION.md) for completed and pending checks.
