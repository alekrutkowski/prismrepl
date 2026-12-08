# Data, files and object exploration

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
Use the [import reference](new-features.md#import-files-directly) for the complete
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
[table exploration](new-features.md#table-exploration). To compare fitted
regressions, see [regression models](new-features.md#regression-models).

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

[Documentation index](../README.md) · [New features](new-features.md)
