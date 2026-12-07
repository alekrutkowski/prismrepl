#' Align numeric confidence bounds to coefficient names.
#' @param intervals Matrix or data frame of lower and upper confidence bounds,
#'   with coefficient names as row names; NULL when unavailable.
#' @param terms Coefficient names in display order.
#' @return Numeric matrix with one row per term and two columns.
#' @noRd
.model_interval_rows <- function(intervals, terms) {
  stopifnot("terms must be nonmissing coefficient names" = is.character(terms) && !anyNA(terms))
  out <- matrix(NA_real_, nrow = length(terms), ncol = 2L)
  # fixest::confint returns a data frame in recent releases, while base R
  # and some older versions return matrices. Accept both without coercing
  # nonnumeric columns or assigning unnamed rows to the wrong coefficient.
  if (is.data.frame(intervals)) intervals <- as.matrix(intervals)
  if (is.matrix(intervals) && is.numeric(intervals) && ncol(intervals) >= 2L &&
      !is.null(rownames(intervals)) && length(terms)) {
    index <- match(terms, rownames(intervals))
    found <- which(!is.na(index))
    if (length(found)) out[found, ] <- intervals[index[found], 1:2, drop = FALSE]
  }
  stopifnot("confidence bounds must align with coefficient rows" =
    is.numeric(out) && identical(dim(out), c(length(terms), 2L)))
  out
}

#' Collect regression statistics once for an explicitly requested model view.
#' @param model A fitted lm, glm, or fixest model.
#' @param name Display name of the binding.
#' @return Model metadata, coefficients and 95 percent confidence intervals.
#' @noRd
.model_summary <- function(model, name) {
  stopifnot("model must be an lm, glm or fixest fit" = inherits(model, c("lm", "glm", "fixest")),
    "model name must be nonempty" = .is_text(name))
  fixed <- inherits(model, "fixest")
  generalized <- inherits(model, "glm")
  safe <- function(expr) tryCatch(as.numeric(expr)[1L], error = function(e) NA_real_)
  if (fixed) {
    stopifnot("install fixest to inspect fixest models" = requireNamespace("fixest", quietly = TRUE))
    table <- fixest::coeftable(model)
    intervals <- tryCatch(stats::confint(model, level = 0.95), error = function(e) NULL)
    r2 <- safe(fixest::r2(model, "r2"))
    adj <- safe(fixest::r2(model, "ar2"))
  } else {
    sm <- summary(model)
    table <- sm$coefficients
    r2 <- if (generalized) NA_real_ else safe(sm$r.squared)
    adj <- if (generalized) NA_real_ else safe(sm$adj.r.squared)
    intervals <- NULL
  }
  stopifnot("model must provide an estimate and standard error table" = is.matrix(table) && ncol(table) >= 2L)
  terms <- rownames(table)
  if (is.null(terms)) terms <- if (nrow(table)) paste0("Term ", seq_len(nrow(table))) else character()
  estimate <- table[, 1L]; se <- table[, 2L]
  if (!fixed) {
    critical <- if (ncol(table) >= 3L && grepl("^t", colnames(table)[3L], ignore.case = TRUE))
      stats::qt(0.975, df = stats::df.residual(model)) else stats::qnorm(0.975)
    intervals <- cbind(estimate - critical * se, estimate + critical * se)
    rownames(intervals) <- terms
  }
  interval <- .model_interval_rows(intervals, terms)
  coef <- data.frame(term = terms, estimate = as.numeric(estimate), se = as.numeric(se),
    statistic = if (ncol(table) >= 3L) as.numeric(table[, 3L]) else rep(NA_real_, nrow(table)),
    p = if (ncol(table) >= 4L) as.numeric(table[, 4L]) else rep(NA_real_, nrow(table)),
    lower = interval[, 1L], upper = interval[, 2L], stringsAsFactors = FALSE)
  out <- list(name = name, class = class(model)[1L], coefficients = coef,
    formula = tryCatch(paste(deparse(stats::formula(model)), collapse = " "), error = function(e) "Unavailable"),
    metrics = c(N = safe(stats::nobs(model)), `R-squared` = r2, `Adjusted R-squared` = adj,
      AIC = safe(stats::AIC(model)), BIC = safe(stats::BIC(model)), `Residual df` = safe(stats::df.residual(model))),
    note = if (fixed) "fixest confidence intervals and covariance defaults" else
      if (generalized) paste("Wald intervals;", model$family$family, "/", model$family$link) else "Classical t intervals")
  stopifnot("summary must preserve coefficient rows" = nrow(out$coefficients) == nrow(table))
  out
}

