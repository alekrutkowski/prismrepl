# Viewer integration checks use the real event handler, not just the helper
# functions, and retain original row positions throughout sorting/filtering.
viewer_feature_event <- function(key = "", text = "", type = if (nzchar(text)) "text" else "key")
  list(type = type, key = key, text = text, modifiers = character())
viewer_feature_state <- function(data, limit = 10L) {
  s <- .explorer_state(data, "test table", limit = limit)
  s$stack[[1L]]$view <- "preview"
  s
}
viewer_feature_cfg <- function() repl_config(color = FALSE, settings_file = NULL)
viewer_feature_indices <- function(s) .explorer_preview_load(s$stack[[1L]])$indices

test_that("table keys sort, browse columns, filter, page and reset without mutation", {
  value <- data.frame(x = c(3, NA, 1, 2, 2), y = c("a", "B", "c", "b", "b"))
  before <- serialize(value, NULL)
  s <- viewer_feature_state(value, 2L)
  cfg <- viewer_feature_cfg()
  apply <- function(s, text = "", key = "") .explorer_apply(s, viewer_feature_event(key, text), cfg)
  s <- apply(s, "s")
  expect_identical(viewer_feature_indices(s), c(3L, 4L))
  cache <- s$stack[[1L]]$cache
  expect_identical(cache$preview_order, c(3L, 4L, 5L, 1L, 2L))
  s <- apply(s, "]")
  expect_identical(viewer_feature_indices(s), c(5L, 1L))
  expect_identical(cache$preview_order, c(3L, 4L, 5L, 1L, 2L))
  s <- apply(s, "S")
  expect_identical(viewer_feature_indices(s), c(1L, 4L))
  s <- apply(s, "l")
  expect_equal(s$stack[[1L]]$column_offset, 1L)
  s <- apply(s, "l")
  expect_equal(s$stack[[1L]]$column_offset, 1L)
  s <- apply(s, "f")
  expect_true(s$searching)
  s <- apply(s, "B")
  s <- apply(s, key = "enter")
  expect_false(s$searching)
  expect_equal(s$stack[[1L]]$filter_column, 2L)
  expect_identical(viewer_feature_indices(s), c(4L, 5L))
  s <- apply(s, "u")
  expect_identical(viewer_feature_indices(s), c(2L, 4L))
  s <- apply(s, "m")
  expect_true(s$stack[[1L]]$summary)
  profile <- .explorer_content(s$stack[[1L]], 100L)$lines
  expect_true(any(grepl("missing", profile, fixed = TRUE)))
  s <- apply(s, "h")
  expect_equal(s$stack[[1L]]$column_offset, 0L)
  profile <- .explorer_content(s$stack[[1L]], 100L)$lines
  expect_true(any(grepl("20.0%", profile, fixed = TRUE)))
  expect_true(exists("1", cache$profiles, inherits = FALSE))
  s <- apply(s, "m")
  expect_false(s$stack[[1L]]$summary)
  expect_identical(serialize(value, NULL), before)
})

test_that("large-table filter edits do not scan before Enter and Escape restores the prior state", {
  value <- data.frame(x = seq_len(125001L), y = rep("all", 125001L))
  cfg <- viewer_feature_cfg()
  s <- viewer_feature_state(value, 5L)
  apply <- function(s, text = "", key = "") .explorer_apply(s, viewer_feature_event(key, text), cfg)
  s <- apply(s, "f")
  expect_true(s$deferred)
  s <- apply(s, ">125000")
  expect_identical(s$pending_query, ">125000")
  expect_identical(s$stack[[1L]]$query, "")
  expect_identical(viewer_feature_indices(s), 1:5)
  expect_null(s$stack[[1L]]$cache$preview_matches)
  s <- apply(s, key = "enter")
  expect_false(s$deferred)
  expect_equal(viewer_feature_indices(s), 125001L)
  before <- s$stack[[1L]][c("query", "offset", "cursor", "top", "filter_column")]
  s <- apply(s, "/")
  s <- apply(s, "no match")
  expect_equal(viewer_feature_indices(s), 125001L)
  s <- apply(s, key = "escape")
  expect_identical(s$stack[[1L]][names(before)], before)
  expect_equal(viewer_feature_indices(s), 125001L)
})

