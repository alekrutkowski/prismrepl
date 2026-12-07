#' Read a bounded UTF-8 script without evaluating its contents.
#' @param path Local path, which may identify a new file.
#' @param config Console configuration.
#' @return Script target with source, newline convention and change fingerprint.
#' @noRd
.script_edit_target <- function(path, config) {
  stopifnot("script path must be nonempty" = .is_text(path),
    "use a local script path" = !grepl("^[[:alpha:]][[:alnum:]+.-]*://", path),
    "script path cannot contain control characters" = !stringi::stri_detect_regex(path, "\\p{Cc}"))
  path <- path.expand(path)
  path <- if (file.exists(path)) normalizePath(path, winslash = "/", mustWork = TRUE) else
    file.path(normalizePath(dirname(path), winslash = "/", mustWork = TRUE), basename(path))
  stopifnot("script path must not be a directory" = !dir.exists(path))
  present <- file.exists(path)
  source <- ""
  bom <- FALSE
  newline <- "\n"
  fingerprint <- NA_character_
  if (present) {
    size <- file.info(path)$size
    stopifnot("script exceeds max_paste; increase the editor limit" = !is.na(size) && size <= config$max_paste + 3L)
    fingerprint <- unname(tools::md5sum(path))
    bytes <- readBin(path, "raw", n = as.integer(size))
    stopifnot("script changed while opening; retry" = identical(fingerprint, unname(tools::md5sum(path))),
      "script cannot contain NUL bytes" = !any(bytes == as.raw(0L)))
    bom <- length(bytes) >= 3L && identical(bytes[1:3], as.raw(c(239L, 187L, 191L)))
    if (bom) bytes <- bytes[-(1:3)]
    source <- rawToChar(bytes)
    Encoding(source) <- "UTF-8"
    stopifnot("script must be valid UTF-8" = isTRUE(utf8::utf8_valid(source)))
    newline <- if (grepl("\r\n", source, fixed = TRUE)) "\r\n" else "\n"
    source <- gsub("\r\n?", "\n", source)
    stopifnot("script contains unsupported terminal control characters" =
      !stringi::stri_detect_regex(source, "[\\p{Cc}&&[^\\n\\t]]"))
  }
  out <- list(kind = "script", name = path, path = path, source = source,
    fingerprint = fingerprint, newline = newline, bom = bom)
  stopifnot("script source must be scalar" = is.character(out$source) && length(out$source) == 1L)
  out
}

#' Save edited source, detecting external changes and preserving the original on failure.
#' @param target Script descriptor.
#' @param text UTF-8 source to save.
#' @return Success record containing the updated target or an error message.
#' @noRd
.script_edit_save <- function(target, text) {
  stopifnot("target must be a script" = identical(target$kind, "script"),
    "source must be scalar text" = is.character(text) && length(text) == 1L && !is.na(text))
  out <- tryCatch({
    path <- target$path
    current <- function() if (file.exists(path)) unname(tools::md5sum(path)) else NA_character_
    stopifnot("file changed on disk; close and reopen before saving" = identical(current(), target$fingerprint))
    staged <- tempfile(".prism-script-", tmpdir = dirname(path))
    backup <- tempfile(".prism-script-backup-", tmpdir = dirname(path))
    keep_backup <- FALSE
    on.exit(unlink(c(staged, if (!keep_backup) backup)), add = TRUE)
    bytes <- charToRaw(enc2utf8(if (target$newline == "\r\n") gsub("\n", "\r\n", text, fixed = TRUE) else text))
    if (target$bom) bytes <- c(as.raw(c(239L, 187L, 191L)), bytes)
    writeBin(bytes, staged)
    present <- file.exists(path)
    if (present) {
      stopifnot("could not create recovery copy" = file.copy(path, backup, copy.mode = TRUE))
      Sys.chmod(staged, file.info(path)$mode)
    }
    stopifnot("file changed on disk; close and reopen before saving" = identical(current(), target$fingerprint))
    saved <- suppressWarnings(file.rename(staged, path))
    moved <- FALSE
    if (!saved && present) {
      # Some Windows filesystems do not replace an existing target via rename.
      moved <- suppressWarnings(file.rename(path, backup))
      if (!moved && file.exists(backup)) {
        moved <- file.remove(path)
      }
      if (moved) saved <- suppressWarnings(file.rename(staged, path))
    }
    if (!saved) {
      if (moved) keep_backup <- !isTRUE(file.copy(backup, path, overwrite = TRUE))
      stop(if (keep_backup) paste("Could not restore file; recovery copy:", backup) else
        "Could not save script; original retained.", call. = FALSE)
    }
    target$fingerprint <- current()
    target$source <- text
    list(ok = TRUE, target = target, error = "")
  }, error = function(e) list(ok = FALSE, target = target, error = .safe_text(conditionMessage(e))))
  stopifnot("script save must report success" = .is_flag(out$ok))
  out
}

