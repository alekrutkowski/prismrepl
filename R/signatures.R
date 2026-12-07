#' Resolve the innermost open, directly named R call at a cursor.
#' @param text Source before the cursor, at most 4096 bytes in live use.
#' @return A topic, optional namespace and argument position/name, or NULL.
#' @noRd
.signature_context <- function(text) {
  if (!nzchar(text) || !grepl("(", text, fixed = TRUE) || .is_command_input(text)) return(NULL)
  spans <- .r_lex_spans(text)
  tokens <- stringi::stri_sub(text, spans[, 1L], spans[, 2L])
  tokens <- tokens[!stringi::stri_detect_regex(tokens, "^\\s+$") & !startsWith(tokens, "#")]
  stack <- list()
  opening <- c("(" = ")", "[" = "]", "{" = "}")
  for (i in seq_along(tokens)) {
    token <- tokens[[i]]
    n <- length(stack)
    if (token %in% names(opening)) {
      topic <- package <- NULL
      exported <- TRUE
      if (token == "(" && i > 1L) {
        topic <- .context_help_name(tokens[[i - 1L]])
        if (i > 3L && tokens[[i - 2L]] %in% c("::", ":::")) {
          package <- .context_help_name(tokens[[i - 3L]])
          exported <- tokens[[i - 2L]] == "::"
          if (is.null(package)) topic <- NULL
        } else if (i > 2L && tokens[[i - 2L]] %in% c("$", "@")) topic <- NULL
      }
      if (!is.null(topic) && topic %in% c("if", "for", "while", "switch", "function")) topic <- NULL
      stack[[n + 1L]] <- list(close = unname(opening[[token]]), topic = topic, package = package,
        exported = exported, arg = 1L, start = i + 1L, named = NULL)
    } else if (n && identical(token, stack[[n]]$close)) stack <- utils::head(stack, -1L)
    else if (n && token == ",") {
      stack[[n]]$arg <- stack[[n]]$arg + 1L
      stack[[n]]$start <- i + 1L
      stack[[n]]$named <- NULL
    } else if (n && token == "=" && i == stack[[n]]$start + 1L)
      stack[[n]]$named <- .context_help_name(tokens[[i - 1L]])
  }
  for (entry in rev(stack)) if (!is.null(entry$topic)) return(entry)
  NULL
}

#' Produce a bounded, side-effect-free function signature.
#' @param state Editor state.
#' @param envir Current evaluation environment.
#' @return One hint or NULL. Never loads a namespace, forces a promise or evaluates input.
#' @noRd
.editor_signature <- function(state, envir) {
  if (!isTRUE(getOption("prismrepl.signatures", TRUE)) || state$cursor < 2L ||
      state$cursor > 4096L || state$bytes > 4096L || !is.null(state$search)) return(NULL)
  before <- paste0(utils::head(state$chars, state$cursor), collapse = "")
  context <- .signature_context(before)
  if (is.null(context)) return(NULL)
  scope <- envir
  if (!is.null(context$package)) {
    if (!context$package %in% loadedNamespaces()) return(NULL)
    scope <- asNamespace(context$package)
    if (context$exported && !context$topic %in% getNamespaceExports(scope)) return(NULL)
    if (!identical(unname(binding_info(scope, context$topic)), "value")) return(NULL)
    value <- list(found = TRUE, value = get(context$topic, scope, inherits = FALSE))
  } else value <- .completion_binding(context$topic, scope)
  if (!isTRUE(value$found) || !is.function(value$value)) return(NULL)
  form <- if (typeof(value$value) == "closure") formals(value$value) else {
    f <- args(value$value)
    if (is.null(f)) return(NULL)
    formals(f)
  }
  labels <- names(form)
  if (!length(labels)) return(paste0(context$topic, "()"))
  # Use formal names only; printing arbitrary default expressions may be costly.
  current <- if (!is.null(context$named)) match(context$named, labels) else context$arg
  if (!is.na(current) && current > length(labels)) current <- match("...", labels)
  if (!is.na(current) && current >= 1L && current <= length(labels))
    labels[[current]] <- paste0("[", labels[[current]], "]")
  if (length(labels) > 24L) labels <- c(utils::head(labels, 24L), "...")
  prefix <- if (is.null(context$package)) "" else paste0(context$package, if (context$exported) "::" else ":::")
  .safe_text(paste0(prefix, context$topic, "(", paste(labels, collapse = ", "), ")"))
}

#' Attach an idle signature to a temporary rendering state.
#' @param state Editor state.
#' @return Editor with the signature in its overlay only when no other hint is active.
#' @noRd
.editor_signature_overlay <- function(state) {
  if (length(state$signature) && !length(state$overlay) && is.null(state$search))
    state$overlay <- state$signature
  state
}
