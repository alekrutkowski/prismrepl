prefix_integration_state <- function(settings, commands) {
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(theme = "black", color = FALSE,
    settings_file = settings, commands_file = commands)
  state$last <- state$last_error <- NULL
  state$initial <- ""
  state$history <- character()
  state
}

test_that("every supported prefix invokes the same saved custom function", {
  directory <- withr::local_tempdir()
  settings <- file.path(directory, "preferences.dcf")
  commands <- file.path(directory, "commands.rds")
  fun <- function(text) text
  environment(fun) <- baseenv()
  repl_add_command("zzprefix-literal", fun, alias = "zx", file = commands)
  registry_before <- readBin(commands, "raw", n = file.info(commands)$size)
  state <- prefix_integration_state(settings, commands)
  workspace <- new.env(parent = baseenv())
  argument <- "C:\\Users\\A  B\\file.R"
  submitted <- paste0(unname(repl_command_prefixes()), "zx ", argument)
  values <- lapply(submitted, function(command) {
    invisible(capture.output(.repl_command(command, state, workspace)))
    expect_null(state$last$error)
    expect_identical(state$last$code, command)
    state$last$value
  })
  expect_identical(values, rep(list(argument), length(submitted)))
  expect_identical(workspace$.Last.value, argument)

  invisible(capture.output(.repl_command(":prefix comma", state, workspace)))
  expect_identical(state$config$command_prefix, ",")
  expect_identical(repl_config(settings_file = settings)$command_prefix, ",")
  invisible(capture.output(.repl_command(submitted[[2L]], state, workspace)))
  expect_identical(state$last$value, argument)
  expect_identical(.history_submit(character(), submitted[[2L]], 10L), submitted[[2L]])
  expect_identical(readBin(commands, "raw", n = file.info(commands)$size), registry_before)
})

test_that("saved prefix and custom registry combine in a fresh R process", {
  withr::local_envvar(c(R_TESTS = ""))
  directory <- withr::local_tempdir("prism prefix restart ")
  settings <- file.path(directory, "preferences.dcf")
  commands <- file.path(directory, "commands.rds")
  invisible(repl_settings(theme = "black", command_prefix = "/", file = settings))
  fun <- function(text) paste("retained", text)
  environment(fun) <- baseenv()
  repl_add_command("zzprefix-restart", fun, alias = "zx", file = commands)
  result_file <- file.path(directory, "result.rds")
  context_file <- file.path(directory, "context.rds")
  saveRDS(list(settings = settings, commands = commands, result = result_file,
    libraries = .libPaths()), context_file)
  script <- file.path(directory, "restart.R")
  writeLines(c(
    "context <- readRDS(commandArgs(trailingOnly = TRUE)[[1L]])",
    ".libPaths(context$libraries)",
    "cfg <- prismrepl::repl_config(settings_file = context$settings, commands_file = context$commands, color = FALSE)",
    "state <- new.env(parent = emptyenv())",
    "state$config <- cfg",
    "state$last <- state$last_error <- NULL",
    "workspace <- new.env(parent = baseenv())",
    "dispatch <- getFromNamespace('.repl_command', 'prismrepl')",
    "catalog <- getFromNamespace('.command_catalog', 'prismrepl')(cfg$commands_file, cfg$command_prefix)",
    "invisible(capture.output(dispatch('/zx two  words', state, workspace)))",
    "saveRDS(list(prefix = cfg$command_prefix, value = state$last$value, error = state$last$error,",
    "  source = state$last$code, usage = catalog$command[catalog$id == 'zzprefix-restart'],",
    "  completion = prismrepl::complete_r('/zzprefix', commands_file = context$commands)$candidates), context$result)"
  ), script)
  rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
  child <- processx::run(rscript, c("--vanilla", script, context_file),
    timeout = 30000L, error_on_status = FALSE)
  expect_identical(child$status, 0L, info = paste(child$stdout, child$stderr))
  if (child$status == 0L) {
    answer <- readRDS(result_file)
    expect_identical(answer$prefix, "/")
    expect_identical(answer$value, "retained two  words")
    expect_null(answer$error)
    expect_identical(answer$source, "/zx two  words")
    expect_identical(answer$usage, "/zzprefix-restart TEXT")
    expect_identical(answer$completion, "/zzprefix-restart")
  }
})

test_that("resetting preferences restores colon while preserving custom definitions", {
  directory <- withr::local_tempdir()
  settings <- file.path(directory, "preferences.dcf")
  commands <- file.path(directory, "commands.rds")
  fun <- function() "ready"
  environment(fun) <- baseenv()
  repl_add_command("zzprefix-reset", fun, file = commands)
  invisible(repl_settings(command_prefix = "$", file = settings))
  state <- prefix_integration_state(settings, commands)
  registry_before <- readBin(commands, "raw", n = file.info(commands)$size)
  workspace <- new.env(parent = baseenv())
  invisible(capture.output(.repl_command("$settings reset", state, workspace)))
  expect_identical(state$config$command_prefix, ":")
  expect_identical(repl_config(settings_file = settings)$command_prefix, ":")
  expect_identical(readBin(commands, "raw", n = file.info(commands)$size), registry_before)
  invisible(capture.output(.repl_command("$zzprefix-reset", state, workspace)))
  expect_null(state$last$error)
  expect_identical(state$last$value, "ready")
})