test_that("numeric predicates, NA handling and unsupported columns behave consistently", {
  data <- data.frame(x = c(-1, 0, 1, NA_real_, Inf), group = factor(c("b", "a", "b", NA, "a")))
  data$compound <- list(list(1), list(2), list(3), list(4), list(5))
  spec <- .explorer_preview_spec(data)
  queries <- c(">0", ">=0", "<0", "<=0", "==0", "!=0", "is.na", "!is.na", ">=1e0")
  expected <- list(c(3L, 5L), c(2L, 3L, 5L), 1L, 1:2, 2L, c(1L, 3L, 5L), 4L, c(1:3, 5L), c(3L, 5L))
  for (i in seq_along(queries)) expect_identical(.table_column_matches(spec, 1L, queries[[i]]), expected[[i]])
  expect_identical(.table_column_matches(spec, 2L, "B"), c(1L, 3L))
  expect_error(.table_order(spec, 3L), "scalar")
  expect_identical(.table_order(spec, 1L, decreasing = TRUE, candidates = c(1L, 3L, 5L)), c(5L, 3L, 1L))
  empty <- .explorer_preview_spec(data.frame(x = numeric()))
  expect_length(.table_order(empty, 1L), 0L)
  expect_length(.table_column_matches(empty, 1L, ">0"), 0L)
  expect_match(.table_column_summary(empty, 1L)$missing, "0.0%", fixed = TRUE)
  matrix <- matrix(c(3, 2, 1, 4), nrow = 2L)
  expect_identical(.table_order(.explorer_preview_spec(matrix), 1L), c(2L, 1L))
})

test_that("data.table viewer never reorders or changes the original by reference", {
  skip_if_not_installed("data.table")
  value <- data.table::data.table(x = c(2, 1, NA), y = c("b", "a", "c"))
  original <- data.table::copy(value)
  s <- viewer_feature_state(value)
  cfg <- viewer_feature_cfg()
  s <- .explorer_apply(s, viewer_feature_event(text = "s"), cfg)
  expect_identical(viewer_feature_indices(s), c(2L, 1L, 3L))
  expect_identical(value, original)
})

test_that("model statistics match native lm and glm summary results", {
  fit <- stats::lm(mpg ~ wt + hp, data = datasets::mtcars)
  s <- .model_summary(fit, "linear")
  reference <- summary(fit)$coefficients
  expect_equal(s$coefficients$estimate, unname(reference[, 1L]))
  expect_equal(s$coefficients$se, unname(reference[, 2L]))
  expect_equal(s$coefficients$statistic, unname(reference[, 3L]))
  expect_equal(s$coefficients$p, unname(reference[, 4L]))
  expect_equal(s$coefficients$upper, unname(stats::confint(fit)[, 2L]))
  expect_equal(s$metrics[["AIC"]], stats::AIC(fit))
  expect_equal(s$metrics[["BIC"]], stats::BIC(fit))
  fit2 <- stats::glm(am ~ wt, data = datasets::mtcars, family = stats::binomial())
  s2 <- .model_summary(fit2, "logistic")
  ref2 <- summary(fit2)$coefficients
  expect_equal(s2$coefficients$estimate, unname(ref2[, 1L]))
  expect_equal(s2$coefficients$lower, unname(ref2[, 1L] - stats::qnorm(.975) * ref2[, 2L]))
  expect_true(is.na(s2$metrics[["R-squared"]]))
  for (width in c(18L, 60L, 160L)) {
    out <- .model_lines(list(s, s2), width, viewer_feature_cfg())$lines
    expect_true(any(grepl("COEFFICIENT COMPARISON", out, fixed = TRUE)))
    expect_true(any(grepl("linear", out, fixed = TRUE)))
    expect_false(anyNA(out))
  }
})

