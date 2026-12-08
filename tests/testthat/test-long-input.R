# Exercise full text through the shared native-editor event pipeline, without
# depending on a particular terminal width or an interactive test runner.
long_input_event <- function(key = "", text = "", type = if (nzchar(text)) "text" else "key",
    modifiers = character(), truncated = FALSE) {
  list(type = type, key = key, text = text, modifiers = modifiers, truncated = truncated)
}
long_input_text <- function(state) paste0(state$chars, collapse = "")
long_input_config <- function(...) repl_config(color = FALSE, settings_file = NULL, commands_file = NULL, ...)
long_input_step <- function(state, event, config = long_input_config(), history = character())
  .editor_step(state, event, history, baseenv(), config)

test_that("long single logical lines survive paste, wrapping, navigation and evaluation", {
  cfg <- long_input_config(max_paste = 100000L, max_lines = 1L)
  cfg$highlight_cache <- new.env(parent = emptyenv())
  for (value in c(paste0(strrep("a", 32768L), "TAIL"), paste0(strrep("\u754c", 2500L), "TAIL"))) {
    source <- paste0('nchar("', value, '")')
    s <- long_input_step(.editor_state(), long_input_event(text = source, type = "paste"), cfg)
    expect_identical(long_input_text(s), source)
    expect_equal(s$line_count, 1L)
    expect_equal(s$bytes, nchar(source, type = "bytes"))
    geometry <- .editor_wrap_geometry(s, 80L, "r> ", "+  ", cfg)
    expect_gt(length(geometry$starts), 1L)
    expect_equal(geometry$starts[-1L], head(geometry$ends, -1L))
    expect_equal(tail(geometry$ends, 1L), length(s$chars))
    frame <- .editor_display_frame(s, c(width = 80L, height = 15L), "r> ", "+  ", character(), cfg)
    expect_true(is.list(frame$geometry))
    expect_true(any(grepl("TAIL", frame$lines, fixed = TRUE)))
    expect_true(all(vapply(frame$lines, .screen_width, numeric(1L)) <= 79L))
    moved <- .editor_visual_move(s, frame, -1L, character(), cfg)
    expect_lt(moved$cursor, s$cursor)
    expect_identical(moved$chars, s$chars)
    expect_identical(long_input_step(s, long_input_event("enter"), cfg)$action, "submit")
    result <- evaluate_r(long_input_text(s), new.env(parent = baseenv()), cfg, display = FALSE)
    expect_null(result$error)
    expect_equal(result$value, nchar(value))
  }
})

test_that("native and editor paste limits reject the entire insertion", {
  cfg <- long_input_config(max_paste = 20L, max_lines = 2L)
  draft <- long_input_step(.editor_state("start"), long_input_event(text = "x"), cfg)
  for (event in list(long_input_event(text = "prefix", type = "paste", truncated = TRUE),
    long_input_event(text = strrep("a", 21L), type = "paste"),
    long_input_event(text = "\na\nb", type = "paste"))) {
    rejected <- long_input_step(draft, event, cfg)
    expect_identical(rejected$chars, draft$chars)
    expect_identical(rejected$cursor, draft$cursor)
    expect_identical(rejected$undo, draft$undo)
    expect_identical(rejected$redo, draft$redo)
    expect_match(rejected$overlay, "limit", ignore.case = TRUE)
  }
})

test_that("clear input removes every logical line, with undo and redo", {
  cfg <- long_input_config()
  draft <- .editor_state("first\n\u754c second\nlast")
  draft$cursor <- 8L
  cleared <- long_input_step(draft, long_input_event("u", modifiers = "alt"), cfg)
  expect_identical(long_input_text(cleared), "")
  expect_equal(cleared$cursor, 0L)
  expect_equal(cleared$bytes, 0L)
  expect_equal(cleared$line_count, 1L)
  expect_identical(cleared$action, "edit")
  restored <- long_input_step(cleared, long_input_event("z", modifiers = "ctrl"), cfg)
  expect_identical(restored$chars, draft$chars)
  expect_identical(restored$cursor, draft$cursor)
  expect_identical(long_input_text(long_input_step(restored, long_input_event("y", modifiers = "ctrl"), cfg)), "")
  custom <- long_input_config(keybindings = list(clear_buffer = "Alt+Q"))
  expect_identical(long_input_text(long_input_step(draft, long_input_event("q", modifiers = "alt"), custom)), "")
  searching <- long_input_step(draft, long_input_event("r", modifiers = "ctrl"), cfg, "old entry")
  cleared <- long_input_step(searching, long_input_event("u", modifiers = "alt"), cfg, "old entry")
  expect_null(cleared$search)
  expect_identical(long_input_text(cleared), "")
  expect_identical(long_input_text(.editor_undo(cleared)), long_input_text(draft))
})

