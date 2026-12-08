#' Describe Safe Value Rows for a Preview
#' @param x The inspected value.
#' @param slice Positions in dimensions 3 and higher; NULL selects the first slice.
#' @return A list describing table rows, vector elements, or bounded summary text.
#' @noRd
.explorer_preview_spec <- function(x, slice = NULL) {
  raw <- .explorer_raw(x)
  dims <- attr(x, "dim", exact = TRUE)
  dataframe <- is.list(x) && !isS4(x) && inherits(x, "data.frame")
  array <- !dataframe && !isS4(x) && (is.atomic(raw) || is.list(raw)) && length(dims) > 0L
  kind <- if (dataframe || (array && length(dims) >= 2L)) "table"
    else if (.explorer_leaf(x) || array) "vector" else "text"
  count <- if (dataframe) base::.row_names_info(x, 2L) else
    if (kind == "table") dims[[1L]] else if (kind == "vector") length(raw) else 0L
  columns <- if (dataframe) lapply(raw, .explorer_raw) else NULL
  dn <- attr(x, "dimnames", exact = TRUE)
  names <- if (dataframe) attr(x, "names", exact = TRUE) else
    if (array && length(dn)) dn[[if (kind == "table") 2L else 1L]] else attr(x, "names", exact = TRUE)
  row_names <- if (dataframe) {
    rn <- base::.row_names_info(x, 0L)
    if (length(rn) == 2L && is.na(rn[[1L]])) NULL else rn
  } else if (kind == "table" && length(dn)) dn[[1L]] else NULL
  # Keep the original underlying storage, not a copied matrix slice.
  extra <- if (array && length(dims) > 2L) dims[-c(1L, 2L)] else NULL
  if (length(extra) && any(extra == 0L)) count <- 0L
  out <- list(kind = kind, raw = raw, count = count,
    columns = if (dataframe) length(raw) else if (kind == "table") dims[[2L]] else 1L,
    dataframe = dataframe, values = columns, names = names, row_names = row_names,
    classes = if (dataframe) lapply(raw, function(v) {
      cls <- attr(v, "class", exact = TRUE)
      if (is.null(cls)) typeof(v) else cls
    }) else NULL,
    templates = if (dataframe) lapply(raw, .explorer_template) else .explorer_template(x),
    base_offset = 0, array_extra = extra,
    array_slice = if (length(extra)) as.integer(extra > 0L) else NULL,
    array_dimnames = if (length(extra)) dn else NULL)
  if (!is.null(slice)) out <- .explorer_array_set_slice(out, slice)
  stopifnot("preview kind must be recognized" = out$kind %in% c("table", "vector", "text"),
    "preview row count must be nonnegative" = .is_count(out$count),
    "preview column count must be nonnegative" = .is_count(out$columns))
  out
}

#' Select an Array Slice by Updating Its Offset, Not Its Stored Values
#' @param spec Existing preview descriptor.
#' @param slice Positions in dimensions 3 and higher.
#' @return Descriptor sharing the original underlying storage with a new offset.
#' @noRd
.explorer_array_set_slice <- function(spec, slice) {
  extra <- spec$array_extra
  stopifnot("slice must give one valid position per extra dimension" =
    length(extra) > 0L && is.numeric(slice) && length(slice) == length(extra) && !anyNA(slice) &&
    all(slice == trunc(slice) & slice >= as.integer(extra > 0L) & slice <= extra))
  spec$array_slice <- as.integer(slice)
  # R is column-major. Double strides avoid integer overflow for long arrays.
  spec$base_offset <- if (spec$count && spec$columns && all(extra > 0L)) {
    strides <- cumprod(c(1, as.double(extra)))[seq_along(extra)]
    as.double(spec$count) * spec$columns * sum((slice - 1) * strides)
  } else 0
  stopifnot("slice offset must identify underlying storage" =
    is.finite(spec$base_offset) && spec$base_offset >= 0 &&
    (!spec$count || !spec$columns || spec$base_offset + as.double(spec$count) * spec$columns <= length(spec$raw)))
  spec
}

#' Reuse a Preview Descriptor Until Its Array Slice Changes
#' @param node Explorer node.
#' @return Cached descriptor for the current slice.
#' @noRd
.explorer_preview_cached <- function(node) {
  spec <- node$cache$preview_spec
  if (is.null(spec) || (!is.null(node$array_slice) && !identical(node$array_slice, spec$array_slice))) {
    spec <- if (is.null(spec)) .explorer_preview_spec(node$value, node$array_slice) else
      .explorer_array_set_slice(spec, node$array_slice)
    node$cache$preview_spec <- spec
    # Row indices and profiles are meaningful only within one slice. Keep
    # the user's filter and sort settings, but not results from an old slice.
    node$cache$preview_query <- NULL
    node$cache$preview_matches <- NULL
    node$cache$preview_order_key <- NULL
    node$cache$preview_order <- NULL
    node$cache$profiles <- NULL
  }
  spec
}

