# Each fixture is local and small. Optional libraries are required only in the
# dedicated reader-validation jobs; ordinary checks report explicit skips.
require_reader <- function(package) {
  if (identical(Sys.getenv("PRISM_REQUIRE_IMPORT_READERS"), "1")) {
    if (!requireNamespace(package, quietly = TRUE)) stop("Reader validation requires ", package)
  } else skip_if_not_installed(package)
}
import_fixture <- function(path) {
  plan <- .import_plan(sprintf('"%s"', path))
  e <- new.env(parent = baseenv())
  eval(plan$calls[[1L]], envir = e)
  get(plan$names[[1L]], e, inherits = FALSE)
}

test_that("every declared file extension builds a literal assignment", {
  readers <- .import_readers()
  expect_setequal(names(readers), c("csv", "tsv", "tab", "psv", "xlsx", "xlsm", "xls", "ods",
    "rds", "rda", "rdata", "txt", "log", "json", "xml", "yml", "yaml", "toml", "dta",
    "sav", "zsav", "por", "sas7bdat", "xpt", "parquet", "feather", "fst", "qs2", "qdata", "dbf"))
  for (extension in names(readers)) {
    path <- paste0("C:\\Data with spaces\\file.", toupper(extension))
    p <- .import_plan(paste0('"', path, '"'))
    expect_identical(p$files[[1L]]$extension, extension)
    expect_identical(p$files[[1L]]$reader, unname(readers[[extension]]))
    expect_identical(p$calls[[1L]][[1L]], as.name("<-"))
    expect_identical(p$calls[[1L]][[2L]], as.name(p$names[[1L]]))
    expect_match(paste(deparse(p$calls[[1L]]), collapse = " "), unname(readers[[extension]]), fixed = TRUE)
  }
  expect_identical(.command_parse(':im "C:\\My Data\\a.csv" /tmp/b.rds')$raw,
    '"C:\\My Data\\a.csv" /tmp/b.rds')
  expect_identical(.import_paths('"C:\\a b.csv"\n/tmp/b.tsv\n`/tmp/c d.rds`'),
    c("C:\\a b.csv", "/tmp/b.tsv", "/tmp/c d.rds"))
  expect_identical(.import_paths("\\\\server\\share name\\a.csv /tmp/other.rds"),
    c("\\\\server\\share name\\a.csv", "/tmp/other.rds"))
  expect_error(.import_plan('"unclosed.csv'), "unclosed")
  expect_error(.import_plan('"a.csv"x'), "whitespace")
  expect_error(.import_plan("unknown.bin"), "Unsupported")
  expect_error(.import_plan("a.xlsx.gz"), "Decompress")
  expect_error(.import_plan("a.csv.xz"), "Decompress")
  expect_error(.import_plan("https://example.com/a.csv"), "local paths")
})

test_that("real import commands use the requested workspace and never overwrite existing names", {
  d <- withr::local_tempdir()
  paths <- file.path(d, c("data file.txt", "data.rds"))
  writeLines(c("one", "", "two"), paths[[1L]])
  saveRDS(list(x = 1:3), paths[[2L]])
  e <- new.env(parent = baseenv())
  assign("data file.txt", "keep", e)
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(color = FALSE, settings_file = NULL)
  state$last <- state$last_error <- NULL
  command <- paste(":im", paste(sprintf('"%s"', paths), collapse = " "))
  invisible(capture.output(.repl_command(command, state, e)))
  expect_identical(e$`data file.txt`, "keep")
  expect_identical(e$`data file.txt.1`, c("one", "", "two"))
  expect_identical(e$data.rds, list(x = 1:3))
  expect_identical(e$.Last.value, e$data.rds)
  expect_setequal(ls(e, all.names = TRUE), c(".Last.value", "data file.txt", "data file.txt.1", "data.rds"))
  before <- ls(e, all.names = TRUE)
  expect_error(.repl_command(paste0(':import "', paths[[1L]], '" "', file.path(d, "missing.txt"), '"'), state, e), "not found")
  expect_identical(ls(e, all.names = TRUE), before)
  expect_identical(e$.Last.value, e$data.rds)
})

