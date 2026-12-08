# Function editing, help and settings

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

For editing an ordinary R script, see [script editing](new-features.md#editing-scripts).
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

[Documentation index](../README.md) · [New features](new-features.md)
