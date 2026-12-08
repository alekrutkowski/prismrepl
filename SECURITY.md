# Security and privacy

Report security problems privately to Alek Rutkowski at
alek.rutkowski@gmail.com. Include a minimal reproducible example and platform
details. Do not post credentials or private command history in an issue.

Loading the package does not send workspace data, install code, or open links.
Explicit package operations and repository-index completion can access the
configured repositories. Opening a generated AI prompt URL shares its encoded error context
with the selected service and may submit the prompt there immediately. Providers
without prompt URLs require an explicit copy and paste. `:explain minimal`
omits source and trace; `link_context = FALSE` makes this the default. Optional
history files store source code in plain RDS form;
they are not encrypted.

Terminal control characters are escaped before displaying inspected names,
documentation and conditions. Explicitly evaluated R code retains ordinary R
permissions, including its ability to print control sequences, access files
and call external programs. The console is not a sandbox for untrusted R code.

Bracketed paste does not execute pasted newlines when the terminal supports
that protocol. A terminal that sends a paste as ordinary keystrokes cannot
provide that distinction. Package metadata inspection avoids active bindings
and deferred promises; explicitly previewing custom objects can invoke their
formatting methods.

The local `:import` command treats pasted paths as data, not R expressions,
and checks file and reader availability before evaluating its generated code.
It does not install readers automatically. YAML expression evaluation is
disabled, and the XML reader uses `NONET`. Import only trusted files, especially
serialized R objects. The explicit `:models` command invokes statistical methods,
which may dispatch to user-defined methods. Script execution, package installation
and shell commands run with the user's permissions.

Clipboard reads happen only on explicit request (such as `:im c`, `:paste` or
a paste shortcut). A bare `:im` opens an editable draft without reading the
clipboard. Clipboard content and imported path names can become part of the
transcript or saved history. Worker reads are time-limited and their temporary
files are cleaned up; this is not a guarantee of secure erasure.