test_that("base import formats preserve text, attributes, and isolated RData objects", {
  d <- withr::local_tempdir()
  for (extension in c("txt", "log", "txt.gz", "txt.bz2", "txt.xz")) {
    path <- file.path(d, paste0("data.", extension))
    con <- if (endsWith(path, ".gz")) gzfile(path, "wt") else if (endsWith(path, ".bz2")) bzfile(path, "wt") else
      if (endsWith(path, ".xz")) xzfile(path, "wt") else file(path, "wt")
    writeLines(c("one", "", "three"), con); close(con)
    expect_identical(import_fixture(path), c("one", "", "three"))
  }
  value <- structure(list(x = c(1, NA_real_), nested = list(a = TRUE)), note = "metadata")
  for (compression in c("gzip", "bzip2", "xz")) {
    suffix <- switch(compression, gzip = "gz", bzip2 = "bz2", xz = "xz")
    path <- file.path(d, paste0("value.rds.", suffix))
    saveRDS(value, path, compress = compression)
    expect_identical(import_fixture(path), value)
  }
  e <- new.env(parent = emptyenv()); e$x <- value; e$.hidden <- 42L
  for (extension in c("rda", "RData", "RData.gz")) {
    path <- file.path(d, paste0("value.", extension))
    save(list = c("x", ".hidden"), file = path, envir = e)
    got <- import_fixture(path)
    expect_identical(got$x, value)
    expect_identical(got$.hidden, 42L)
  }
})

test_that("delimited readers return data.tables with correct separator and values", {
  require_reader("data.table")
  d <- withr::local_tempdir()
  for (ext in c("csv", "tsv", "tab", "psv")) {
    sep <- switch(ext, csv = ",", tsv = "\t", tab = "\t", psv = "|")
    path <- file.path(d, paste0("data.", ext))
    writeLines(c(paste("id", "value", sep = sep), paste("1", "a b", sep = sep), paste("2", "c", sep = sep)), path)
    got <- import_fixture(path)
    expect_s3_class(got, "data.table")
    expect_equal(got$id, 1:2)
    expect_identical(got$value, c("a b", "c"))
  }
})

test_that("compressed delimited data use the same reader", {
  require_reader("data.table"); require_reader("R.utils")
  for (ext in c("csv.gz", "csv.bz2")) {
    path <- tempfile(fileext = paste0(".", ext))
    on.exit(unlink(path), add = TRUE)
    con <- if (endsWith(path, ".gz")) gzfile(path, "wt") else bzfile(path, "wt")
    writeLines(c("x,y", "1,2", "3,4"), con); close(con)
    expect_equal(import_fixture(path)$x, c(1, 3))
  }
})

test_that("JSON retains nested arrays, objects and nulls", {
  require_reader("jsonlite")
  path <- tempfile(fileext = ".json"); on.exit(unlink(path), add = TRUE)
  writeLines('{"items":[{"id":1,"value":null},{"id":2,"value":[3,4]}],"flag":true}', path)
  got <- import_fixture(path)
  expect_type(got$items, "list")
  expect_equal(got$items[[1L]]$id, 1)
  expect_null(got$items[[1L]]$value)
  expect_equal(unlist(got$items[[2L]]$value), c(3, 4))
  expect_true(got$flag)
})

test_that("XML retains child structure and element attributes", {
  require_reader("xml2")
  path <- tempfile(fileext = ".xml"); on.exit(unlink(path), add = TRUE)
  writeLines('<root code="BE"><item id="a">one</item><item id="b">two</item></root>', path)
  got <- import_fixture(path)
  expect_type(got, "list")
  expect_identical(attr(got$root, "code"), "BE")
  expect_identical(attr(got$root[[1L]], "id"), "a")
  expect_identical(attr(got$root[[2L]], "id"), "b")
})

test_that("both YAML extensions preserve nested mappings without evaluating expressions", {
  require_reader("yaml")
  for (ext in c("yml", "yaml")) {
    path <- tempfile(fileext = paste0(".", ext)); on.exit(unlink(path), add = TRUE)
    writeLines(c("outer:", "  value: 3", "  flag: true"), path)
    got <- import_fixture(path)
    expect_equal(got$outer$value, 3)
    expect_true(got$outer$flag)
  }
  plan <- .import_plan("example.yaml")
  expect_identical(as.list(plan$calls[[1L]][[3L]])$eval.expr, FALSE)
})

