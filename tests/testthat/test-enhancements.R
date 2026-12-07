test_that("the shared journal restores graphemes, metadata and redo branches", {
  original <- .editor_state("a🙂b")
  changed <- .editor_replace(original, 1L, 2L, "e\u0301")
  expect_identical(paste0(changed$chars, collapse = ""), "ae\u0301b")
  undone <- .editor_undo(changed)
  expect_identical(undone$chars, original$chars)
  expect_equal(undone$cursor, original$cursor)
  expect_equal(undone$bytes, original$bytes)
  expect_identical(.editor_undo(undone, redo = TRUE)$chars, changed$chars)
  expect_length(.editor_replace(undone, text = "!")$redo, 0L)
  state <- Reduce(function(s, i) .editor_replace(s, text = "x"), seq_len(120L), init = .editor_state())
  expect_length(state$undo, 100L)
  expect_equal(state$undo_cost, sum(vapply(state$undo, `[[`, numeric(1L), "cost")))
})

test_that("reindent understands nested delimiters, pipelines and multiline literals", {
  expect_identical(.reindent_source("x <- df |>\nf() |>\ng()"), "x <- df |>\n  f() |>\n  g()")
  expect_identical(.reindent_source("f <- function(x) {\nmean(x)\n}"), "f <- function(x) {\n  mean(x)\n}")
  expect_identical(.reindent_source('x <- "one\n  two"'), 'x <- "one\n  two"')
  expect_identical(.reindent_source(""), "")
})

test_that("signatures use loaded passive bindings without executing input", {
  e <- new.env(parent = baseenv())
  e$f <- function(x, y = stop("default must not run")) NULL
  expect_match(.editor_signature(.editor_state("f(1, "), e), "f(x, [y])", fixed = TRUE)
  makeActiveBinding("unsafe", function() stop("active binding must not run"), e)
  expect_null(.editor_signature(.editor_state("unsafe("), e))
  expect_null(.editor_signature(.editor_state("unloaded_pkg::f("), e))
})

test_that("script editor supports new files and detects external modification", {
  path <- tempfile(fileext = ".R")
  on.exit(unlink(path), add = TRUE)
  cfg <- repl_config(color = FALSE)
  target <- .script_edit_target(path, cfg)
  expect_identical(target$source, "")
  expect_length(.function_editor_state("")$editor$chars, 0L)
  saved <- .script_edit_save(target, "x <- 1\n")
  expect_true(saved$ok)
  expect_identical(readLines(path), "x <- 1")
  writeLines("external change", path)
  expect_false(.script_edit_save(saved$target, "x <- 2")$ok)
  expect_identical(readLines(path), "external change")
})

test_that("find-all and replace-all are literal, reversible operations", {
  cfg <- repl_config(color = FALSE)
  state <- .function_editor_state("abc ABC a.c")
  state$query <- "abc"
  state$replacement <- "xyz"
  found <- .function_editor_find_all(state)
  expect_length(found$editor$find_spans$starts, 2L)
  replaced <- .function_editor_replace_matches(found, cfg, all = TRUE)
  expect_identical(paste0(replaced$editor$chars, collapse = ""), "xyz xyz a.c")
  expect_identical(paste0(.editor_undo(replaced$editor)$chars, collapse = ""), "abc ABC a.c")
})

