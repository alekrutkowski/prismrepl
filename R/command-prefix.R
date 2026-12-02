#' List Safe Console Command Prefixes
#'
#' Every listed character is accepted at the start of console commands. None
#' can begin a standalone R expression. The saved `command_prefix` preference
#' chooses the character displayed in hints, menus and inserted commands; other
#' supported prefixes remain accepted so that command history stays reusable.
#' The default preferred prefix is a colon.
#'
#' Use `:prefix` in the console for a selectable list, or `:prefix /` to save
#' slash as the preferred character. [repl_settings()] saves the same preference
#' from R code. Explicit `command_prefix` values in [repl_config()] override the
#' saved choice for one configuration. Both the symbols and their names below
#' are accepted when setting a preference.
#'
#' @return A named character vector mapping prefix names to single characters.
#' @export
#' @examples
#' repl_command_prefixes()
#' path <- tempfile(fileext = ".dcf")
#' invisible(repl_settings(command_prefix = "slash", file = path))
#' repl_config(settings_file = path)$command_prefix
#' unlink(path)
repl_command_prefixes <- function() {
  out <- c(colon = ":", slash = "/", semicolon = ";", comma = ",", at = "@", dollar = "$")
  stopifnot("supported prefixes must have distinct names and single characters" =
              is.character(out) && !anyNA(out) && !anyDuplicated(out) &&
              !anyDuplicated(names(out)) && all(nchar(out) == 1L))
  out
}

#' Normalize a Supported Prefix Symbol or Name
#' @param value One prefix character or its name.
#' @return One unnamed supported character.
#' @noRd
.normalize_command_prefix <- function(value) {
  stopifnot("command_prefix must be one nonempty character string" = .is_text(value))
  prefixes <- repl_command_prefixes()
  named <- match(chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", value), names(prefixes))
  out <- if (is.na(named)) unname(value) else unname(prefixes[[named]])
  stopifnot("unsupported command prefix; use colon, slash, semicolon, comma, at or dollar" =
              out %in% unname(prefixes))
  stopifnot("normalized command prefix must be one supported character" =
              is.character(out) && length(out) == 1L && nchar(out) == 1L && is.null(names(out)))
  out
}

#' Get the Preferred Prefix from a Console Configuration
#' @param config Console configuration, an older list without this setting, or NULL.
#' @return One supported character, defaulting to colon.
#' @noRd
.command_prefix <- function(config = NULL) {
  stopifnot("config must be NULL or a list" = is.null(config) || is.list(config))
  out <- if (is.null(config$command_prefix)) ":" else .normalize_command_prefix(config$command_prefix)
  stopifnot("preferred prefix must be one character" = .is_text(out) && nchar(out) == 1L)
  out
}

#' Recognize a Command Without Consuming R Expression Starts
#' @param text One complete input buffer, possibly empty or multiline.
#' @return Whether the first nonwhitespace character is a supported prefix.
#' @noRd
.is_command_input <- function(text) {
  stopifnot("text must be one nonmissing character string" =
              is.character(text) && length(text) == 1L && !is.na(text))
  first <- substr(sub("^[[:space:]]*", "", text), 1L, 1L)
  out <- first %in% c(":", "/", ";", ",", "@", "$")
  stopifnot("command classification must be logical" = .is_flag(out))
  out
}

#' Apply a Preferred Prefix to Authored Command References
#'
#' Call only on authored interface text and command labels, never on arbitrary
#' output or user argument text. Namespace operators, URL schemes and path
#' separators remain unchanged. Format a command prefix before appending raw
#' paths, URLs or other user-supplied arguments.
#'
#' @param text Character vector of authored labels containing colon commands.
#' @param command_prefix Preferred character or its name.
#' @return Character labels with the preferred prefix and original names.
#' @noRd
.command_text <- function(text, command_prefix = ":") {
  stopifnot("command labels must be nonmissing character text" = is.character(text) && !anyNA(text))
  command_prefix <- .normalize_command_prefix(command_prefix)
  out <- if (identical(command_prefix, ":")) text else
    gsub("(?<![\\p{L}\\p{M}\\p{N}_:/\\\\]):(?=[A-Za-z])", command_prefix, text, perl = TRUE)
  stopifnot("command labels must retain their length and names" =
              is.character(out) && length(out) == length(text) && !anyNA(out) &&
              identical(names(out), names(text)))
  out
}

#' Choose and Save the Preferred Console Command Prefix
#' @param args Optional supported prefix character or name.
#' @param state Console session environment.
#' @return NULL invisibly; accepted choices update and optionally persist config.
#' @noRd
.prefix_command <- function(args, state) {
  stopifnot("args must be nonmissing character text" = is.character(args) && !anyNA(args),
            "supply at most one prefix character or name" = length(args) <= 1L,
            "state must contain a console configuration" = is.environment(state) &&
              inherits(state$config, "prismrepl_config"))
  cfg <- state$config
  if (!length(args)) {
    prefixes <- repl_command_prefixes()
    data <- data.frame(id = unname(prefixes),
      command = paste0(.command_prefix(cfg), "prefix ", unname(prefixes)),
      name = names(prefixes), stringsAsFactors = FALSE)
    args <- .command_choice(data,
      paste0("Command prefix (current: ", .command_prefix(cfg), ")"), cfg,
      current = .command_prefix(cfg))
    if (is.null(args)) return(invisible(NULL))
  }
  selected <- .normalize_command_prefix(args)
  state$config$command_prefix <- selected
  if (is.environment(state$config$screen)) screen_invalidate(state$config$screen)
  saved <- .persist_preferences(state$config, "command_prefix")
  .emit(paste0("Command prefix: ", selected, if (saved) " (saved). " else " (this session). ",
    "All supported prefixes remain accepted."), "message", state$config)
  if (is.environment(state$config$screen) && isTRUE(state$config$screen$active))
    screen_render(state$config$screen, config = state$config)
  stopifnot("accepted command prefix must be retained" = identical(state$config$command_prefix, selected))
  invisible(NULL)
}
