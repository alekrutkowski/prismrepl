# prismrepl

**A responsive R console with Unicode editing, a searchable command palette,
structural object browsing, rich documentation, and clear condition blocks.**

`prismrepl` runs inside your current R process. Your objects stay in R, and
ordinary R expressions keep their usual meaning. A small native C layer handles
terminal input, buffered output, mouse events and Windows clipboard text.
No external interpreter or service is required. Optional AI explanation links
use your chosen provider's web interface.

Prism supports R 4.5.0 and newer. See [the feature guide](new-features.md) for
numbered history, editing, import, table and model workflows.
[VALIDATION.md](../VALIDATION.md) records the source reconstruction, completed
static checks and remaining R checks. Build and check the package with R
before submitting it to CRAN.

**Quick launch:** [Launch Prism directly from a terminal](getting-started.md#launch-prism-directly-from-a-terminal)
explains how to create a `prismr` command in Bash or PowerShell.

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

## Actual renderer examples

These images are retained renderer captures from the earlier 0.6 series.
They demonstrate the actual layout and themes, but do not show every current
feature (such as numbered prompts and array slices). Their original version
labels and provenance are retained.

![Full-screen R session](../tools/figures/fullscreen-midnight-wide.png)

![Searchable command palette](../tools/figures/palette-white.png)

![Aligned structural object explorer](../tools/figures/explorer-drilldown-midnight.png)

The repository also contains a [rich documentation example](../tools/figures/docs-white.png),
a [function editor example](../tools/figures/editor-midnight.png),
[white](../tools/figures/fullscreen-white-wide.png) and
[black](../tools/figures/fullscreen-black-wide.png) themes, and
[a narrow window](../tools/figures/fullscreen-midnight-narrow.png).
The [white pair-focus example](../tools/figures/pair-focus-white.png) and
[black pair-focus example](../tools/figures/pair-focus-black.png) show compound
raw-string delimiters highlighted with rainbow colors disabled.
See [figure provenance](../tools/figures/README.md) to reproduce them.

[Documentation index](../README.md) · [New features](new-features.md)
