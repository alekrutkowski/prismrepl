prefix_editor_event <- function(key = "", text = "", type = "key", modifiers = character())
  list(type = type, key = key, text = text, modifiers = modifiers, truncated = FALSE)

prefix_editor_text <- function(state) paste0(state$chars, collapse = "")

prefix_editor_apply <- function(state, event, config, history = character())
  .editor_step(state, event, history, baseenv(), config)

test_that("command completion retains every typed safe prefix", {
  file <- file.path(withr::local_tempdir(), "commands.rds")
  fun <- function(text) text
  environment(fun) <- baseenv()
  repl_add_command("zzprefix-custom", fun, alias = "zzpc", file = file)
  invisible(lapply(unname(repl_command_prefixes()), function(prefix) {
    input <- paste0(" \t", prefix, "HE")
    result <- complete_r(input, commands_file = file)
    expect_identical(result$candidates, paste0(prefix, "help"))
    expect_identical(result$start, 2L)
    expect_identical(result$end, 5L)
    expect_true(paste0(prefix, "h") %in%
      complete_r(paste0(prefix, "h"), commands_file = file)$candidates)
    expect_identical(complete_r(paste0(prefix, "zzprefix-"), commands_file = file)$candidates,
      paste0(prefix, "zzprefix-custom"))
    expect_identical(complete_r(paste0(prefix, "zzpc"), commands_file = file)$candidates,
      paste0(prefix, "zzpc"))
    expect_identical(complete_r(paste0(prefix, "prefix sl"), commands_file = file)$candidates,
      "slash")
    expect_identical(complete_r(paste0(prefix, "pr at"), commands_file = file)$candidates,
      "at")
  }))
  choices <- complete_r("/prefix ", commands_file = file)$candidates
  expect_true(all(c(unname(repl_command_prefixes()), names(repl_command_prefixes())) %in% choices))
})

test_that("file completion keeps paths and quoting unchanged with alternate prefixes", {
  directory <- withr::local_tempdir(pattern = "prism path ")
  directory <- normalizePath(directory, winslash = "/", mustWork = TRUE)
  target <- file.path(directory, "report with spaces.R")
  writeLines("x <- 1", target)
  file <- file.path(directory, "commands.rds")
  invisible(lapply(unname(repl_command_prefixes()), function(prefix) {
    path <- paste0(directory, "/rep")
    input <- paste0(prefix, "source ", path)
    result <- complete_r(input, commands_file = file)
    expect_identical(result$candidates, target)
    expect_identical(substr(input, 1L, result$start), paste0(prefix, "source "))
    quoted <- paste0(prefix, 'source "', path)
    expect_identical(complete_r(quoted, commands_file = file)$candidates,
      paste0('"', target, '"'))
  }))
})

test_that("ordinary R input retains its completion and continuation behavior", {
  cfg <- repl_config(settings_file = NULL, color = FALSE, command_prefix = "/")
  ordinary <- c("1 / 2", "1:3", "x$member", "x@slot", "!TRUE", "?mean", "~ x",
    "+1", "-1", "# /help", "'@value'", 'r"(/help)"', "\\(x) x", "(1)",
    "{ 1; 2 }", "stats::median(x)", ".Machine$double.eps", "list(\n 1 / 2)")
  invisible(lapply(ordinary, function(text) {
    expect_no_error(parse(text = text))
    expect_null(.complete_command(text, nchar(text), baseenv(), 20L, NULL))
  }))
  expect_true("mean" %in% complete_r("1 / mea", envir = baseenv(), commands_file = NULL)$candidates)
  expect_true("mean" %in% complete_r("!mea", envir = baseenv(), commands_file = NULL)$candidates)
  workspace <- new.env(parent = baseenv())
  workspace$x <- list(alpha = 1)
  expect_identical(complete_r("x$al", envir = workspace, commands_file = NULL)$candidates, "alpha")
  invisible(lapply(c("c(\n 1 /", "function(x) {", "\\(x) {", "~ (x +"), function(text) {
    result <- prefix_editor_apply(.editor_state(text), prefix_editor_event("enter"), cfg)
    expect_identical(result$action, "edit")
    expect_true(grepl("\n[ ]*$", prefix_editor_text(result)))
  }))
})

test_that("commands remain literal for typing pairing context help and history", {
  cfg <- repl_config(settings_file = NULL, color = TRUE, command_prefix = "/")
  invisible(lapply(unname(repl_command_prefixes()), function(prefix) {
    text <- paste0(prefix, "source C:\\my folder\\script (draft).R")
    state <- Reduce(function(state, char)
      prefix_editor_apply(state, prefix_editor_event(text = char, type = "text"), cfg),
      .editor_graphemes(text), init = .editor_state())
    expect_identical(prefix_editor_text(state), text)
    expect_null(state$autopairs)
    state$cursor <- as.integer(regexpr("(", text, fixed = TRUE)[[1L]])
    expect_equal(nrow(.editor_pair_focus(state, text, cfg)), 0L)
    expect_null(.context_help_target(paste0(prefix, "view mean"), 8L))
    incomplete <- .editor_state(paste0(prefix, "greet 'unfinished"))
    expect_identical(prefix_editor_apply(incomplete, prefix_editor_event("enter"), cfg)$action, "submit")
    pair <- .editor_type(.editor_state("f"), "(", cfg)
    pair <- .editor_replace(pair, 0L, 0L, prefix)
    pair$cursor <- 3L
    expect_identical(prefix_editor_text(.editor_pair_backspace(pair, cfg)), paste0(prefix, "f)"))
    recalled <- prefix_editor_apply(.editor_state(history = text),
      prefix_editor_event("p", modifiers = "ctrl"), cfg, history = text)
    expect_identical(prefix_editor_text(recalled), text)
    expect_identical(prefix_editor_apply(recalled, prefix_editor_event("enter"), cfg)$action, "submit")
  }))
  normal <- .editor_state("list(x)")
  normal$cursor <- 4L
  expect_equal(nrow(.editor_pair_focus(normal, "list(x)", cfg)), 2L)
  expect_identical(.context_help_target("1 / mean(x)", 5L), list(topic = "mean", package = NULL))
})