test_that("TOML is parsed as nested lists", {
  require_reader("RcppTOML")
  path <- tempfile(fileext = ".toml"); on.exit(unlink(path), add = TRUE)
  writeLines(c('[section]', 'name = "sample"', 'value = 3'), path)
  got <- import_fixture(path)
  expect_identical(got$section$name, "sample")
  expect_equal(got$section$value, 3)
})

test_that("Excel imports preflight both optional readers without loading them", {
  expect_setequal(.import_packages(.import_plan("a.xlsx")$files), c("openxlsx2", "data.table"))
  expect_setequal(.import_packages(.import_plan("a.xlsm b.csv.gz c.txt")$files),
    c("openxlsx2", "data.table", "R.utils"))
  expect_identical(.import_packages(.import_plan("a.txt b.rds")$files), character())
  expect_identical(.import_packages(.import_plan("a.xls")$files), "readxl")
})

test_that("single-sheet Excel files still return a named list of data.tables", {
  require_reader("openxlsx2"); require_reader("data.table")
  path <- tempfile(fileext = ".xlsx"); on.exit(unlink(path), add = TRUE)
  data <- data.frame(id = 1:3, label = c("a", "b", "c"))
  openxlsx2::write_xlsx(list(Observations = data), path)
  got <- import_fixture(path)
  expect_type(got, "list")
  expect_identical(names(got), "Observations")
  expect_s3_class(got[[1L]], "data.table")
  expect_equal(got[[1L]]$id, data$id)
  expect_identical(got[[1L]]$label, data$label)
})

test_that("all worksheets retain tab order, original names and typed cell values", {
  require_reader("openxlsx2"); require_reader("data.table")
  path <- testthat::test_path("fixtures", "workbook-sheets.xlsx")
  got <- import_fixture(path)
  expect_type(got, "list")
  expect_identical(names(got), c("Zeta data", "Caf\u00e9 & notes", "Empty", "Hidden data", "Headers only"))
  expect_true(all(vapply(got, data.table::is.data.table, logical(1L))))
  expect_equal(got[[1L]]$id, c(1, 2))
  expect_equal(got[[1L]]$value, c(12.5, NA_real_))
  expect_identical(got[[1L]]$text, c("alpha", "beta"))
  expect_identical(got[[1L]]$flag, c(TRUE, FALSE))
  expect_equal(got[[1L]]$day, as.Date(c("2026-01-02", "2026-01-03")))
  expect_identical(got[[2L]]$label, c("x", "y", "z"))
  expect_equal(dim(got[[3L]]), c(0L, 0L))
  expect_equal(got[[4L]]$hidden_value, c(9, 8))
  expect_equal(nrow(got[[5L]]), 0L)
  expect_identical(names(got[[5L]]), c("a", "b"))
})

test_that("Excel command imports multiple workbooks without overwriting or leaking temporaries", {
  require_reader("openxlsx2"); require_reader("data.table")
  d <- withr::local_tempdir()
  paths <- file.path(d, c("a workbook.xlsx", "second.xlsx"))
  openxlsx2::write_xlsx(list(First = data.frame(x = 1:2), Second = data.frame(y = 3:4)), paths[[1L]])
  openxlsx2::write_xlsx(list(Only = data.frame(z = 5:6)), paths[[2L]])
  e <- new.env(parent = baseenv())
  e$`a workbook.xlsx` <- "keep"
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(color = FALSE, settings_file = NULL)
  state$last <- state$last_error <- NULL
  command <- paste(":import", paste(sprintf('"%s"', paths), collapse = " "))
  invisible(capture.output(.repl_command(command, state, e)))
  expect_identical(e$`a workbook.xlsx`, "keep")
  expect_identical(names(e$`a workbook.xlsx.1`), c("First", "Second"))
  expect_equal(e$`a workbook.xlsx.1`$Second$y, 3:4)
  expect_identical(names(e$second.xlsx), "Only")
  expect_s3_class(e$second.xlsx$Only, "data.table")
  expect_equal(e$second.xlsx$Only$z, 5:6)
  # The normal evaluator retains the last assignment result in .Last.value.
  # All other workspace bindings must be exactly the requested destinations.
  expect_setequal(ls(e, all.names = TRUE),
    c(".Last.value", "a workbook.xlsx", "a workbook.xlsx.1", "second.xlsx"))
  expect_identical(e$.Last.value, e$second.xlsx)
})

