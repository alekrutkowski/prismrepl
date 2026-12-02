test_that("supported command prefixes cannot consume valid R expression starts", {
  expected <- c(colon = ":", slash = "/", semicolon = ";", comma = ",", at = "@", dollar = "$")
  expect_identical(repl_command_prefixes(), expected)
  expect_identical(vapply(names(expected), .normalize_command_prefix, character(1L)), expected)
  expect_identical(.normalize_command_prefix("SLASH"), "/")
  expect_true(all(vapply(paste0(" \t\n", expected, "help"), .is_command_input, logical(1L))))
  expect_true(all(vapply(unname(expected), .is_command_input, logical(1L))))
  invisible(lapply(unname(expected), function(prefix)
    expect_error(parse(text = paste0(prefix, "identity(1)")))))
  expressions <- c("?mean", "!TRUE", "~x", "+1", "-1", "# comment", ".Machine$double.eps",
    "stats::median(1)", "\"a string\"", "'a string'", "`+`(1, 2)", "{1; 2}", "(1 + 2)",
    "\\(x) x", 'r"(raw text)"', "1:3", "x$y", "function(x) x", "c(\n  1,\n  2\n)")
  expect_true(all(vapply(expressions, function(code) is.expression(parse(text = code)), logical(1L))))
  expect_false(any(vapply(expressions, .is_command_input, logical(1L))))
  expect_false(.is_command_input(""))
  expect_false(.is_command_input(" \t\n"))
  expect_false(.is_command_input("x <- 1\n/help"))
  unsafe <- c("!", "?", "~", "+", "-", "#", "\\", ".", "a", "1", "(", "[", "{",
    "'", '"', "`", "_", "%", "::", "//", " ", ":help", "\u03bb")
  invisible(lapply(unsafe, function(prefix)
    expect_error(repl_config(settings_file = NULL, command_prefix = prefix), "command prefix")))
  expect_error(.normalize_command_prefix(NA_character_), "command_prefix")
  expect_error(.normalize_command_prefix(c(":", "/")), "command_prefix")
  expect_error(.normalize_command_prefix(NULL), "command_prefix")
})

test_that("authored command references keep namespaces paths URLs and names intact", {
  labels <- c(command = ":help", hint = "Use :help; then (:objects) or :rm.",
    namespace = "stats::median", internal = "pkg:::hidden", drive = "C:relative",
    windows = "C:\\folder\\:name", unix = "/tmp/:name", url = "https://host:443/path",
    existing = "/help", ordinary = "label:value", unicode = "\u03b1:help")
  expected <- labels
  expected[["command"]] <- "$help"
  expected[["hint"]] <- "Use $help; then ($objects) or $rm."
  expect_identical(.command_text(labels, "dollar"), expected)
  expect_identical(.command_text(labels), labels)
  expect_identical(.command_text(character(), "/"), character())
  expect_identical(.command_prefix(NULL), ":")
  expect_identical(.command_prefix(list()), ":")
  expect_identical(.command_prefix(list(command_prefix = "comma")), ",")
})

test_that("the preferred prefix persists with unrelated settings and explicit overrides", {
  directory <- withr::local_tempdir()
  path <- file.path(directory, "preferences.dcf")
  expect_identical(repl_config(settings_file = path)$command_prefix, ":")
  expect_false(file.exists(path))
  invisible(repl_settings(theme = "white", pipe = "%>%", ai_provider = "claude",
    command_prefix = "slash", file = path))
  expect_identical(read.dcf(path)[[1L, "Command-Prefix"]], "/")
  expect_identical(repl_settings(file = path)$command_prefix, "/")
  expect_identical(repl_config(settings_file = path)$command_prefix, "/")
  expect_identical(repl_config(settings_file = path, persist = FALSE)$command_prefix, "/")
  expect_identical(repl_config(settings_file = path, command_prefix = "semicolon")$command_prefix, ";")
  expect_identical(repl_config(settings_file = NULL)$command_prefix, ":")
  invisible(repl_settings(mouse = FALSE, file = path))
  saved <- repl_settings(file = path)
  expect_identical(saved$command_prefix, "/")
  expect_identical(saved$theme, "white")
  expect_identical(saved$pipe, "%>%")
  expect_identical(saved$ai_provider, "claude")
  expect_false(saved$mouse)
  before <- readBin(path, "raw", n = file.info(path)$size)
  expect_error(repl_settings(command_prefix = "!", file = path), "unsupported command prefix")
  expect_identical(readBin(path, "raw", n = file.info(path)$size), before)
  invisible(repl_settings(reset = TRUE, file = path))
  expect_identical(repl_settings(file = path), list())
  expect_identical(repl_config(settings_file = path)$command_prefix, ":")
})

