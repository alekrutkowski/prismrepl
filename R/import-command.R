#' Map supported local data formats to their native or optional readers.
#' @return Named extension-to-reader vector.
#' @noRd
.import_readers <- function() c(csv = "data.table::fread", tsv = "data.table::fread",
  tab = "data.table::fread", psv = "data.table::fread", xlsx = "openxlsx2::read_xlsx",
  xlsm = "openxlsx2::read_xlsx", xls = "readxl::read_xls", ods = "readODS::read_ods",
  rds = "base::readRDS", rda = "base::load", rdata = "base::load", txt = "base::readLines",
  log = "base::readLines", json = "jsonlite::read_json", xml = "xml2::read_xml",
  yml = "yaml::read_yaml", yaml = "yaml::read_yaml", toml = "RcppTOML::parseTOML",
  dta = "haven::read_dta", sav = "haven::read_sav", zsav = "haven::read_sav",
  por = "haven::read_por", sas7bdat = "haven::read_sas", xpt = "haven::read_xpt",
  parquet = "arrow::read_parquet", feather = "arrow::read_ipc_file", fst = "fst::read_fst",
  qs2 = "qs2::qs_read", qdata = "qs2::qd_read", dbf = "foreign::read.dbf")

#' Split pasted local paths without interpreting Windows backslashes.
#' @param text Literal command remainder. Quote ambiguous filenames; newlines also separate paths.
#' @return Nonempty vector of literal paths.
#' @noRd
.import_paths <- function(text) {
  stopifnot("paste at least one local data file path" = .is_text(text))
  ext <- paste(c(names(.import_readers()), "qs"), collapse = "|")
  suffix <- paste0("(?i)\\.(?:", ext, ")(?:\\.(?:gz|bz2|xz))?(?=[[:space:]]|$)")
  lines <- trimws(strsplit(gsub("\r\n?", "\n", text), "\n", fixed = TRUE)[[1L]])
  lines <- lines[nzchar(lines)]
  split_line <- function(rest) {
    paths <- character()
    while (nzchar(rest)) {
      first <- substr(rest, 1L, 1L)
      if (first %in% c('"', "'", "`")) {
        end <- regexpr(first, substring(rest, 2L), fixed = TRUE)[[1L]]
        stopifnot("unclosed quoted import path" = end > 0L)
        end <- end + 1L
        path <- substr(rest, 2L, end - 1L)
        stopifnot("separate quoted paths with whitespace" = end == nchar(rest) ||
          grepl("^[[:space:]]", substring(rest, end + 1L)))
      } else {
        # Keep spaces within a path. Multiple unquoted paths on one line
        # are split at a recognized suffix; quote ambiguous filenames.
        match <- regexpr(suffix, rest, perl = TRUE)
        end <- if (match[[1L]] > 0L) match[[1L]] + attr(match, "match.length") - 1L else nchar(rest)
        path <- substr(rest, 1L, end)
      }
      stopifnot("file paths must be nonempty and contain no control characters" = .is_text(path) &&
        !stringi::stri_detect_regex(path, "\\p{Cc}"))
      paths <- c(paths, path)
      rest <- trimws(substring(rest, end + 1L))
    }
    paths
  }
  paths <- unlist(lapply(lines, split_line), use.names = FALSE)
  stopifnot("import must identify at least one path" = is.character(paths) && length(paths) > 0L)
  paths
}

#' Normalize local paths and identify the original format.
#' @param path Literal file path.
#' @return Path, object name and reader descriptor.
#' @noRd
.import_file <- function(path) {
  stopifnot("path must be nonempty" = .is_text(path),
    "import accepts local paths only" = !grepl("^[[:alpha:]][[:alnum:]+.-]*://", path))
  path <- path.expand(path)
  if (.Platform$OS.type == "windows" || (!file.exists(path) && grepl("\\\\", path)))
    path <- gsub("\\", "/", path, fixed = TRUE)
  name <- basename(path)
  suffix <- tolower(tools::file_ext(name))
  compressed <- suffix %in% c("gz", "bz2", "xz")
  extension <- if (compressed) tolower(tools::file_ext(tools::file_path_sans_ext(name))) else suffix
  if (identical(extension, "qs"))
    stop("Legacy .qs files require the archived qs package with R 4.5 or earlier. ",
      "Convert to .rds or .qs2 before importing: ", name, call. = FALSE)
  readers <- .import_readers()
  if (!extension %in% names(readers)) stop("Unsupported data format: ", name, call. = FALSE)
  if (compressed && !extension %in% c("csv", "tsv", "tab", "psv", "txt", "log", "rds", "rda", "rdata", "dta", "sav", "zsav", "por", "sas7bdat", "xpt"))
    stop("Decompress this file first: ", name, call. = FALSE)
  if (compressed && suffix == "xz" && extension %in% c("csv", "tsv", "tab", "psv"))
    stop("Decompress .xz delimited files first.", call. = FALSE)
  list(path = path, name = name, extension = extension,
    reader = unname(readers[[extension]]), compressed = compressed)
}

