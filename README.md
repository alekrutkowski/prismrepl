# prismrepl

**A responsive, R-native terminal environment for interactive statistical work.**

Prism runs in the current R process, with a small compiled terminal layer and
no required external interpreter, server or browser. It combines syntax-aware
editing, workspace browsing, local documentation and readable evaluation output.

Development version **0.7.0.9016**, for R 4.5.0 or newer. This source snapshot
requires full R and terminal validation before release.

```r
# From an R session, after installing the package:
prismrepl::repl()
```

![Full-screen R session](tools/figures/fullscreen-midnight-wide.png)

*Retained 0.6-series renderer example; newer features are described in the linked guides.*

## What's new

- Shared, bounded undo and redo in the console and both source editors.
- Stable numbered input prompts for direct `:recall NUMBER`.
- Idle-time function argument hints and smart R indentation.
- `:open` for UTF-8 R scripts with find, find-all and replace operations.
- `:import` for pasted local data paths with exact filename-based object names;
  optional format-specific readers, with all Excel XLSX/XLSM worksheets as named
  lists of data.tables. Use `:import clipboard` or `:im c` for explicit clipboard staging.
- Read-only table sorting, column filtering, horizontal browsing and profiles.
- Multidimensional arrays shown as labeled, navigable matrix slices.
- `:models` for structured regression summaries and comparison.

[Feature reference](docs/new-features.md) explains the new workflows,
format coverage, limitations and the performance benchmark.

## Documentation

| Guide                                                            | Contents                                                                          |
| ---------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| [Feature reference](docs/new-features.md)                        | Editing, imports, table/array views and models                                    |
| [Overview and examples](docs/overview.md)                        | Features, real renderer examples and interface design                             |
| [Getting started](docs/getting-started.md)                       | Installation, terminal launcher, screen and session pane                          |
| [Editing and commands](docs/editing.md)                          | Unicode editing, completion, history, shortcuts, command palette, custom commands |
| [Data and files](docs/data-and-files.md)                         | Packages, directory navigation, shell and structural object explorer              |
| [Function editing, help and settings](docs/help-and-settings.md) | Function editor, local documentation, AI links, clipboard, themes and preferences |
| [Compatibility and development](docs/development.md)             | Practical limits, CRAN, GitHub releases, licence and acknowledgments              |
| [Testing and benchmarks](docs/testing.md)                        | Regression tests, reader checks and performance comparison                        |
| [Validation record](VALIDATION.md)                               | Completed checks and pending validation                                           |

The complete installed guide, including acknowledgments, is available in R:

```r
file.show(system.file("prismrepl-guide", "guide.md",
                      package = "prismrepl", mustWork = TRUE))
```

![Structural explorer](tools/figures/explorer-drilldown-midnight.png)

Copyright 2026 Alek Rutkowski. [MIT licence](LICENSE.md).
Author and maintainer: Alek Rutkowski, <alek.rutkowski@gmail.com>.
See [acknowledgments](docs/development.md#licence-author-and-acknowledgments) for dependency credits.
