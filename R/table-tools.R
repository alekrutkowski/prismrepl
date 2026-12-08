#' Extract one ordinary sortable preview column without invoking custom methods.
#' @param spec Preview descriptor.
#' @param column One-based column number.
#' @return Atomic column, or NULL for unsupported compound values.
#' @noRd
.table_scalar_column <- function(spec, column) {
  if (spec$kind != "table" || column < 1L || column > spec$columns) return(NULL)
  if (!spec$dataframe) {
    if (!is.atomic(spec$raw)) return(NULL)
    return(spec$raw[spec$base_offset + as.double(column - 1L) * spec$count + seq_len(spec$count)])
  }
  value <- spec$values[[column]]
  if (isS4(value) || !is.atomic(value) || length(value) != spec$count ||
      !is.null(attr(value, "dim", exact = TRUE)) || "integer64" %in% spec$classes[[column]]) return(NULL)
  if (!is.null(attributes(value))) attributes(value) <- NULL
  value
}

#' Sort original row indices using base R's compiled radix ordering.
#' @param spec Table preview descriptor.
#' @param column Sort column number.
#' @param decreasing Sort descending.
#' @param candidates Optional filtered original row indices.
#' @return Ordered original indices. The inspected table remains untouched.
#' @noRd
.table_order <- function(spec, column, decreasing = FALSE, candidates = NULL) {
  value <- .table_scalar_column(spec, column)
  stopifnot("only scalar logical, numeric or character columns can be sorted" =
    !is.null(value) && typeof(value) %in% c("logical", "integer", "double", "character"))
  if (!is.null(candidates)) value <- value[candidates]
  index <- order(value, decreasing = decreasing, na.last = TRUE, method = "radix")
  out <- if (is.null(candidates)) index else candidates[index]
  stopifnot("sorting must retain the number of candidate rows" = length(out) == length(value))
  out
}

#' Filter one table column by a literal substring or a simple numeric predicate.
#' @param spec Table preview descriptor.
#' @param column Column number.
#' @param query Literal filter; numeric operators and is.na are also recognized.
#' @param chunk Maximum rows formatted together for literal filters.
#' @return Original row indices, in input order.
#' @noRd
.table_column_matches <- function(spec, column, query, chunk = 4096L) {
  value <- .table_scalar_column(spec, column)
  if (!is.null(value)) {
    if (query == "is.na") return(which(is.na(value)))
    if (query == "!is.na") return(which(!is.na(value)))
    predicate <- regmatches(query, regexec("^\\s*(>=|<=|==|!=|>|<)\\s*([+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?)\\s*$", query, perl = TRUE))[[1L]]
    if (length(predicate) && typeof(value) %in% c("integer", "double") &&
        (if (spec$dataframe) !"factor" %in% spec$classes[[column]] else
          !identical(spec$templates$class, "factor"))) {
      number <- as.numeric(predicate[[3L]])
      matched <- switch(predicate[[2L]], `>=` = value >= number, `<=` = value <= number,
        `==` = value == number, `!=` = value != number, `>` = value > number, `<` = value < number)
      return(which(matched))
    }
  }
  if (!spec$count) return(integer())
  out <- unlist(lapply(seq.int(1L, spec$count, by = chunk), function(first) {
    indices <- seq.int(first, min(spec$count, first + chunk - 1L))
    text <- .explorer_preview_column(spec, column, indices)
    indices[stringi::stri_detect_fixed(text, query,
      opts_fixed = stringi::stri_opts_fixed(case_insensitive = TRUE))]
  }), use.names = FALSE)
  stopifnot("filtered rows must be original positions" = is.numeric(out) && !anyNA(out))
  out
}

#' Calculate one column profile on demand, avoiding copies of the whole data frame.
#' @param spec Table descriptor.
#' @param column Column number.
#' @return One metadata row with missing counts and numeric summaries where applicable.
#' @noRd
.table_column_summary <- function(spec, column) {
  value <- .table_scalar_column(spec, column)
  label <- if (is.null(spec$names)) paste0("V", column) else spec$names[[column]]
  if (is.na(label)) label <- "<NA>"
  cls <- if (spec$dataframe) spec$classes[[column]] else if (!is.null(spec$templates))
    spec$templates$class else typeof(spec$raw)
  if (!length(cls)) cls <- typeof(spec$values[[column]])
  missing <- if (is.null(value)) NA_integer_ else sum(is.na(value))
  numeric <- !is.null(value) && typeof(value) %in% c("integer", "double") &&
    !any(cls %in% c("factor", "Date", "POSIXct", "POSIXlt", "integer64")) && length(value) > missing
  format <- function(x) if (length(x) && !is.na(x)) formatC(x, digits = 5L, format = "g", width = 1L) else "-"
  data.frame(column = .explorer_text(label), type = .explorer_text(paste(cls, collapse = "/")),
    missing = if (is.na(missing)) "-" else paste0(missing, " (", if (spec$count)
      formatC(100 * missing / spec$count, format = "f", digits = 1L) else "0.0", "%)"),
    min = if (numeric) format(min(value, na.rm = TRUE)) else "-",
    mean = if (numeric) format(mean(value, na.rm = TRUE)) else "-",
    max = if (numeric) format(max(value, na.rm = TRUE)) else "-", stringsAsFactors = FALSE)
}

#' Build and cache profiles only for the current column window.
#' @param node Explorer node.
#' @param spec Table descriptor.
#' @param width Available terminal width.
#' @return Display lines for up to eight columns.
#' @noRd
.table_summary_lines <- function(node, spec, width) {
  if (!spec$columns) return("No columns.")
  if (is.null(node$cache$profiles)) node$cache$profiles <- new.env(parent = emptyenv())
  first <- min(spec$columns, node$column_offset + 1L)
  columns <- seq.int(first, min(spec$columns, first + 7L))
  data <- do.call(rbind, lapply(columns, function(column) {
    key <- as.character(column)
    if (!exists(key, node$cache$profiles, inherits = FALSE))
      assign(key, .table_column_summary(spec, column), node$cache$profiles)
    get(key, node$cache$profiles, inherits = FALSE)
  }))
  c(.table_format(data, width)$lines, paste0(if (length(spec$array_extra)) "All rows in this slice; columns " else "All rows; columns ",
    first, "-", max(columns), " of ", spec$columns,
    ". h/l browse; m returns to data."))
}

#' Defer expensive preview filtering until the user presses Enter.
#' @param node Explorer node.
#' @return Whether preview work exceeds a conservative cell-count threshold.
#' @noRd
.table_defer_filter <- function(node) {
  if (node$view != "preview") return(FALSE)
  spec <- .explorer_preview_cached(node)
  spec$count * as.double(spec$columns) > 250000
}