#' Label the Current Array Slice and Selected Dimension
#' @param spec Preview descriptor for an array.
#' @param axis Selected extra dimension (one-based relative to dimension 3).
#' @return One terminal-safe heading, with the selected dimension first.
#' @noRd
.explorer_array_heading <- function(spec, axis = 1L) {
  if (any(spec$array_extra == 0L)) return("No slices: an extra dimension has length zero.")
  stopifnot("axis must identify an extra dimension" = .is_count(axis, 1L) && axis <= length(spec$array_extra))
  dn <- spec$array_dimnames
  axis_names <- names(dn)
  labels <- vapply(c(axis, setdiff(seq_along(spec$array_extra), axis)), function(i) {
    d <- i + 2L
    pos <- spec$array_slice[[i]]
    name <- if (length(axis_names) >= d && !is.na(axis_names[[d]]) && nzchar(axis_names[[d]]))
      .explorer_text(axis_names[[d]]) else ""
    value <- if (length(dn) >= d && length(dn[[d]]) >= pos) dn[[d]][[pos]] else NULL
    paste0(if (i == axis) "*", "d", d, " ", pos, "/", spec$array_extra[[i]],
      if (nzchar(name)) paste0(" ", name),
      if (length(value) && !is.na(value) && nzchar(value)) paste0(" (", .explorer_text(value), ")"))
  }, character(1L))
  out <- paste0("Slice: ", paste(labels, collapse = " | "))
  stopifnot("slice heading must be nonmissing text" = .is_text(out))
  out
}

#' Format Primitive Values Without Custom Method Dispatch
#' @param x Selected atomic values.
#' @param template Known factor or Date template, or NULL.
#' @return Safe, nonmissing strings, one per selected value.
#' @noRd
.explorer_preview_atom <- function(x, template = NULL) {
  stopifnot("values must be ordinary atomic values" = !isS4(x) && (is.atomic(x) || is.null(x)),
    "template must be a list or NULL" = is.null(template) || is.list(template))
  attributes(x) <- NULL
  count <- length(x)
  index <- NULL
  if (count > 1L && anyDuplicated(x)) {
    values <- unique(x)
    index <- match(x, values)
    x <- values
  }
  if (!is.null(template) && identical(template$class, "factor")) {
    labels <- rep(NA_character_, length(x))
    valid <- !is.na(x) & is.finite(x) & x == trunc(x) & x >= 1L & x <= length(template$levels)
    labels[valid] <- template$levels[x[valid]]
    out <- encodeString(labels, quote = '"')
  } else if (!is.null(template) && identical(template$class, "Date")) {
    # Invalid/nonfinite dates can warn during the base integer conversion.
    # Their missing display labels are normalized below without changing options.
    out <- tryCatch(suppressWarnings(base::format.Date(structure(x, class = "Date"), format = "%Y-%m-%d")),
      error = function(e) formatC(x, digits = 6L, format = "g", width = 1L))
  } else if (is.character(x)) out <- encodeString(x, quote = '"')
  else if (typeof(x) == "double") out <- formatC(x, digits = 6L, format = "g", width = 1L)
  else if (typeof(x) == "complex") out <- ifelse(is.na(x), "NA", paste0(
    formatC(Re(x), digits = 6L, format = "g", width = 1L),
    ifelse(Im(x) < 0, "", "+"), formatC(Im(x), digits = 6L, format = "g", width = 1L), "i"))
  else out <- as.character(x)
  out[is.na(out)] <- "NA"
  out <- .explorer_text(out)
  if (!is.null(index)) out <- out[index]
  stopifnot("formatted values must be safe and aligned" = is.character(out) &&
    !anyNA(out) && length(out) == count)
  out
}