test_that("palettes stage commands and aliases with the preferred prefix", {
  file <- file.path(withr::local_tempdir(), "commands.rds")
  fun <- function(text) text
  environment(fun) <- baseenv()
  repl_add_command("zzprefix-palette", fun, alias = "zzpp",
    description = "Prefix palette fixture", file = file)
  invisible(lapply(unname(repl_command_prefixes()), function(prefix) {
    cfg <- repl_config(settings_file = NULL, commands_file = file, color = FALSE,
      command_prefix = prefix)
    selected <- .palette_apply(.palette_state("zzprefix-palette"),
      prefix_editor_event("enter"), cfg)
    expect_identical(selected$chosen, paste0(prefix, "zzprefix-palette "))
    builtin <- .palette_apply(.palette_state("attach installed"), prefix_editor_event("enter"), cfg)
    expect_identical(builtin$chosen, paste0(prefix, "attach "))
    frame <- .palette_frame(.palette_state("zzprefix-palette"), cfg, c(width = 110L, height = 16L))
    expect_true(any(grepl(paste0("(", prefix, "zzpp)"), frame, fixed = TRUE)))
    expect_true(any(grepl(paste0(prefix, "zzprefix-palette TEXT"), frame, fixed = TRUE)))
  }))
})

test_that("editor hints redraw to follow the preferred prefix", {
  cfg <- repl_config(settings_file = NULL, color = FALSE, command_prefix = "/")
  cfg$highlight_cache <- new.env(parent = emptyenv())
  state <- .editor_state("x")
  state$overlay <- rep("overlay item", 20L)
  inline <- .editor_frame(state, 160L, 12L, "r> ", "+  ", character(), cfg)
  expect_true(any(grepl("/help", inline$lines, fixed = TRUE)))
  expect_true(any(grepl("/keys", inline$lines, fixed = TRUE)))
  geometry <- .editor_wrap_geometry(state, 160L, "r> ", "+  ", cfg)
  wrapped <- .editor_wrapped_frame(state, geometry, 160L, 8L, cfg)
  expect_true(any(grepl("/keys", wrapped$lines, fixed = TRUE)))
  cfg$command_prefix <- "$"
  repeated <- .editor_wrapped_frame(state, geometry, 160L, 8L, cfg)
  expect_true(any(grepl("$keys", repeated$lines, fixed = TRUE)))
  expect_false(any(grepl("/keys", repeated$lines, fixed = TRUE)))
})

test_that("cached sidebar commands and empty status hints follow prefix changes immediately", {
  groups <- list(
    WORKSPACE = structure(c("literal:help  character", "+2 more (:objects)",
      ":objects inspect  :rm select"),
      commands = c(":view `literal:help $cash`", ":objects", ":objects"),
      hints = c(":objects" = "inspect", ":rm" = "select")),
    PACKAGES = structure(c("stats", ":packages list  :detach select"),
      commands = c(":docs stats", ":packages"),
      hints = c(":packages" = "list", ":detach" = "select")),
    FILES = structure(c("C:\\data\\:help.R", "https://host/:help", ":files browse"),
      commands = c(":files C:\\data\\:help.R", ":files https://host/:help", ":files"),
      hints = c(":files" = "browse")))
  cfg <- repl_config(settings_file = NULL, color = FALSE, command_prefix = ":")
  screen <- screen_state()
  screen$sidebar <- groups
  screen$active <- TRUE
  render <- screen_render
  local <- new.env(parent = environment(render))
  local$term_write <- function(text, synchronize = FALSE, cursor = NULL) invisible(NULL)
  environment(render) <- local
  editor <- list(lines = "r> ", cursor_row = 0L, cursor_column = 3L)
  first <- render(screen, editor, cfg, c(width = 132L, height = 40L))
  expect_true(first$layout$sidebar)
  expect_true(any(grepl(":status configures", first$lines, fixed = TRUE)))
  invisible(lapply(c("/", "$"), function(prefix) {
    cfg$command_prefix <- prefix
    updated <- render(screen, editor, cfg, c(width = 132L, height = 40L))
    actions <- updated$sidebar_actions[nzchar(updated$sidebar_actions)]
    expect_true(all(startsWith(actions, prefix)))
    expect_true(paste0(prefix, "view `literal:help $cash`") %in% actions)
    expect_true(paste0(prefix, "files C:\\data\\:help.R") %in% actions)
    expect_true(paste0(prefix, "files https://host/:help") %in% actions)
    expect_true(any(grepl(paste0(prefix, "objects inspect"), updated$lines, fixed = TRUE)))
    expect_true(any(grepl(paste0(prefix, "packages list"), updated$lines, fixed = TRUE)))
    expect_true(any(grepl(paste0(prefix, "files browse"), updated$lines, fixed = TRUE)))
    expect_true(any(grepl(paste0("+2 more (", prefix, "objects)"), updated$lines, fixed = TRUE)))
    expect_true(any(grepl(paste0(prefix, "status configures"), updated$lines, fixed = TRUE)))
    expect_true(any(grepl("literal:help", updated$lines, fixed = TRUE)))
    expect_true(any(grepl("C:\\data\\:help.R", updated$lines, fixed = TRUE)))
    expect_true(any(grepl("https://host/:help", updated$lines, fixed = TRUE)))
    expect_identical(screen$sidebar, groups)
  }))
})
