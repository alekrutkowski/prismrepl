test_that("subcommand aliases are exact, standalone and unquoted", {
  for (prefix in unname(repl_command_prefixes())) {
    for (command in c("import", "im")) for (option in c("clipboard", "c", "--clipboard")) {
      parsed <- .command_parse(paste0(prefix, command, "  ", option, "  "), NULL)
      expect_identical(.command_subcommand(parsed$command, parsed$raw), "clipboard")
    }
    for (command in c("install", "i")) for (option in c("refresh", "r", "--refresh")) {
      parsed <- .command_parse(paste0(prefix, command, " ", option), NULL)
      expect_identical(.command_subcommand(parsed$command, parsed$raw), "refresh")
    }
  }
  for (raw in c("", '"clipboard"', "'c'", "`clipboard`", "c.csv", "./clipboard", "clipboard.txt",
                "clipboard other.txt", "c\n/tmp/second.txt", "--clipboard extra"))
    expect_null(.command_subcommand("import", raw))
  for (raw in c("", '"refresh"', "'r'", "`refresh`", "refresh.zip", "refresh cli", "cli r", "--refresh extra"))
    expect_null(.command_subcommand("install", raw))
  expect_null(.command_subcommand("shell", "--refresh"))
  expect_identical(.command_parse(':shell tool --refresh --clipboard', NULL)$raw, "tool --refresh --clipboard")
})

test_that("all clipboard subcommand spellings stage text without importing", {
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = NULL, commands_file = NULL, color = FALSE, command_prefix = "/")
  e <- new.env(parent = baseenv())
  reads <- 0L
  paths <- character()
  payload <- '"C:\\Data with spaces\\one.xlsx"\r\n/tmp/second.rds'
  local_mocked_bindings(.clipboard_read = function(limit) {
    reads <<- reads + 1L
    list(ok = TRUE, text = payload, reason = "")
  }, .import_command = function(raw, state, envir) {
    paths <<- c(paths, raw)
    invisible(NULL)
  })
  for (prefix in unname(repl_command_prefixes())) for (command in c("import", "im")) {
    invisible(capture.output(.repl_command(paste0(prefix, command), state, e)))
    expect_identical(state$initial, "/import ")
    for (option in c("clipboard", "c", "--clipboard")) {
      previous <- reads
      invisible(capture.output(.repl_command(paste0(prefix, command, " ", option), state, e)))
      expect_identical(reads, previous + 1L)
      expect_identical(.import_paths(.command_parse(state$initial, NULL)$raw),
        c("C:\\Data with spaces\\one.xlsx", "/tmp/second.rds"))
      expect_length(ls(e, all.names = TRUE), 0L)
    }
  }
  expect_length(paths, 0L)
  before <- reads
  for (raw in c('"clipboard"', "'c'", "c.csv", "clipboard.txt", "c\nother.txt"))
    .repl_command(paste0("/im ", raw), state, e)
  expect_identical(reads, before)
  expect_identical(paths, c('"clipboard"', "'c'", "c.csv", "clipboard.txt", "c\nother.txt"))
})

test_that("install refresh aliases refresh only the index and quoted names install packages", {
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = NULL, commands_file = NULL, color = FALSE)
  e <- new.env(parent = baseenv())
  refreshes <- 0L
  calls <- list()
  local_mocked_bindings(.cran_package_names = function(refresh = FALSE, ...) {
    expect_true(refresh)
    refreshes <<- refreshes + 1L
    list(names = character(), status = "Index refreshed")
  }, .command_evaluate = function(call, state, envir, external = FALSE, ...) {
    expect_true(external)
    calls[[length(calls) + 1L]] <<- call[[2L]]
    invisible(NULL)
  }, .installation_repositories = function() c(CRAN = "https://example.invalid"))
  for (prefix in unname(repl_command_prefixes())) for (command in c("install", "i"))
    for (option in c("refresh", "r", "--refresh")) {
      previous <- refreshes
      invisible(capture.output(.repl_command(paste0(prefix, command, " ", option), state, e)))
      expect_identical(refreshes, previous + 1L)
    }
  expect_length(calls, 0L)
  before <- refreshes
  .repl_command(':install "refresh"', state, e)
  .repl_command(":i 'r'", state, e)
  .repl_command(":install refresh cli", state, e)
  expect_identical(calls, list("refresh", "r", c("refresh", "cli")))
  expect_identical(refreshes, before)
})

test_that("completion advertises canonical subcommands and accepts explicit legacy prefixes", {
  packages <- c("cli", "refresh", "utf8")
  local_mocked_bindings(.cran_package_names = function(...) list(
    names = packages, status = ""))
  candidates <- function(text) complete_r(text, commands_file = NULL)$candidates
  for (prefix in unname(repl_command_prefixes())) {
    for (command in c("import", "im")) {
      base <- paste0(prefix, command, " ")
      expect_identical(candidates(base), "clipboard")
      expect_identical(candidates(paste0(base, "c")), "clipboard")
      expect_identical(candidates(paste0(base, "--clip")), "--clipboard")
      expect_length(candidates(paste0(base, "file.txt c")), 0L)
      expect_length(candidates(paste0(base, '"c')), 0L)
    }
    for (command in c("install", "i")) {
      base <- paste0(prefix, command, " ")
      expect_setequal(candidates(base), c('"refresh"', "refresh", "cli", "utf8"))
      expect_identical(candidates(paste0(base, "r")), "refresh")
      expect_identical(candidates(paste0(base, "--ref")), "--refresh")
      expect_identical(candidates(paste0(base, "cli ref")), "refresh")
    }
  }
  packages <- character()
  expect_identical(candidates(":i "), "refresh")
  expect_identical(candidates(":i cli "), character())
  expect_length(candidates(":theme --"), 0L)
  expect_length(candidates(":shell tool --"), 0L)
})

test_that("the command reference advertises subcommands using the preferred prefix", {
  for (prefix in unname(repl_command_prefixes())) {
    catalog <- repl_commands(details = TRUE, commands_file = NULL, command_prefix = prefix)
    import <- catalog[catalog$id == "import", ]
    install <- catalog[catalog$id == "install", ]
    expect_match(import$description, paste0(prefix, "im c"), fixed = TRUE)
    expect_match(install$description, paste0(prefix, "i r"), fixed = TRUE)
    expect_match(import$command, "clipboard", fixed = TRUE)
    expect_match(install$command, "refresh", fixed = TRUE)
    expect_false(any(grepl("--clipboard|--refresh", c(import$description, install$description))))
  }
})