test_that("explicit clipboard input stages whole multiline text without running it", {
  cfg <- long_input_config(command_prefix = "/")
  payload <- paste0('x <- "', strrep("a", 6000L), '"\r\nx')
  local_mocked_bindings(.clipboard_read = function(limit) list(ok = TRUE, text = payload, reason = ""))
  e <- new.env(parent = baseenv()); state <- new.env(parent = emptyenv()); state$config <- cfg
  invisible(.repl_command(":paste", state, e))
  expect_identical(state$initial, gsub("\r\n", "\n", payload, fixed = TRUE))
  expect_false(exists("x", e, inherits = FALSE))
  pasted <- long_input_step(.editor_state(), long_input_event("v", modifiers = "alt"), cfg)
  expect_identical(long_input_text(pasted), state$initial)
  expect_identical(pasted$action, "edit")
  payload <- '"C:\\Data with spaces\\one.xlsx"\r\n/tmp/second.rds\r\n\r\n/tmp/three.txt'
  invisible(.repl_command(":import --clipboard", state, e))
  expect_true(startsWith(state$initial, "/import\n"))
  expect_identical(.import_paths(.command_parse(state$initial, NULL)$raw),
    c("C:\\Data with spaces\\one.xlsx", "/tmp/second.rds", "/tmp/three.txt"))
  before <- state$initial
  payload <- strrep("x", cfg$max_paste + 1L)
  expect_error(.repl_command(":paste", state, e), "exceeds")
  expect_identical(state$initial, before)
})

test_that("newline immediately after import and multiple path lines are supported", {
  input <- '"C:\\folder with spaces\\one.xlsx"\r\n\r/tmp/second data.csv\n"/tmp/three.txt" /tmp/four.rds'
  expected <- c("C:\\folder with spaces\\one.xlsx", "/tmp/second data.csv", "/tmp/three.txt", "/tmp/four.rds")
  for (prefix in unname(repl_command_prefixes())) for (command in c("import", "im", "IMPORT")) {
    parsed <- .command_parse(paste0(prefix, command, "\n", input), NULL)
    expect_identical(parsed$command, "import")
    expect_identical(.import_paths(parsed$raw), expected)
  }
  paths <- sprintf("/tmp/%04d-%s.txt", 1:150, strrep("x", 45L))
  expect_identical(.import_paths(paste(paths, collapse = "\n")), paths)
  expect_error(.command_parse(":source one.R\ntwo.R", NULL), "newline")
  d <- withr::local_tempdir()
  paths <- file.path(d, c("one text.txt", "two.rds", "three.txt"))
  writeLines("first", paths[[1L]]); saveRDS(42L, paths[[2L]]); writeLines("third", paths[[3L]])
  e <- new.env(parent = baseenv()); state <- new.env(parent = emptyenv()); state$config <- long_input_config()
  state$last <- state$last_error <- NULL
  cmd <- paste0(":import\n", paste(sprintf('"%s"', paths), collapse = "\n"))
  invisible(capture.output(.repl_command(cmd, state, e)))
  expect_identical(e$`one text.txt`, "first")
  expect_identical(e$two.rds, 42L)
  expect_identical(e$three.txt, "third")
  expect_identical(e$.Last.value, "third")
  expect_setequal(ls(e, all.names = TRUE), c(".Last.value", "one text.txt", "two.rds", "three.txt"))
})

test_that("full-name explorer mode pans without changing record identity", {
  cfg <- long_input_config()
  size <- c(width = 44L, height = 16L)
  name <- paste0("prefix_", strrep("\u754c", 80L), "_TAIL")
  e <- new.env(parent = emptyenv()); assign(name, 42L, e)
  s <- .explorer_state(e, "Workspace")
  apply <- function(s, text = "", key = "") .explorer_apply(s, long_input_event(key, text), cfg)
  s <- apply(s, "n")
  expect_true(s$stack[[1L]]$names_only)
  expect_identical(.explorer_content(s$stack[[1L]], 41L)$lines, name)
  invisible(.explorer_frame(s, cfg, size))
  s <- apply(s, "l")
  expect_gt(s$stack[[1L]]$name_offset, 0L)
  s <- apply(s, "L")
  frame <- .explorer_frame(s, cfg, size)
  expect_true(any(grepl("_TAIL", frame, fixed = TRUE)))
  s <- apply(s, "H")
  expect_equal(s$stack[[1L]]$name_offset, 0L)
  expect_true(any(grepl("prefix_", .explorer_frame(s, cfg, size), fixed = TRUE)))
  child <- apply(s, key = "enter")
  expect_identical(child$stack[[2L]]$label, name)
  expect_identical(child$stack[[2L]]$value, 42L)
  expect_false(apply(s, "n")$stack[[1L]]$names_only)
})

