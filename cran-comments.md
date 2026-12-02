## Submission

prismrepl 0.6.8 supports R >= 4.5.0. It provides an explicitly started terminal
console with structured output, editing, completion, documentation and object
inspection. Command prefixes are selected from characters that cannot begin a
standalone R expression, and preferences can be retained between sessions.

Project URL: https://github.com/alekrutkowski/prismrepl

## Exact source and complete checks

The submission artifact was produced by R CMD build:

prismrepl_0.6.8.tar.gz
SHA-256: 2022bbd70b55e0e539d6900d433fef0d339aecd38a3db5f13d7f537d37cdb9bc

On 2 December 2026, this exact archive passed complete --as-cran checks on
Linux x86-64, Debian 13, using R 4.5.0 with rlang 1.1.5 and R 4.6.2 with
rlang 1.3.0. Each run reported 0 ERRORs, 0 WARNINGs and 1 NOTE, containing the
maintainer identity and New submission. Each test run passed 4,224 assertions
with no failures, warnings or skips. Examples, PDF and HTML manuals, future-file
timestamps and compilation flags all checked OK. PDF generation was enabled
with R_RD4PDF=times,hyper.

R 4.6.2 used ordinary R CMD check --as-cran. R 4.5.0 used an explicit local
driver that independently verified UTC from fresh, certificate-verified HTTPS
Date responses from CRAN, Google and Cloudflare. It then set
_R_CHECK_SYSTEM_CLOCK_=FALSE in a temporary child profile, keeping
_R_CHECK_FUTURE_FILE_TIMESTAMPS_=TRUE,
_R_CHECK_FUTURE_FILE_TIMESTAMPS_LEEWAY_=5m and
_R_CHECK_COMPILATION_FLAGS_=TRUE. The audit and logs are in tools/validation.
No source timestamp, compiler flag or persistent user configuration was changed.
Neither R build supplied -mno-omit-leaf-frame-pointer; no known-flag exception
was added.

## Documentation and terminal startup

The README and installed guide include the terminal-launch instructions for
Bash and PowerShell, with explicit startup-order and R-profile caveats. Real
Linux pseudo-terminal probes with both tested R versions verified startup,
argument forwarding, code evaluation, return to ordinary R and isolation from
subsequent normal R sessions. Native Windows launcher execution is not claimed.

## Portable path tests

The real temporary-directory fixture is normalized to forward slashes before
constructing completion input and expected filenames. Its strict comparisons
for command prefixes, spaces and quoting remain enabled.

A separate 60-assertion regression exercises the Windows path-handling branch
through complete_r() for all six prefixes, with unquoted and double-quoted mixed
separator paths. It checks exact consistent backslashes, literal spaces,
replacement offsets, reconstructed commands and parsed path arguments.
The private platform and directory-enumeration fixtures run on all operating
systems without changing global platform state or adding skips.

Native execution of the delivered archive here was Linux x86-64. Native Windows,
WSL2, macOS, ARM64 and R-devel checks require separate execution. The existing
GitHub matrix includes Windows release, devel and explicit R 4.5.0 checks.
See VALIDATION.md for evidence and scope.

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

No runtime dependency was added and native sources are unchanged. Optional
local diagnostic/setup tools are excluded from the CRAN source archive and
never run on installation, loading, examples or package tests. These comments
and validation records are excluded by .Rbuildignore; relevant text can be
copied to the submission form's Optional comment field.