test_that("legacy Excel reader uses a real xls fixture", {
  require_reader("readxl")
  path <- readxl::readxl_example("datasets.xls")
  expect_equal(import_fixture(path), readxl::read_xls(path))
})

test_that("ODS reader round trips a real spreadsheet", {
  require_reader("readODS")
  path <- tempfile(fileext = ".ods"); on.exit(unlink(path), add = TRUE)
  data <- data.frame(id = 1:3, label = c("a", "b", "c"))
  readODS::write_ods(data, path)
  got <- import_fixture(path)
  expect_equal(got$id, data$id)
  expect_identical(got$label, data$label)
})

test_that("Stata 15 and SPSS imports preserve labelled values and variable metadata", {
  require_reader("haven")
  d <- withr::local_tempdir()
  data <- data.frame(x = haven::labelled(c(1, 2, NA_real_), c(yes = 1, no = 2), label = "Answer"))
  path <- file.path(d, "latest.dta")
  haven::write_dta(data, path, version = 15)
  got <- import_fixture(path)
  expect_equal(as.numeric(got$x), c(1, 2, NA_real_))
  expect_equal(attr(got$x, "labels"), attr(data$x, "labels"))
  expect_identical(attr(got$x, "label"), "Answer")
  for (ext in c("sav", "zsav")) {
    path <- file.path(d, paste0("data.", ext))
    haven::write_sav(data, path, compress = if (ext == "zsav") "zsav" else "byte")
    got <- import_fixture(path)
    expect_equal(as.numeric(got$x), c(1, 2, NA_real_))
    expect_equal(attr(got$x, "labels"), attr(data$x, "labels"))
  }
  path <- file.path(d, "data.xpt")
  haven::write_xpt(data.frame(x = c(1, 2, NA_real_)), path, version = 8)
  got <- import_fixture(path)
  expect_equal(as.numeric(got$x), c(1, 2, NA_real_))
  # New haven versions attach SAS metadata even to unlabelled numeric columns.
  expect_equal(got, haven::read_xpt(path))
})

test_that("Parquet and Feather use Arrow with real typed data", {
  require_reader("arrow")
  d <- withr::local_tempdir()
  data <- data.frame(id = 1:3, text = c("a", "b", NA_character_))
  p <- file.path(d, "data.parquet"); arrow::write_parquet(data, p)
  f <- file.path(d, "data.feather")
  expect_no_warning(arrow::write_ipc_file(data, f))
  expect_identical(.import_file(f)$reader, "arrow::read_ipc_file")
  expect_no_warning(got <- import_fixture(f))
  expect_equal(as.data.frame(import_fixture(p)), data)
  expect_equal(as.data.frame(got), data)
})

test_that("fst reader round trips a real file", {
  require_reader("fst")
  path <- tempfile(fileext = ".fst"); on.exit(unlink(path), add = TRUE)
  data <- data.frame(x = 1:3, y = c("a", "b", "c"))
  fst::write_fst(data, path)
  expect_equal(import_fixture(path), data)
})

test_that("DBF imports actual rows", {
  require_reader("foreign")
  path <- tempfile(fileext = ".dbf"); on.exit(unlink(path), add = TRUE)
  foreign::write.dbf(data.frame(x = 1:3), path)
  expect_equal(import_fixture(path)$x, 1:3)
})


test_that("SAS7BDAT reads the real dataset shipped with haven", {
  require_reader("haven")
  path <- system.file("examples", "iris.sas7bdat", package = "haven", mustWork = TRUE)
  got <- import_fixture(path)
  expect_equal(got, haven::read_sas(path))
  expect_equal(nrow(got), 150L)
})

test_that("POR imports a genuine sample when the installed haven includes one", {
  require_reader("haven")
  por <- list.files(system.file(package = "haven"), pattern = "[.]por$", recursive = TRUE,
    full.names = TRUE, ignore.case = TRUE)
  if (!length(por)) skip("No real POR example file in installed haven")
  expect_equal(import_fixture(por[[1L]]), haven::read_por(por[[1L]]))
})