test_that("unsafe saved prefixes are rejected without executing file contents", {
  path <- withr::local_tempfile(fileext = ".dcf")
  writeLines(c("Version: 1", "Command-Prefix: ?"), path)
  expect_error(repl_settings(file = path), "unsupported command prefix")
  expect_warning(expect_identical(.read_preferences(path, warn = TRUE), list()), "Using defaults")
  expect_identical(repl_config(settings_file = path)$command_prefix, ":")
})

test_that("prefix selection saves only an accepted choice and invalidates the screen", {
  path <- withr::local_tempfile(fileext = ".dcf")
  invisible(repl_settings(theme = "white", command_prefix = "comma", file = path))
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = path, color = FALSE)
  state$config$screen <- screen_state()
  state$config$screen$last_frame <- list(lines = "stale hints")
  state$config$screen$active <- TRUE
  state$initial <- "keep this draft"
  selected <- NULL
  menu <- NULL
  choices <- renders <- 0L
  messages <- character()
  local_mocked_bindings(
    .command_choice = function(data, title, config, current = NULL) {
      choices <<- choices + 1L
      menu <<- list(data = data, title = title, current = current)
      selected
    },
    .emit = function(lines, role, config) {
      messages <<- c(messages, lines)
      invisible(lines)
    },
    screen_render = function(screen, config, ...) {
      expect_null(screen$last_frame)
      renders <<- renders + 1L
      invisible(NULL)
    })
  before <- readLines(path)
  expect_null(.prefix_command(character(), state))
  expect_identical(menu$data$id, unname(repl_command_prefixes()))
  expect_identical(menu$data$command, paste0(",prefix ", unname(repl_command_prefixes())))
  expect_identical(menu$current, ",")
  expect_identical(readLines(path), before)
  expect_identical(state$config$command_prefix, ",")
  expect_identical(state$config$screen$last_frame, list(lines = "stale hints"))
  expect_identical(state$initial, "keep this draft")
  expect_identical(renders, 0L)
  selected <- "/"
  expect_null(.prefix_command(character(), state))
  expect_identical(state$config$command_prefix, "/")
  expect_identical(repl_config(settings_file = path)$command_prefix, "/")
  expect_identical(repl_settings(file = path)$theme, "white")
  expect_identical(renders, 1L)
  expect_true(any(grepl("/ (saved)", messages, fixed = TRUE)))
  expect_null(.prefix_command("dollar", state))
  expect_identical(choices, 2L)
  expect_identical(state$config$command_prefix, "$")
  expect_identical(repl_config(settings_file = path)$command_prefix, "$")
  expect_error(.prefix_command(c("/", ":"), state), "at most one")
  expect_error(.prefix_command("#", state), "unsupported command prefix")
  expect_identical(state$config$command_prefix, "$")
})

test_that("prefix changes respect disabled or session-only persistence", {
  directory <- withr::local_tempdir()
  path <- file.path(directory, "preferences.dcf")
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = path, persist = FALSE, color = FALSE)
  output <- capture.output(.prefix_command("slash", state))
  expect_identical(state$config$command_prefix, "/")
  expect_false(file.exists(path))
  expect_true(any(grepl("this session", output, fixed = TRUE)))
  state$config <- repl_config(settings_file = NULL, color = FALSE)
  output <- capture.output(.prefix_command("at", state))
  expect_identical(state$config$command_prefix, "@")
  expect_true(any(grepl("this session", output, fixed = TRUE)))
})

test_that("preference menus use the chosen prefix without changing raw URL arguments", {
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = NULL, command_prefix = "$", color = FALSE)
  state$initial <- ""
  selected <- NULL
  dispatched <- NULL
  emitted <- character()
  received <- new.env(parent = emptyenv())
  local_mocked_bindings(
    .command_choice = function(data, ...) {
      received$data <- data
      selected
    },
    .repl_command = function(text, ...) {
      dispatched <<- text
      invisible(NULL)
    },
    .emit = function(lines, ...) {
      emitted <<- c(emitted, lines)
      invisible(lines)
    })
  expect_null(.preferences_menu(state, new.env()))
  expect_identical(received$data$value[received$data$id == "prefix"], "$")
  expect_true(any(grepl("$ai custom", received$data$description, fixed = TRUE)))
  selected <- "prefix"
  expect_null(.preferences_menu(state, new.env()))
  expect_identical(dispatched, "$prefix")
  selected <- "custom"
  expect_null(.ai_command(character(), state))
  expect_identical(state$initial, "$ai custom ")
  expect_true(any(grepl("$ai custom", emitted, fixed = TRUE)))
  url <- "https://example.org/chat?q={prompt}&label=:keep"
  state$config$ai_url <- url
  expect_null(.preferences_menu(state, new.env()))
  expect_identical(state$initial, paste0("$ai custom ", url))
  selected <- "reset"
  expect_null(.preferences_menu(state, new.env()))
  expect_identical(state$initial, "$settings reset")
  selected <- "newline"
  expect_null(.binding_menu(state))
  expect_identical(state$initial, "$bind newline ")
  expect_true(any(grepl("$bind reset", received$data$action, fixed = TRUE)))
})