test_that("a bare import stages a draft in a fresh session without reading the clipboard", {
  local_mocked_bindings(.clipboard_read = function(...) stop("clipboard must not be accessed"))
  e <- new.env(parent = baseenv())
  for (prefix in unname(repl_command_prefixes())) {
    cfg <- long_input_config(command_prefix = prefix)
    state <- new.env(parent = emptyenv()); state$config <- cfg
    state$last <- state$last_error <- NULL
    for (command in c("im", "import", "IM")) {
      invisible(capture.output(.repl_command(paste0(prefix, command), state, e)))
      expect_identical(state$initial, paste0(prefix, "import "))
      expect_length(ls(e, all.names = TRUE), 0L)
      expect_null(state$last)
      draft <- .editor_state(state$initial)
      pasted <- long_input_step(draft, long_input_event(text = '"C:\\Data with spaces\\one.xlsx"\n/tmp/second.rds', type = "paste"), cfg)
      expect_identical(.import_paths(.command_parse(long_input_text(pasted), NULL)$raw),
        c("C:\\Data with spaces\\one.xlsx", "/tmp/second.rds"))
      expect_identical(long_input_step(pasted, long_input_event("enter"), cfg)$action, "submit")
    }
  }
  state$config <- long_input_config(command_prefix = "/", max_lines = 1L)
  invisible(capture.output(.repl_command("/im", state, e)))
  expect_identical(state$initial, "/import ")
  expect_identical(complete_r("/im --clip", commands_file = NULL)$candidates, "--clipboard")
})

test_that("explicit import clipboard failures preserve the previous draft and workspace", {
  e <- new.env(parent = baseenv()); state <- new.env(parent = emptyenv())
  state$config <- long_input_config(command_prefix = "/")
  state$initial <- "previous draft"
  state$last <- state$last_error <- NULL
  local_mocked_bindings(.clipboard_read = function(limit)
    list(ok = FALSE, text = "", reason = "The system clipboard read timed out (2 seconds)."))
  for (option in c("clipboard", "c", "--clipboard")) {
    expect_error(.repl_command(paste("/im", option), state, e), "timed out")
    expect_identical(state$initial, "previous draft")
    expect_length(ls(e, all.names = TRUE), 0L)
  }
  draft <- .editor_state("/import ")
  result <- long_input_step(draft, long_input_event("v", modifiers = "alt"), state$config)
  expect_identical(result$chars, draft$chars)
  expect_match(result$overlay, "timed out")
})

test_that("basic import path entry accepts multiple lines and never runs a partial batch", {
  cfg <- long_input_config(command_prefix = "/", max_lines = 3L, max_paste = 100L)
  cfg$initial_text <- "/import "
  read_basic <- function(input, config = cfg) {
    i <- 0L
    reader <- .read_basic
    environment(reader) <- list2env(list(readLines = function(...) {
      i <<- i + 1L
      if (i > length(input)) character() else input[[i]]
    }), parent = environment(reader))
    invisible(capture.output(entry <- reader(config)))
    entry
  }
  entry <- read_basic(c('"C:\\Data with spaces\\one.xlsx"', "/tmp/second.rds", ""))
  expect_identical(entry$action, "submit")
  expect_identical(.import_paths(.command_parse(entry$text, NULL)$raw),
    c("C:\\Data with spaces\\one.xlsx", "/tmp/second.rds"))
  for (option in c("clipboard", "c", "--clipboard"))
    expect_identical(read_basic(option)$text, paste0("/import ", option))
  entry <- read_basic(c("c.txt", "clipboard.txt", ""))
  expect_identical(.import_paths(.command_parse(entry$text, NULL)$raw), c("c.txt", "clipboard.txt"))
  expect_identical(read_basic("")$action, "cancel")
  expect_identical(read_basic("/tmp/partial.rds")$action, "eof")
  expect_identical(read_basic(c(strrep("x", 100L), "/tmp/later.txt", ""))$action, "cancel")
  expect_identical(read_basic(c("a.txt", "b.txt", "c.txt", "d.txt", ""))$action, "cancel")
})