test_that("XLSM imports a genuine sample when the installed openxlsx2 includes one", {
  require_reader("openxlsx2"); require_reader("data.table")
  xlsm <- list.files(system.file(package = "openxlsx2"), pattern = "[.]xlsm$", recursive = TRUE,
    full.names = TRUE, ignore.case = TRUE)
  if (!length(xlsm)) skip("No real XLSM example file in installed openxlsx2")
  wb <- openxlsx2::wb_load(xlsm[[1L]])
  sheets <- unname(openxlsx2::wb_get_sheet_names(wb))
  sheets <- sheets[setdiff(seq_along(sheets), which(wb$is_chartsheet[openxlsx2::wb_get_order(wb)]))]
  got <- import_fixture(xlsm[[1L]])
  expect_identical(names(got), sheets)
  expect_true(all(vapply(got, data.table::is.data.table, logical(1L))))
  for (sheet in sheets) {
    expected <- openxlsx2::read_xlsx(wb, sheet = sheet)
    if (is.null(expected)) expect_equal(dim(got[[sheet]]), c(0L, 0L)) else
      expect_equal(got[[sheet]], data.table::as.data.table(expected))
  }
})

test_that("imports preserve exact basenames including non-syntactic names", {
  # Names are also retained when a file is compressed and its extension is uppercase.
  names <- c("my  data.TXT", "2026-Q4 data.rds", "caf\u00e9-\u754c.txt",
    "it's data.txt", "literal`tick.txt", "more data.csv.gz", ".hidden.txt")
  paths <- paste0("C:/Data/", names)
  plan <- .import_plan(paste(sprintf('"%s"', paths), collapse = "\n"))
  expect_identical(plan$names, names)
  expect_identical(vapply(plan$calls, function(call) as.character(call[[2L]]), character(1L)), names)
  for (i in seq_along(names)) {
    code <- paste(deparse(plan$calls[[i]], backtick = TRUE), collapse = "\n")
    expect_identical(as.character(parse(text = code)[[1L]][[2L]]), names[[i]])
    if (make.names(names[[i]]) != names[[i]]) expect_true(startsWith(code, "`"))
  }
  collision <- .import_plan('"C:/one/data file.txt" "C:/two/data file.txt"',
    c("data file.txt", "data file.txt.1", "data.file.txt"))
  expect_identical(collision$names, c("data file.txt.2", "data file.txt.3"))
  # A formerly sanitized name must not count as a collision with the exact basename.
  expect_identical(.import_plan('"data file.txt"', "data.file.txt")$names, "data file.txt")
  expect_identical(.command_parse('/view `data file.txt`', NULL)$args, "data file.txt")
})

test_that("exact filename bindings survive the real evaluator and generated code", {
  d <- withr::local_tempdir()
  filenames <- c("2026-Q4 data.txt", "caf\u00e9-\u754c.txt", "it's data.txt", "literal`tick.txt")
  paths <- file.path(d, filenames)
  invisible(Map(function(path, i) writeLines(as.character(i), path), paths, seq_along(paths)))
  e <- new.env(parent = baseenv()); state <- new.env(parent = emptyenv())
  state$config <- repl_config(color = FALSE, settings_file = NULL, commands_file = NULL, command_prefix = "/")
  state$last <- state$last_error <- NULL
  output <- capture.output(.repl_command(paste0("/im\n", paste(sprintf('"%s"', paths), collapse = "\n")), state, e))
  expect_null(state$last$error)
  expect_setequal(ls(e, all.names = TRUE), c(filenames, ".Last.value"))
  expect_identical(unname(mget(filenames, e, inherits = FALSE)), as.list(as.character(seq_along(paths))))
  expect_identical(e$.Last.value, as.character(length(paths)))
  expect_true(any(grepl("`2026-Q4 data.txt` <-", output, fixed = TRUE)))
  # The data remains available through ordinary R backtick syntax and completion.
  expect_identical(eval(quote(`2026-Q4 data.txt`), e), "1")
  expect_identical(.completion_name("2026-Q4 data.txt"), "`2026-Q4 data.txt`")
})
