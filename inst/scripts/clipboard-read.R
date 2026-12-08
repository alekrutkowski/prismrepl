# A delayed-rendering Windows clipboard owner can block GetClipboardData.
# Run the native UTF-16 reader in a disposable process, never in the editor.
# The parent supplies its exact installed library and enforces a timeout.
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 2L)
task <- readRDS(args[[1L]])
.libPaths(task$libraries)
ns <- loadNamespace("prismrepl", lib.loc = task$library)
result <- .Call(get("C_clipboard_read", envir = ns, inherits = FALSE), task$limit)
saveRDS(result, args[[2L]], compress = FALSE)
