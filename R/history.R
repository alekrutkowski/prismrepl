#' Read the command history
#'
#' History stores whole expressions, including embedded newlines. Reading never
#' creates a directory or changes a file. Persistence is an explicit opt-in:
#' only [save_repl_history()] writes history.
#'
#' @param path A history file, or `NULL` for the package's user data directory.
#' @param limit Maximum number of expressions to retain.
#' @return A UTF-8 character vector, oldest expression first.
#' @export
#' @examples
#' repl_history(tempfile())
repl_history <- function(path = NULL, limit = 1000L) {
  stopifnot("path must be NULL or one non-missing string" =
              is.null(path) || (is.character(path) && length(path) == 1L &&
                                 !is.na(path) && nzchar(path)),
            "limit must be a positive whole number" =
              is.numeric(limit) && length(limit) == 1L && !is.na(limit) &&
              is.finite(limit) && limit >= 1 && limit == as.integer(limit))
  path <- .history_path(path)
  result <- if (!file.exists(path)) character() else {
    info <- file.info(path)
    if (is.na(info$size) || isTRUE(info$isdir) || info$size > 10 * 1024^2)
      stop("History must be a regular file smaller than 10 MiB.", call. = FALSE)
    saved <- readRDS(path)
    stopifnot("history file has an unsupported format" =
                is.list(saved) && identical(saved$version, 1L) &&
                is.character(saved$entries) && !anyNA(saved$entries))
    .history_clean(saved$entries, limit)
  }
  stopifnot("history result must contain valid text" =
              is.character(result) && !anyNA(result) &&
              all(utf8::utf8_valid(result)) && length(result) <= limit)
  result
}

#' Save the command history
#'
#' Save complete expressions in a versioned RDS file. A directory lock prevents
#' concurrent writers from overwriting each other. Existing expressions are
#' merged and duplicate expressions retain their most recent position. The
#' file is replaced through a temporary file in the same directory. If a
#' process terminates while holding the lock, remove its `.lock` directory
#' after checking that no session is writing that file.
#'
#' History can contain passwords or other private data entered as R code.
#' Saving is optional and is never enabled merely by loading this package.
#'
#' @param history A character vector of complete expressions.
#' @param path Destination file. `NULL` uses the package's user data directory.
#' @param limit Maximum number of expressions to retain.
#' @return Invisibly, `TRUE` if saved or `FALSE` if another writer holds the lock.
#' @export
#' @examples
#' path <- tempfile()
#' save_repl_history(c("x <- 1", "x + 1"), path)
#' repl_history(path)
#' unlink(path)
save_repl_history <- function(history, path = NULL, limit = 1000L) {
  stopifnot("history must be a non-missing character vector" =
              is.character(history) && !anyNA(history),
            "history must have valid text encoding" = all(utf8::utf8_valid(history)),
            "path must be NULL or one non-missing string" =
              is.null(path) || (is.character(path) && length(path) == 1L &&
                                 !is.na(path) && nzchar(path)),
            "limit must be a positive whole number" =
              is.numeric(limit) && length(limit) == 1L && !is.na(limit) &&
              is.finite(limit) && limit >= 1 && limit == as.integer(limit))
  path <- .history_path(path)
  directory <- dirname(path)
  if (!dir.exists(directory) && !dir.create(directory, recursive = TRUE, mode = "0700"))
    stop("Could not create the history directory.", call. = FALSE)
  lock <- paste0(path, ".lock")
  if (!dir.create(lock, showWarnings = FALSE, mode = "0700")) {
    warning("History was not saved because another writer holds its lock.", call. = FALSE)
    return(invisible(FALSE))
  }
  on.exit(unlink(lock, recursive = TRUE), add = TRUE)
  entries <- .history_clean(c(repl_history(path, limit), history), limit)
  temporary <- tempfile(".prismrepl-history-", tmpdir = directory)
  on.exit(unlink(temporary), add = TRUE)
  saveRDS(list(version = 1L, entries = entries), temporary, version = 2)
  Sys.chmod(temporary, mode = "0600")
  result <- suppressWarnings(file.rename(temporary, path))
  if (!result && file.exists(path)) {
    backup <- tempfile(".prismrepl-history-backup-", tmpdir = directory)
    if (!file.rename(path, backup))
      stop("Could not replace the history file.", call. = FALSE)
    on.exit(if (file.exists(backup) && !file.exists(path)) file.rename(backup, path), add = TRUE)
    result <- file.rename(temporary, path)
    if (result) unlink(backup) else {
      file.rename(backup, path)
      stop("Could not replace the history file; the original was retained.", call. = FALSE)
    }
  }
  if (!result) stop("Could not write the history file.", call. = FALSE)
  stopifnot("history save result must be TRUE" = isTRUE(result))
  invisible(result)
}