test_that("model view supports aliased and coefficient-free linear models", {
  fit <- stats::lm(mpg ~ wt + I(2 * wt), data = datasets::mtcars)
  s <- .model_summary(fit, "aliased")
  expect_equal(nrow(s$coefficients), nrow(summary(fit)$coefficients))
  fit0 <- stats::lm(mpg ~ 0, data = datasets::mtcars)
  s0 <- .model_summary(fit0, "null")
  expect_equal(nrow(s0$coefficients), 0L)
  expect_true(any(grepl("MODEL FIT", .model_lines(list(s0), 80L, viewer_feature_cfg())$lines, fixed = TRUE)))
})

test_that("fixest model adapter preserves coefficient and interval results", {
  skip_if_not_installed("fixest")
  fit <- fixest::feols(mpg ~ wt + hp | cyl, data = datasets::mtcars)
  s <- .model_summary(fit, "fixed")
  ct <- fixest::coeftable(fit)
  expect_equal(s$coefficients$estimate, unname(ct[, 1L]))
  expect_equal(s$coefficients$se, unname(ct[, 2L]))
  expect_equal(s$coefficients$lower, unname(stats::confint(fit)[, 1L]))
  expect_equal(s$coefficients$upper, unname(stats::confint(fit)[, 2L]))
  robust <- summary(fit, vcov = "hetero")
  r <- .model_summary(robust, "robust")
  ci <- stats::confint(robust)
  expect_equal(r$coefficients$se, unname(fixest::coeftable(robust)[, 2L]))
  expect_equal(r$coefficients$lower, unname(ci[, 1L]))
  expect_equal(r$coefficients$upper, unname(ci[, 2L]))
})

test_that("confidence bounds align by name for matrices and data frames", {
  intervals <- matrix(c(-3, 5, -1, 7), ncol = 2L,
    dimnames = list(c("b", "a"), c("lower", "upper")))
  expected <- matrix(c(5, NA, -3, 7, NA, -1), ncol = 2L)
  for (value in list(intervals, as.data.frame(intervals))) {
    expect_identical(.model_interval_rows(value, c("a", "missing", "b")), expected)
    expect_identical(.model_interval_rows(value, character()), matrix(numeric(), 0L, 2L))
  }
  expect_identical(.model_interval_rows(NULL, "a"), matrix(NA_real_, 1L, 2L))
  expect_identical(.model_interval_rows(unname(intervals), "a"), matrix(NA_real_, 1L, 2L))
  expect_identical(.model_interval_rows(data.frame(lower = "x", upper = 3, row.names = "a"), "a"),
    matrix(NA_real_, 1L, 2L))
})

test_that("model command dispatches only explicit passive local bindings", {
  e <- new.env(parent = baseenv())
  e$m <- stats::lm(mpg ~ wt, data = datasets::mtcars)
  e$n <- stats::lm(mpg ~ hp, data = datasets::mtcars)
  e$wrong <- 3
  delayedAssign("pending", stop("forced model promise"), assign.env = e)
  makeActiveBinding("active", function() stop("called active model"), e)
  cfg <- viewer_feature_cfg()
  local_mocked_bindings(.tui_panel = function(lines, title, config, formatter, styled) formatter(100L))
  result <- .models_command(c("m", "n"), e, cfg)
  expect_true(any(grepl("COEFFICIENT COMPARISON", result$lines, fixed = TRUE)))
  expect_error(.models_command("wrong", e, cfg), "lm, glm or fixest")
  expect_error(.models_command("pending", e, cfg), "ordinary local bindings")
  expect_error(.models_command("active", e, cfg), "ordinary local bindings")
  expect_error(.models_command(character(), e, cfg), "one to eight")
})