#' Construct literal import expressions, never interpreting input as R code.
#' @param text Pasted local paths.
#' @param occupied Existing names which should not be overwritten.
#' @return List of descriptors and assignment language objects.
#' @noRd
.import_plan <- function(text, occupied = character()) {
  stopifnot("occupied names must be character" = is.character(occupied) && !anyNA(occupied))
  files <- lapply(.import_paths(text), .import_file)
  names <- make.unique(c(unique(occupied), vapply(files, `[[`, character(1L), "name")))
  names <- utils::tail(names, length(files))
  calls <- Map(function(file, name) {
    path <- file$path
    parts <- strsplit(file$reader, "::", fixed = TRUE)[[1L]]
    fun <- as.call(list(as.name("::"), as.name(parts[[1L]]), as.name(parts[[2L]])))
    rhs <- switch(file$extension,
      csv = , tsv = , tab = , psv = {
        extra <- if (file$extension %in% c("tsv", "tab")) list(sep = "\t") else
          if (file$extension == "psv") list(sep = "|") else list()
        as.call(c(list(fun, file = path), extra, list(data.table = TRUE)))
      },
      xlsx = , xlsm = substitute(base::local({
        # Load the workbook once, including chart tabs, which are excluded from
        # the data import. Reading each sheet from the path would reload it.
        wb <- openxlsx2::wb_load(PATH)
        sheets <- unname(openxlsx2::wb_get_sheet_names(wb))
        charts <- which(wb$is_chartsheet[openxlsx2::wb_get_order(wb)])
        sheets <- sheets[setdiff(seq_along(sheets), charts)]
        stats::setNames(lapply(sheets, function(sheet) {
          x <- openxlsx2::read_xlsx(wb, sheet = sheet)
          if (is.null(x)) return(data.table::data.table())
          data.table::setDT(x)
          x
        }), sheets)
      }), list(PATH = path)),
      txt = , log = substitute(base::readLines(PATH, warn = FALSE), list(PATH = path)),
      json = substitute(jsonlite::read_json(PATH, simplifyVector = FALSE), list(PATH = path)),
      xml = substitute(base::local({doc <- xml2::read_xml(PATH, options = c("NONET", "NOBLANKS"));
        xml2::as_list(doc, ns = xml2::xml_ns(doc))}), list(PATH = path)),
      yml = , yaml = substitute(yaml::read_yaml(PATH, eval.expr = FALSE), list(PATH = path)),
      toml = substitute(RcppTOML::parseTOML(PATH, fromFile = TRUE), list(PATH = path)),
      rda = , rdata = substitute(base::local({e <- base::new.env(parent = base::emptyenv());
        base::load(PATH, envir = e); base::as.list(e, all.names = TRUE)}), list(PATH = path)),
      as.call(list(fun, path)))
    as.call(list(as.name("<-"), as.name(name), rhs))
  }, files, names)
  out <- list(files = files, names = names, calls = unname(calls))
  stopifnot("each input must produce a unique assignment" = length(out$calls) == length(out$files) && !anyDuplicated(out$names))
  out
}

#' Identify all reader namespaces needed by an import plan.
#' @param files File descriptors from .import_plan().
#' @return Unique non-base package names, without loading any packages.
#' @noRd
.import_packages <- function(files) {
  packages <- sub("::.*$", "", vapply(files, `[[`, character(1L), "reader"))
  if (any(vapply(files, function(x) x$extension %in% c("xlsx", "xlsm"), logical(1L))))
    packages <- c(packages, "data.table")
  if (any(vapply(files, function(x) x$compressed && startsWith(x$reader, "data.table::"), logical(1L))))
    packages <- c(packages, "R.utils")
  setdiff(packages, "base")
}

#' Run a batch of imports using the normal evaluation pipeline.
#' @param text Literal command arguments.
#' @param state Console session.
#' @param envir Evaluation environment.
#' @return Evaluation result invisibly.
#' @noRd
.import_command <- function(text, state, envir) {
  plan <- .import_plan(text, ls(envir, all.names = TRUE))
  paths <- vapply(plan$files, `[[`, character(1L), "path")
  missing <- paths[!file.exists(paths) | dir.exists(paths)]
  if (length(missing)) stop("Data file not found: ", paste(missing, collapse = "; "), call. = FALSE)
  packages <- .import_packages(plan$files)
  absent <- packages[!vapply(packages, requireNamespace, logical(1L), quietly = TRUE)]
  if (length(absent)) stop("Install optional import packages first: ", paste(absent, collapse = ", "), call. = FALSE)
  # Refuse to overwrite even if a package load hook created a binding.
  stopifnot("a destination binding already exists; retry the import" =
    !any(vapply(plan$names, exists, logical(1L), envir = envir, inherits = FALSE)))
  code <- vapply(plan$calls, function(call) paste(deparse(call, width.cutoff = 100L, backtick = TRUE), collapse = "\n"), character(1L))
  .emit(code, "output", state$config)
  call <- if (length(plan$calls) == 1L) plan$calls[[1L]] else as.call(c(list(as.name("{")), plan$calls))
  .command_evaluate(call, state, envir)
}

#' Prepare a paste-ready import command without consulting the clipboard.
#' @param config Console configuration.
#' @return A command draft using the preferred prefix.
#' @noRd
.import_draft <- function(config) {
  stopifnot("config must be a configuration" = inherits(config, "prismrepl_config"))
  out <- paste0(.command_prefix(config), "import ")
  stopifnot("input limit is too small to stage an import" = nchar(out, type = "bytes") <= config$max_paste)
  out
}