#' Render cached regression summaries in a width-aware comparison panel.
#' @param models List of collected model summaries.
#' @param width Terminal content width.
#' @param config Console configuration.
#' @return Panel lines and optional record positions.
#' @noRd
.model_lines <- function(models, width, config) {
  number <- function(x) ifelse(is.na(x), "-", formatC(x, digits = 5L, format = "g", width = 1L))
  pvalue <- function(x) ifelse(is.na(x), "-", ifelse(x < 0.001, "<0.001", formatC(x, digits = 3L, format = "f")))
  heading <- function(x) style_text(.safe_text(x), "accent", config$theme, config$color)
  labels <- make.unique(c("metric", "term", vapply(models, `[[`, character(1L), "name")))[-c(1L, 2L)]
  metrics <- data.frame(metric = names(models[[1L]]$metrics), stringsAsFactors = FALSE)
  for (i in seq_along(models)) metrics[[labels[[i]]]] <- number(models[[i]]$metrics)
  lines <- c(heading("MODEL FIT"), .table_format(metrics, width)$lines)
  if (length(models) > 1L) {
    terms <- unique(unlist(lapply(models, function(m) m$coefficients$term), use.names = FALSE))
    comparison <- data.frame(term = terms, stringsAsFactors = FALSE)
    for (i in seq_along(models)) {
      d <- models[[i]]$coefficients; idx <- match(terms, d$term)
      comparison[[labels[[i]]]] <- ifelse(is.na(idx), "-", paste0(number(d$estimate[idx]), " (", number(d$se[idx]), ")"))
    }
    lines <- c(lines, "", heading("COEFFICIENT COMPARISON: estimate (standard error)"),
      if (length(terms)) .table_format(comparison, width)$lines else "No estimated coefficients.",
      "Check outcomes, units, samples and covariance estimators before comparing models.")
  }
  for (m in models) {
    d <- m$coefficients
    values <- data.frame(term = d$term, estimate = number(d$estimate), SE = number(d$se),
      statistic = number(d$statistic), p = pvalue(d$p),
      `95% CI` = if (nrow(d)) paste0("[", number(d$lower), ", ", number(d$upper), "]") else character(), check.names = FALSE)
    detail <- if (nrow(values)) .table_format(values, width)$lines else "No estimated coefficients."
    lines <- c(lines, "", heading(paste0(m$name, " [", m$class, "]")), .safe_text(m$formula),
      .safe_text(m$note), detail)
  }
  list(lines = lines, records = NULL)
}

#' Open one or more fitted regression models by ordinary local binding name.
#' @param args Model names.
#' @param envir Current workspace.
#' @param config Console configuration.
#' @return Invisible viewer result.
#' @noRd
.models_command <- function(args, envir, config) {
  args <- unique(args)
  stopifnot("provide one to eight model names: :models NAME [NAME ...]" = length(args) >= 1L && length(args) <= 8L,
    "models must be ordinary local bindings" = all(binding_info(envir, args) == "value"))
  models <- lapply(args, function(name) .model_summary(get(name, envir, inherits = FALSE), name))
  .tui_panel(character(), "Regression models", config, formatter = function(width) .model_lines(models, width, config), styled = TRUE)
}
