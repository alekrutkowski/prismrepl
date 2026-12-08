test_that("history is opt-in and missing files do not create directories", {
  directory <- tempfile()
  path <- file.path(directory, "history.rds")
  expect_identical(repl_history(path), character())
  expect_false(dir.exists(directory))
})

test_that("history retains multiline Unicode, bounds size and merges sessions", {
  path <- tempfile()
  on.exit(unlink(c(path, paste0(path, ".lock")), recursive = TRUE), add = TRUE)
  expect_true(save_repl_history(c("one", "\u03bb <- function(x) {\n  x + 1\n}"), path))
  expect_identical(repl_history(path), c("one", "\u03bb <- function(x) {\n  x + 1\n}"))
  expect_true(save_repl_history(c("one", "three", "four"), path, limit = 3L))
  expect_identical(repl_history(path), c("one", "three", "four"))
  expect_identical(repl_history(path, limit = 2L), c("three", "four"))
})

test_that("history lock protects concurrent writes", {
  path <- tempfile()
  lock <- paste0(path, ".lock")
  on.exit(unlink(c(path, lock), recursive = TRUE), add = TRUE)
  save_repl_history("original", path)
  dir.create(lock)
  expect_warning(expect_false(save_repl_history("replacement", path)), "another writer")
  expect_identical(repl_history(path), "original")
})

test_that("history rejects damaged formats and invalid arguments", {
  path <- tempfile()
  on.exit(unlink(path), add = TRUE)
  saveRDS(list(version = 999L, entries = "x"), path)
  expect_error(repl_history(path), "unsupported format")
  expect_error(repl_history(path, limit = 0L), "positive whole number")
  expect_error(save_repl_history(NA_character_, path), "non-missing")
})

test_that("numbered submissions are stable across duplicates and bounded eviction", {
  h <- .numbered_history(c("restored", "other"))
  expect_identical(h$next_id, 3)
  h <- .numbered_history_submit(h, "restored", 3L)
  expect_identical(.numbered_history_lines(h), c("[1] restored", "[2] other", "[3] restored"))
  expect_identical(.numbered_history_recall(h, "1"), "restored")
  expect_identical(.numbered_history_recall(h, "3"), "restored")
  h <- .numbered_history_submit(h, "new", 3L)
  expect_identical(.numbered_history_lines(h), c("[2] other", "[3] restored", "[4] new"))
  expect_error(.numbered_history_recall(h, "1"), "expired")
  expect_identical(.numbered_history_recall(h, "2"), "other")
  expect_identical(h$next_id, 5)
  expect_identical(.history_submit(c("restored", "other"), "restored", 3L),
                   c("other", "restored"))
})

test_that("numbered history filters preserve labels and complete multiline source", {
  source <- "\u03bb <- function(x) {\n  x + 1\n}\n"
  h <- .numbered_history(c("first", source, "another"))
  expect_identical(.numbered_history_lines(h, "function"),
                   c("[2] \u03bb <- function(x) {", "      x + 1", "    }"))
  expect_identical(.numbered_history_recall(h, "2"), source)
  expect_identical(.numbered_history_lines(h, "absent"), character())
  expect_identical(.numbered_history_lines(.numbered_history()), character())
  for (bad in c("0", "-1", "1.5", "1e0", "Inf", "NaN", "4", "99999999999999", ""))
    expect_error(.numbered_history_recall(h, bad), "out of range")
})

test_that("recall uses pre-submission history at the retention boundary", {
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = NULL, color = FALSE, history_limit = 1L)
  state$initial <- ""
  state$history <- "x <- 42"
  before <- .numbered_history(state$history)
  state$numbered_history <- .numbered_history_submit(before, ":recall 1", 1L)
  state$history <- ":recall 1"
  envir <- new.env(parent = baseenv())
  .repl_command(":recall 1", state, envir, recall_snapshot = before)
  expect_identical(state$initial, "x <- 42")
  expect_false(exists("x", envir, inherits = FALSE))
  expect_error(.repl_command(":recall 1", state, envir), "expired")
  .repl_command(":re 2", state, envir)
  expect_identical(state$initial, ":recall 1")
})

test_that("history command displays the same IDs after eviction and filtering", {
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = NULL, color = FALSE)
  state$history <- c("unrelated", "match me")
  state$numbered_history <- .numbered_history_submit(.numbered_history(c("old", "match me")),
                                                     "unrelated", 2L)
  shown <- NULL
  local_mocked_bindings(.tui_panel = function(lines, title, ...) {
    shown <<- lines
    invisible(NULL)
  })
  .repl_command(":history match", state, new.env())
  expect_identical(shown, "[2] match me")
  .repl_command(":hi", state, new.env())
  expect_identical(shown, c("[2] match me", "[3] unrelated"))
})

test_that("numbered prompts align and do not modify editable source or cursor positions", {
  cfg <- repl_config(settings_file = NULL, color = FALSE, status = character(), ui = "inline",
                     match_pairs = FALSE)
  for (n in c(1L, 10L, 1000L)) {
    p <- .numbered_history_prompts(n)
    expect_identical(p$prompt, sprintf("[%d] r> ", n))
    expect_equal(nchar(p$prompt), nchar(p$continuation))
    state <- .editor_state("abc")
    frame <- .editor_frame(state, 80L, 12L, p$prompt, p$continuation, character(), cfg)
    expect_identical(frame$lines[[1L]], paste0(p$prompt, "abc"))
    expect_equal(frame$cursor_column, nchar(p$prompt) + 3L)
    expect_identical(paste0(state$chars, collapse = ""), "abc")
  }
  p <- .numbered_history_prompts(42)
  source <- "f(\n  x\n)"
  geometry <- .editor_wrap_geometry(.editor_state(source), 80L, p$prompt, p$continuation, cfg)
  expect_identical(geometry$source, source)
  expect_equal(length(geometry$starts), 3L)
  frame <- .editor_wrapped_frame(.editor_state(source), geometry, 80L, 8L, cfg)
  expect_identical(frame$lines[1:3], c("[42] r> f(", "     +    x", "     +  )"))
})