#' Compute literal search locations once per explicit search action.
#' @param editor Editor state.
#' @param query Nonempty search string or empty text.
#' @return Character offsets and grapheme offsets for non-overlapping matches.
#' @noRd
.editor_find_locations <- function(editor, query) {
  text <- paste0(editor$chars, collapse = "")
  matches <- if (nzchar(query)) stringi::stri_locate_all_fixed(text, query,
    opts_fixed = stringi::stri_opts_fixed(case_insensitive = TRUE), omit_no_match = TRUE)[[1L]] else
      matrix(integer(), ncol = 2L)
  boundaries <- c(0L, cumsum(nchar(editor$chars, type = "chars")))
  # stringi returns one-based character positions, while the editor cursor
  # and find_spans use zero-based grapheme indices. findInterval itself is
  # one-based when the boundary vector includes the initial zero.
  # Both span endpoints are inclusive; a match inside a combining sequence
  # highlights its complete grapheme rather than splitting the display cell.
  list(text = text, offsets = matches,
    starts = findInterval(matches[, 1L] - 1L, boundaries) - 1L,
    ends = findInterval(matches[, 2L] - 1L, boundaries) - 1L)
}

#' Highlight every visible literal occurrence and report the total.
#' @param state Function or script editor state.
#' @return Editor with a sorted grapheme index for find-all.
#' @noRd
.function_editor_find_all <- function(state) {
  matches <- .editor_find_locations(state$editor, state$query)
  state$editor$find_spans <- list(starts = matches$starts, ends = matches$ends)
  state$status <- paste0(length(matches$starts), " matching occurrence(s). Ctrl+N next; F6 replace; F7 replace all.")
  if (length(matches$starts)) state$editor$cursor <- matches$starts[[1L]]
  state
}

#' Replace one or all literal occurrences as one reversible edit.
#' @param state Function or script editor state.
#' @param config Input limits and editor settings.
#' @param all Replace every match, otherwise the next match at or after the cursor.
#' @return Updated state with an informative status.
#' @noRd
.function_editor_replace_matches <- function(state, config, all = FALSE) {
  matches <- .editor_find_locations(state$editor, state$query)
  count <- length(matches$starts)
  if (!count) { state$status <- "No matching text."; return(state) }
  replacement <- state$replacement
  if (all) {
    text <- stringi::stri_replace_all_fixed(matches$text, state$query, replacement,
      opts_fixed = stringi::stri_opts_fixed(case_insensitive = TRUE))
    cursor <- matches$starts[[1L]]
  } else {
    after <- which(matches$starts >= state$editor$cursor)
    chosen <- if (length(after)) after[[1L]] else 1L
    text <- matches$text
    stringi::stri_sub(text, matches$offsets[chosen, 1L], matches$offsets[chosen, 2L]) <- replacement
    cursor <- matches$starts[[chosen]] + length(.editor_graphemes(replacement))
  }
  state$editor <- .editor_replace_checked(state$editor, config, 0L, length(state$editor$chars), text)
  if (isTRUE(state$editor$limit_rejected)) state$status <- paste(state$editor$overlay, collapse = " ") else {
    state$editor$cursor <- min(cursor, length(state$editor$chars))
    state$status <- paste0("Replaced ", if (all) count else 1L, " occurrence(s). Ctrl+Z undoes the replacement.")
  }
  state
}
