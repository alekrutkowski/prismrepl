# New in the 0.7 development version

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
[optional reader installation](getting-started.md#optional-data-readers-and-integrations).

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
summaries and their original Children tab. See [the array viewer reference](data-and-files.md#multidimensional-arrays).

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
See [benchmark instructions](testing.md#compare-responsiveness-against-the-06-baseline)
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
[validation record](../VALIDATION.md) for completed and pending checks.