#' Format Selected Rows of One Safe Preview Column
#' @param spec Preview descriptor.
#' @param column Column number, one for a vector.
#' @param indices Original row or element indices.
#' @return One safe string for each selected row.
#' @noRd
.explorer_preview_column <- function(spec, column, indices) {
  stopifnot("descriptor must contain value rows" = spec$kind %in% c("table", "vector"),
    "column must identify a preview column" = .is_count(column, 1L) && column <= spec$columns,
    "indices must identify original rows" = is.numeric(indices) && !anyNA(indices) &&
      all(indices >= 1L & indices <= spec$count))
  if (!length(indices)) return(character())
  if (!spec$dataframe) {
    positions <- if (spec$kind == "vector") indices else
      spec$base_offset + as.double(column - 1L) * spec$count + indices
    selected <- spec$raw[positions]
    out <- if (is.list(selected)) .explorer_text(vapply(selected, .explorer_brief, character(1L), items = 1L)) else
      .explorer_preview_atom(selected, spec$templates)
  } else {
    value <- spec$values[[column]]
    template <- spec$templates[[column]]
    dims <- attr(value, "dim", exact = TRUE)
    if (!isS4(value) && is.atomic(value) && length(dims) >= 2L && dims[[1L]] == spec$count) {
      # A matrix/array column represents one compound cell per data-frame row.
      parts <- lapply(seq_len(prod(dims[-1L])), function(j)
        .explorer_preview_atom(value[(j - 1L) * spec$count + indices], template))
      out <- if (length(parts)) do.call(paste, c(parts, sep = ", ")) else rep("", length(indices))
    } else if (!isS4(value) && is.atomic(value)) {
      out <- .explorer_preview_atom(value[indices], template)
    } else {
      out <- vapply(indices, function(i) {
        selected <- tryCatch(if (isS4(value) || is.environment(value)) NULL else value[[i]],
          error = function(e) NULL)
        .explorer_brief(selected, 1L)
      }, character(1L))
    }
  }
  stopifnot("preview cells must be safe and aligned" = is.character(out) &&
    !anyNA(out) && length(out) == length(indices))
  out
}

#' Match Literal Preview Values in Bounded Formatting Chunks
#' @param spec Preview descriptor.
#' @param query Nonempty literal query.
#' @param candidates Optional original indices from a shorter previous query.
#' @param chunk Maximum candidate rows formatted together.
#' @return Original row or element indices whose safe value text matches.
#' @noRd
.explorer_preview_matches <- function(spec, query, candidates = NULL, chunk = 4096L) {
  stopifnot("descriptor must contain value rows" = spec$kind %in% c("table", "vector"),
    "query must be nonempty text" = .is_text(query),
    "candidate rows must be absent or numeric" = is.null(candidates) || is.numeric(candidates),
    "chunk must be positive" = .is_count(chunk, 1L))
  count <- if (is.null(candidates)) spec$count else length(candidates)
  starts <- if (count) seq.int(1L, count, by = chunk) else integer()
  matches <- lapply(starts, function(first) {
    positions <- seq.int(first, min(count, first + chunk - 1L))
    indices <- if (is.null(candidates)) positions else candidates[positions]
    matched <- rep(FALSE, length(indices))
    for (column in seq_len(spec$columns)) {
      pending <- which(!matched)
      if (!length(pending)) break
      text <- .explorer_preview_column(spec, column, indices[pending])
      distinct <- unique(text)
      matched[pending] <- stringi::stri_detect_fixed(distinct, query,
        opts_fixed = stringi::stri_opts_fixed(case_insensitive = TRUE))[match(text, distinct)]
    }
    indices[matched]
  })
  out <- if (length(matches)) unlist(matches, use.names = FALSE) else integer()
  stopifnot("matched rows must be ordered original indices" = is.numeric(out) &&
    !anyNA(out) && all(out >= 1L & out <= spec$count) && !is.unsorted(out, strictly = TRUE))
  out
}

#' Load a Bounded Page of Filtered Preview Values
#' @param node Active preview node.
#' @return Descriptor, original indices, counts and effective offset, or NULL
#'   for objects represented by bounded summary text.
#' @noRd
.explorer_preview_load <- function(node) {
  stopifnot("node must select Preview" = is.list(node) && identical(node$view, "preview"))
  spec <- node$cache$preview_spec
  if (is.null(spec) || (!is.null(node$array_slice) && !identical(node$array_slice, spec$array_slice)))
    spec <- .explorer_preview_cached(node)
  if (identical(spec$kind, "text")) return(NULL)
  matches <- NULL
  filter_column <- if (is.null(node$filter_column)) 0L else node$filter_column
  if (nzchar(node$query)) {
    previous <- node$cache$preview_query
    same_column <- identical(node$cache$preview_filter_column, filter_column)
    if (same_column && identical(previous, node$query)) matches <- node$cache$preview_matches else {
      candidates <- if (same_column && !is.null(previous) && nzchar(previous) && startsWith(node$query, previous))
        node$cache$preview_matches else NULL
      matches <- if (filter_column > 0L) .table_column_matches(spec, filter_column, node$query) else
        .explorer_preview_matches(spec, node$query, candidates)
      node$cache$preview_filter_column <- filter_column
      node$cache$preview_query <- node$query
      node$cache$preview_matches <- matches
    }
  }
  sort_column <- if (is.null(node$sort_column)) 0L else node$sort_column
  if (sort_column > 0L && spec$kind == "table") {
    key <- list(node$query, filter_column, sort_column, node$sort_desc)
    if (!identical(node$cache$preview_order_key, key)) {
      node$cache$preview_order <- .table_order(spec, sort_column, isTRUE(node$sort_desc), matches)
      node$cache$preview_order_key <- key
    }
    matches <- node$cache$preview_order
  }
  indexed <- nzchar(node$query) || sort_column > 0L
  matched <- if (indexed) length(matches) else spec$count
  offset <- min(node$offset, max(0L, matched - 1L))
  positions <- if (matched) offset + seq_len(min(node$limit, matched - offset)) else integer()
  out <- list(spec = spec, total = spec$count, matched = matched, offset = offset,
    indices = if (indexed) matches[positions] else positions,
    column_offset = if (is.null(node$column_offset)) 0L else node$column_offset,
    sort_column = sort_column, sort_desc = isTRUE(node$sort_desc), filter_column = filter_column)
  stopifnot("loaded preview rows must be bounded" = length(out$indices) <= node$limit &&
    all(out$indices >= 1L & out$indices <= out$total))
  out
}