#' Resolve a history path
#' @keywords internal
#' @noRd
.history_path <- function(path) {
  stopifnot("path must be NULL or a string" =
              is.null(path) || (is.character(path) && length(path) == 1L && !is.na(path)))
  result <- if (is.null(path))
    file.path(tools::R_user_dir("prismrepl", "data"), "history.rds") else path.expand(path)
  stopifnot("history path must be non-empty" = is.character(result) &&
              length(result) == 1L && !is.na(result) && nzchar(result))
  result
}

#' Bound and deduplicate history
#' @keywords internal
#' @noRd
.history_clean <- function(history, limit) {
  stopifnot("history must contain strings" = is.character(history) && !anyNA(history),
            "limit must be positive" = length(limit) == 1L && is.finite(limit) && limit > 0)
  result <- enc2utf8(history)
  result <- gsub("\r\n?", "\n", result)
  result <- result[nzchar(trimws(result)) & nchar(result, type = "bytes") <= 1024^2]
  result <- utils::tail(result[!duplicated(result, fromLast = TRUE)], limit)
  result <- rev(rev(result)[cumsum(nchar(rev(result), type = "bytes")) <= 8 * 1024^2])
  stopifnot("cleaned history must be bounded" = is.character(result) &&
              !anyNA(result) && length(result) <= limit)
  unname(result)
}

#' Initialize Session-local Recall History
#' @param entries Restored history, in chronological order.
#' @return A bounded-history record with the next submission number.
#' @noRd
.numbered_history <- function(entries = character()) {
  stopifnot("entries must be nonmissing text" = is.character(entries) && !anyNA(entries))
  list(entries = entries, next_id = length(entries) + 1)
}

#' Add One Submitted Expression Without Renumbering Older Entries
#' @param history A numbered-history record.
#' @param text Submitted source, without its display prefix.
#' @param limit Maximum number of numbered submissions to retain.
#' @return Updated history; duplicates are retained here, but navigation and
#'   persisted history still use the existing deduplicated history vector.
#' @noRd
.numbered_history_submit <- function(history, text, limit) {
  stopifnot("history must contain entries and a next number" = is.list(history) &&
              is.character(history$entries) && .is_count(history$next_id, 1L),
            "submission must be text" = .is_text(text),
            "limit must be positive" = .is_count(limit, 1L))
  out <- list(entries = utils::tail(c(history$entries, text), limit),
              next_id = history$next_id + 1)
  stopifnot("numbered history must be bounded and advance by one" =
              length(out$entries) <= limit && identical(utils::tail(out$entries, 1L), text) &&
              out$next_id == history$next_id + 1)
  out
}

#' Resolve the Stable Number of a Retained Submission
#' @param history A numbered-history record.
#' @param number The literal decimal number supplied to the recall command.
#' @return The original, unmodified expression.
#' @noRd
.numbered_history_recall <- function(history, number) {
  n <- suppressWarnings(as.numeric(number))
  index <- n - (history$next_id - length(history$entries)) + 1
  stopifnot("history number is out of range or has expired" =
    .is_text(number) && grepl("^[0-9]+$", number) && is.finite(n) &&
    index >= 1 && index <= length(history$entries) && index == floor(index))
  out <- history$entries[[as.integer(index)]]
  stopifnot("recalled entry must be text" = .is_text(out))
  out
}

#' Format the Numbered Prompt and Its Aligned Continuation
#' @param number The next submission number.
#' @return Two plain display strings; neither is part of the submitted source.
#' @noRd
.numbered_history_prompts <- function(number) {
  stopifnot("submission number must be positive and whole" = .is_count(number, 1L))
  label <- sprintf("[%.0f] ", number)
  list(prompt = paste0(label, "r> "), continuation = paste0(strrep(" ", nchar(label)), "+  "))
}

#' Format the Retained Numbered History, Optionally Filtered
#' @param history A numbered-history record.
#' @param query Optional literal filter.
#' @return Display lines with original submission numbers and aligned continuation lines.
#' @noRd
.numbered_history_lines <- function(history, query = "") {
  entries <- history$entries
  ids <- seq_along(entries) + (history$next_id - length(entries) - 1)
  selected <- if (nzchar(query)) which(grepl(query, entries, fixed = TRUE)) else seq_along(entries)
  out <- unlist(lapply(selected, function(i) {
    label <- sprintf("[%.0f] ", ids[[i]])
    lines <- strsplit(entries[[i]], "\n", fixed = TRUE)[[1L]]
    paste0(c(label, rep.int(strrep(" ", nchar(label)), length(lines) - 1L)), lines)
  }), use.names = FALSE)
  if (is.null(out)) character() else out
}
