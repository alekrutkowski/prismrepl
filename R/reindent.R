#' Reindent R source using the tolerant lexer, without evaluating it.
#' @param text One source buffer, possibly incomplete.
#' @param spaces Indentation width.
#' @return Source with changed leading whitespace only. Multiline literals are preserved.
#' @noRd
.reindent_source <- function(text, spaces = 2L) {
  stopifnot("text must be scalar source" = is.character(text) && length(text) == 1L && !is.na(text),
    "indent width must be positive" = .is_count(spaces, 1L))
  if (!nzchar(text) || .is_command_input(text)) return(text)
  lines <- strsplit(paste0(text, "\n."), "\n", fixed = TRUE)[[1L]]
  lines <- utils::head(lines, -1L)
  starts <- c(1L, 1L + cumsum(nchar(lines, type = "chars") + 1L))
  spans <- .r_lex_spans(text)
  tokens <- stringi::stri_sub(text, spans[, 1L], spans[, 2L])
  first <- findInterval(spans[, 1L], starts)
  last <- findInterval(spans[, 2L], starts)
  whitespace <- stringi::stri_detect_regex(tokens, "^\\s+$")
  protected <- logical(length(lines))
  for (i in which(!whitespace & last > first))
    protected[seq.int(first[[i]] + 1L, last[[i]])] <- TRUE
  significant <- which(!whitespace & !startsWith(tokens, "#"))
  by_line <- split(significant, first[significant])
  opens <- c("(" = ")", "[" = "]", "{" = "}")
  # Stack entries retain their opening line's indent, not a progressively
  # increasing indentation for each stage of the same pipe.
  stack <- list()
  continuation <- FALSE
  for (i in seq_along(lines)) {
    current <- tokens[by_line[[as.character(i)]]]
    depth <- length(stack)
    base <- if (depth) stack[[depth]]$indent + spaces else 0L
    indent <- base + if (continuation) spaces else 0L
    if (length(current) && depth && current[[1L]] %in% unname(opens)) {
      # Consecutive closing delimiters align with the outermost opening line.
      d <- depth
      for (token in current) {
        if (!d || !identical(token, stack[[d]]$close)) break
        indent <- stack[[d]]$indent
        d <- d - 1L
      }
    }
    if (!protected[[i]] && nzchar(trimws(lines[[i]])))
      lines[[i]] <- paste0(strrep(" ", indent), sub("^[ \t]*", "", lines[[i]]))
    if (!length(current)) next
    for (token in current) {
      if (token %in% names(opens)) {
        stack[[length(stack) + 1L]] <- list(close = unname(opens[[token]]), indent = indent)
      } else if (length(stack) && identical(token, stack[[length(stack)]]$close)) {
        stack <- utils::head(stack, -1L)
      }
    }
    tail_token <- utils::tail(current, 1L)
    continuation <- tail_token %in% c("|>", "<-", "<<-", "=", "+", "-", "*", "/", "^", "~", "&&", "||", "&", "|", ":") ||
      grepl("^%[^%]+%$", tail_token)
  }
  out <- paste(lines, collapse = "\n")
  stopifnot("reindent must retain line count" = stringi::stri_count_fixed(out, "\n") ==
    stringi::stri_count_fixed(text, "\n"))
  out
}

#' Reindent an editor as one undoable operation, retaining the logical cursor.
#' @param state Editor state.
#' @param config Console configuration.
#' @return Updated editor.
#' @noRd
.editor_reindent <- function(state, config) {
  text <- paste0(state$chars, collapse = "")
  if (!nzchar(text)) return(state)
  line <- .editor_line(state)
  lines <- strsplit(paste0(text, "\n."), "\n", fixed = TRUE)[[1L]]
  out <- .reindent_source(text)
  if (identical(out, text)) return(state)
  new_lines <- strsplit(paste0(out, "\n."), "\n", fixed = TRUE)[[1L]]
  leading <- function(x) nchar(sub("[^ \t].*$", "", x))
  old_column <- state$cursor - line$start
  new_column <- max(0L, old_column + leading(new_lines[[line$row]]) - leading(lines[[line$row]]))
  state <- .editor_replace_checked(state, config, 0L, length(state$chars), out)
  if (!isTRUE(state$limit_rejected)) {
    breaks <- which(state$chars == "\n")
    start <- c(0L, breaks)[[line$row]]
    end <- c(breaks - 1L, length(state$chars))[[line$row]]
    state$cursor <- min(end, start + new_column)
    state$autopairs <- NULL
  }
  state
}