#' Label Original Table Rows Without Renumbering Filter Results
#' @param spec Preview descriptor.
#' @param indices Original row indices.
#' @return Original positions with custom row labels when present.
#' @noRd
.explorer_preview_labels <- function(spec, indices) {
  stopifnot("indices must be numeric" = is.numeric(indices) && !anyNA(indices))
  positions <- formatC(indices, format = "f", digits = 0L, width = 1L)
  out <- positions
  if (!is.null(spec$row_names) && length(indices)) {
    labels <- as.character(spec$row_names[indices])
    custom <- !is.na(labels) & nzchar(labels) & labels != positions
    out[custom] <- paste0(positions[custom], ": ", .explorer_text(labels[custom]))
  }
  stopifnot("row labels must align with original positions" = is.character(out) &&
    !anyNA(out) && length(out) == length(indices))
  out
}

#' Format Bounded Table Rows with Their Original Identifiers
#' @param selection Loaded preview page.
#' @param width Content width.
#' @param max_columns Maximum visible columns.
#' @return Table heading, body and displayed-column scope.
#' @noRd
.explorer_preview_table <- function(selection, width, max_columns = 8L) {
  stopifnot("selection must contain table rows" = selection$spec$kind == "table",
    "width must be positive" = .is_count(width, 1L),
    "maximum columns must be positive" = .is_count(max_columns, 1L))
  spec <- selection$spec
  if (length(spec$array_extra) && any(spec$array_extra == 0L))
    return("(No slices: an extra dimension has length zero.)")
  if (!spec$columns) return(c("(No columns)", paste0(spec$count, " rows; 0 columns.")))
  indices <- selection$indices
  row_labels <- .explorer_preview_labels(spec, indices)
  row_width <- min(max(5L, nchar(as.character(spec$count)), .panel_cells(row_labels)),
    max(5L, width %/% 3L))
  start <- min(max(0L, spec$columns - 1L), if (is.null(selection$column_offset)) 0L else selection$column_offset)
  nc <- min(max_columns, spec$columns - start, max(1L, (width - row_width - 1L) %/% 10L))
  columns <- start + seq_len(nc)
  labels <- if (is.null(spec$names)) {
    if (length(spec$array_extra)) paste0("[,", columns, "]") else paste0("V", columns)
  } else spec$names[columns]
  labels[is.na(labels)] <- "<NA>"
  labels <- .explorer_text(labels)
  sorted <- match(selection$sort_column, columns, nomatch = 0L)
  if (length(sorted) && sorted) labels[[sorted]] <- paste0(labels[[sorted]], if (isTRUE(selection$sort_desc)) " v" else " ^")
  cell_width <- max(4L, (width - row_width - 1L) %/% max(1L, nc) - 1L)
  heading <- paste0(.explorer_fit("Row", row_width), " ",
    paste(.explorer_fit(labels, cell_width), collapse = " "))
  values <- lapply(columns, function(j)
    .explorer_fit(.explorer_preview_column(spec, j, indices), cell_width))
  body <- if (length(indices)) paste0(.explorer_fit(row_labels, row_width), " ",
    if (length(values)) do.call(paste, c(values, sep = " ")) else "") else "(No matching rows)"
  out <- c(heading, body, paste0("Showing ", length(indices), " of ", spec$count,
    " rows; columns ", if (nc) start + 1L else 0L, "-", start + nc, " of ", spec$columns,
    if (isTRUE(selection$filter_column > 0L)) paste0(". Filter: column ", selection$filter_column, ".") else ". Filters check all columns."))
  stopifnot("table output must contain safe text" = is.character(out) && !anyNA(out))
  out
}
