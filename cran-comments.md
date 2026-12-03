## Submission

prismrepl 0.6.10 supports R >= 4.5.0. It provides an explicitly started terminal
console with structured output, editing, completion, documentation and object
inspection. Command prefixes are selected from characters that cannot begin a
standalone R expression, and preferences can be retained between sessions.

Project URL: https://github.com/alekrutkowski/prismrepl

## Check results (complete before submission)

This draft is not a report of a completed check. Version 0.6.10 adds local
archive installation through :install and an opt-in terminal launcher that
schedules Prism at R's top-level prompt. The launcher script is copied and
invoked only at the user's request; it delegates the normal startup profile.
It requires the optional later package. The ordinary REPL has no new runtime
Imports. The release preserves the existing live-prefix-hints correction.
New offline regression fixtures exercise literal installer calls, path
completion and profile delegation; developer terminal probes additionally
exercise workspace restoration, .First and default package attachment.

Build using R CMD build from the repository and run full checks. Insert the
actual platform/R versions, exact archive checksum and results here before
submission. Retain the logs and disclose any check-environment adjustments.
The source-format tarball supplied with the repository is not an R-built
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

No runtime Imports were added and native sources are unchanged. The optional
launcher uses later (Suggests), and is not run during package loading,
installation, examples or ordinary package startup. Optional
local diagnostic/setup tools are excluded from the CRAN source archive and
never run on installation, loading, examples or package tests. These comments
and validation records are excluded by .Rbuildignore; relevant text can be
copied to the submission form's Optional comment field.