test_that("imports preserve literal paths and choose collision-free object names", {
  paths <- .import_paths('"C:\\my path\\data.xlsx" /tmp/my data.csv /tmp/other.rds')
  expect_identical(paths, c("C:\\my path\\data.xlsx", "/tmp/my data.csv", "/tmp/other.rds"))
  plan <- .import_plan('"C:\\my path\\data.xlsx" /tmp/data.xlsx', "data.xlsx")
  expect_identical(plan$names, c("data.xlsx.1", "data.xlsx.2"))
  expect_identical(plan$files[[1L]]$path, "C:/my path/data.xlsx")
  expect_match(paste(deparse(plan$calls[[1L]]), collapse = " "), "openxlsx2::read_xlsx", fixed = TRUE)
  expect_error(.import_plan("https://example.com/data.csv"), "local paths")
  path <- tempfile(fileext = ".txt")
  on.exit(unlink(path), add = TRUE)
  writeLines(c("one", "two"), path)
  plan <- .import_plan(path)
  e <- new.env(parent = baseenv())
  eval(plan$calls[[1L]], e)
  expect_identical(get(plan$names[[1L]], e), c("one", "two"))
})

test_that("table operations retain original rows and do not mutate inputs", {
  data <- data.frame(x = c(3, NA, 1, 2), y = letters[1:4])
  original <- data
  spec <- .explorer_preview_spec(data)
  expect_identical(.table_order(spec, 1L), c(3L, 4L, 1L, 2L))
  expect_identical(.table_column_matches(spec, 1L, ">=2"), c(1L, 4L))
  expect_identical(.table_column_matches(spec, 1L, "is.na"), 2L)
  expect_identical(.table_column_matches(spec, 2L, "C"), 3L)
  expect_match(.table_column_summary(spec, 1L)$missing, "25.0", fixed = TRUE)
  expect_identical(data, original)
})

test_that("model summaries preserve coefficient estimates and uncertainty", {
  fit <- stats::lm(mpg ~ wt + hp, data = datasets::mtcars)
  view <- .model_summary(fit, "fit")
  expect_equal(view$coefficients$estimate, unname(stats::coef(fit)))
  expect_equal(view$coefficients$lower, unname(stats::confint(fit)[, 1L]))
  expect_equal(view$metrics[["N"]], 32)
  other <- stats::glm(am ~ wt, data = datasets::mtcars, family = stats::binomial())
  expect_match(.model_summary(other, "logit")$note, "Wald")
  lines <- .model_lines(list(view, .model_summary(other, "logit")), 100L, repl_config(color = FALSE))$lines
  expect_true(any(grepl("COEFFICIENT COMPARISON", lines, fixed = TRUE)))
})


test_that("modern qs2 formats are recognized and legacy qs is rejected clearly", {
  plan <- .import_plan("/tmp/a.qs2 /tmp/b.qdata")
  expect_identical(vapply(plan$files, `[[`, character(1L), "reader"),
    c("qs2::qs_read", "qs2::qd_read"))
  expect_identical(.import_paths("/tmp/legacy.qs /tmp/a.qs2"),
    c("/tmp/legacy.qs", "/tmp/a.qs2"))
  expect_error(.import_plan("/tmp/legacy.qs /tmp/a.qs2"), "Legacy .qs", fixed = TRUE)
  expect_error(.import_plan("/tmp/legacy.QS"), "Convert to .rds or .qs2", fixed = TRUE)
  expect_false("qs" %in% names(.import_readers()))
})

test_that("qs2 and qdata import round trips preserve values", {
  if (identical(Sys.getenv("PRISM_REQUIRE_IMPORT_READERS"), "1")) {
    if (!requireNamespace("qs2", quietly = TRUE)) stop("Reader validation requires qs2")
  } else skip_if_not_installed("qs2")
  paths <- c(tempfile(fileext = ".qs2"), tempfile(fileext = ".qdata"))
  on.exit(unlink(paths), add = TRUE)
  value <- list(x = c(1, NA_real_, 3), y = 1:5)
  qs2::qs_save(value, paths[[1L]])
  qs2::qd_save(value, paths[[2L]])
  plan <- .import_plan(paste(sprintf('"%s"', paths), collapse = " "))
  envir <- new.env(parent = baseenv())
  invisible(lapply(plan$calls, eval, envir = envir))
  expect_equal(mget(plan$names, envir, inherits = FALSE),
    stats::setNames(list(value, value), plan$names))
})
