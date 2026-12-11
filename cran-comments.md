## Submission

prismrepl 0.7.0.9017 supports R >= 4.5.0. It provides an explicitly started terminal
console with structured output, editing, completion, documentation and object
inspection. Command prefixes are selected from characters that cannot begin a
standalone R expression, and preferences can be retained between sessions.

Project URL: https://github.com/alekrutkowski/prismrepl

## Check results (complete before submission)

This is a submission template, not a completed check report. The 0.7 series
adds shared undo/redo, script editing, function hints, numbered recall,
multiformat local file imports, table and array browsing and regression-model
comparison. It retains the five external runtime Imports. Optional readers
and model adapters are declared separately, and used only when requested.
The native layer now handles dynamically sized bracketed pastes; the terminal
launcher remains opt-in and delegates the normal startup profile.

Build using R CMD build from the repository and run full checks. Insert the
actual platform/R versions, exact archive checksum and results here before
submission. Retain the logs and disclose any check-environment adjustments.
A manually assembled convenience source-format tarball is not an R-built
submission artifact. See VALIDATION.md for the static verification scope.

## Intentional interactive behavior

The console starts only after an explicit call to repl(). Loading does not
start a console or alter terminal, history, preference or startup files.
Persistent preferences and history follow console use. Custom command files
are written by explicit registration or removal. Examples and tests use
temporary settings and registries, restoring inherited environment values.

Commands such as :attach, :install and :installgh perform explicit user-requested
package operations. No software is installed on load, in examples or tests.
The :shell command and custom R functions also require explicit invocation.
The :cd command intentionally changes the working directory. Preview output is
captured as text; input prompts and terminal rendering are central to the
console's purpose. Git and clipboard helpers use bounded execution and quoted
arguments or stdin. AI links do not transmit prompts on package load.

Custom functions receive literal character-scalar arguments. Metadata inspection
and completion do not restore or execute function bodies. Saved definitions
that conflict with a built-in remain inspectable and removable; runtime
precedence does not silently rewrite a registry.

The optional data readers, model integration and developer tools do not add
mandatory runtime Imports. The optional
launcher uses later (Suggests), and is not run during package loading,
installation, examples or ordinary package startup. Optional
local diagnostic/setup tools are excluded from the CRAN source archive and
never run on installation, loading, examples or package tests. These comments
and validation records are excluded by .Rbuildignore; relevant text can be
copied to the submission form's Optional comment field.
