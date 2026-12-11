# Editing and commands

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
[live function signatures](new-features.md#live-function-signatures).
For shared undo limits and formatting behavior, see
[shared editing](new-features.md#shared-editing).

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

[Documentation index](../README.md) · [New features](new-features.md)
