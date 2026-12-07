#' Retain only the changed graphemes and cursor metadata for undo/redo.
#' @param state Editor state.
#' @return Metadata without a reference to the buffer or recursive history.
#' @noRd
.editor_edit_meta <- function(state) {
  list(cursor = state$cursor, bytes = state$bytes, line_count = state$line_count,
    autopairs = state$autopairs, history_index = state$history_index, draft = state$draft)
}

#' Append a bounded edit delta (no complete buffer snapshots for typing).
#' @param state Editor state.
#' @param start Zero-based grapheme boundary.
#' @param old,new Removed and inserted grapheme vectors.
#' @param before Metadata before the edit.
#' @return Updated state with redo invalidated by a genuine edit.
#' @noRd
.editor_record_edit <- function(state, start, old, new, before) {
  if (identical(old, new)) return(state)
  entry <- list(start = start, old = old, new = new, before = before,
    cost = length(old) + length(new) + sum(nchar(c(old, new), type = "bytes")) + 1)
  # Limit both entry count and retained text. Always keep the latest edit.
  entries <- c(state$undo, list(entry))
  cost <- state$undo_cost + entry$cost
  while (length(entries) > 1L && (length(entries) > 100L || cost > 2000000)) {
    cost <- cost - entries[[1L]]$cost
    entries <- entries[-1L]
  }
  state$undo <- entries
  state$undo_cost <- cost
  state$redo <- list()
  state
}

#' Replay a recorded grapheme delta without re-segmenting Unicode.
#' @param state Editor state.
#' @param redo Replay forward instead of backward.
#' @return Updated editor and history.
#' @noRd
.editor_undo <- function(state, redo = FALSE) {
  stopifnot("state must contain an editor buffer" = is.character(state$chars),
    "redo must be logical" = .is_flag(redo))
  source <- if (redo) "redo" else "undo"
  destination <- if (redo) "undo" else "redo"
  entries <- state[[source]]
  if (!length(entries)) {
    state$overlay <- paste0("Nothing to ", source, ".")
    return(state)
  }
  entry <- entries[[length(entries)]]
  if (!redo) entry$after <- .editor_edit_meta(state)
  remove <- if (redo) entry$old else entry$new
  insert <- if (redo) entry$new else entry$old
  end <- entry$start + length(remove)
  state$chars <- c(utils::head(state$chars, entry$start), insert,
    utils::tail(state$chars, length(state$chars) - end))
  meta <- if (redo) entry$after else entry$before
  # Explicitly clear absent pair metadata; list assignment preserves NULLs.
  state$autopairs <- NULL
  state[names(meta)] <- meta
  state[[source]] <- utils::head(entries, -1L)
  state[[destination]] <- c(state[[destination]], list(entry))
  state$undo_cost <- state$undo_cost + if (redo) entry$cost else -entry$cost
  state$completion <- NULL
  state$search <- NULL
  state$overlay <- character()
  state$signature <- NULL
  state$find_spans <- NULL
  state$limit_rejected <- FALSE
  stopifnot("undo/redo must retain a valid cursor" = state$cursor >= 0L && state$cursor <= length(state$chars))
  state
}
