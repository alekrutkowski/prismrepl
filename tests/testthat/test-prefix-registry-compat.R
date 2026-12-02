local_prefix_registry_cache <- function() {
  cache <- .custom_command_state
  saved <- as.list(cache, all.names = TRUE)
  withr::defer({
    rm(list = ls(cache, all.names = TRUE), envir = cache)
    invisible(list2env(saved, envir = cache))
  }, envir = parent.frame())
  rm(list = ls(cache, all.names = TRUE), envir = cache)
  invisible(NULL)
}

prefix_registry_cases <- list(
  list(name = "prefix", alias = "zzlegacy", remove = "prefix"),
  list(name = "pr", alias = "zzlegacy", remove = "zzlegacy"),
  list(name = "legacyprefix", alias = "prefix", remove = "legacyprefix"),
  list(name = "legacypr", alias = "pr", remove = "pr")
)

write_prefix_legacy_registry <- function(path, case) {
  legacy <- eval(quote(function(text = "ready") paste0("legacy:", text)), baseenv())
  safe <- eval(quote(function(text = "ready") paste0("safe:", text)), baseenv())
  record <- function(name, alias, fun) list(name = name, alias = alias,
    description = paste("Saved command", name), parameters = "text", required = FALSE,
    external = FALSE, function_raw = serialize(fun, NULL, version = 3L))
  entries <- stats::setNames(list(record(case$name, case$alias, legacy),
    record("upgrade-safe", "zzsafe", safe)), c(case$name, "upgrade-safe"))
  saveRDS(list(version = 1L, commands = entries), path, version = 3L, compress = FALSE)
  entries
}

prefix_registry_bytes <- function(path) readBin(path, "raw", n = file.info(path)$size)

test_that("registries from before prefix was built in remain readable and usable", {
  local_prefix_registry_cache()
  directory <- withr::local_tempdir()
  invisible(lapply(seq_along(prefix_registry_cases), function(index) {
    case <- prefix_registry_cases[[index]]
    path <- file.path(directory, paste0(index, ".rds"))
    original <- write_prefix_legacy_registry(path, case)
    bytes <- prefix_registry_bytes(path)
    metadata <- expect_no_warning(repl_custom_commands(path, command_prefix = "slash"))
    expect_identical(metadata$name, names(original))
    expect_identical(metadata$alias, c(case$alias, "zzsafe"))
    expect_identical(metadata$usage, paste0("/", names(original), " [TEXT]"))
    expect_length(.custom_command_state[[.custom_command_key(path)]]$functions, 0L)
    expect_warning(catalog <- .command_catalog(path, command_prefix = "/"),
      "Saved custom commands conflict with built-in")
    expect_identical(sum(catalog$id == "prefix"), 1L)
    expect_identical(catalog$alias[catalog$id == "prefix"], "pr")
    expect_identical(.command_parse("/prefix slash", path)$command, "prefix")
    expect_identical(.command_parse("/pr slash", path)$command, "prefix")
    expect_null(.custom_command_lookup("prefix", path))
    expect_null(.custom_command_lookup("pr", path))
    if (case$name %in% c("prefix", "pr")) {
      expect_false(case$name %in% catalog$id[catalog$group == "Custom"])
      expect_null(.custom_command_lookup(case$alias, path))
    } else {
      expect_identical(catalog$alias[catalog$id == case$name], "")
      expect_identical(.custom_command_lookup(case$name, path, TRUE)$fun("works"), "legacy:works")
    }
    parsed <- .command_parse("/zzsafe alpha beta", path)
    expect_identical(parsed$command, "upgrade-safe")
    expect_identical(do.call(.custom_command_lookup(parsed$command, path, TRUE)$fun,
      as.list(parsed$args)), "safe:alpha beta")
    expect_no_warning(.custom_command_catalog(path))
    expect_no_warning(repl_custom_commands(path))
    expect_no_warning(.custom_command_lookup("upgrade-safe", path, TRUE))
    expect_no_warning(.custom_command_catalog(path))
    expect_identical(prefix_registry_bytes(path), bytes)
    expect_identical(readRDS(path)$commands, original)
  }))
})

test_that("unrelated registration preserves legacy definitions and reserved tokens stay protected", {
  local_prefix_registry_cache()
  directory <- withr::local_tempdir()
  fun <- eval(quote(function(text = "new") text), baseenv())
  invisible(lapply(seq_along(prefix_registry_cases), function(index) {
    case <- prefix_registry_cases[[index]]
    path <- file.path(directory, paste0(index, ".rds"))
    original <- write_prefix_legacy_registry(path, case)
    expect_warning(.custom_command_catalog(path), "Saved custom commands conflict")
    expect_no_warning(repl_add_command("fresh-command", fun, alias = "zzfresh", file = path))
    saved <- readRDS(path)$commands
    expect_identical(serialize(saved[names(original)], NULL, version = 3L),
      serialize(original, NULL, version = 3L))
    expect_warning(.custom_command_catalog(path), "Saved custom commands conflict")
    expect_no_warning(.custom_command_catalog(path))
    expect_no_warning(repl_add_command("upgrade-safe", fun, alias = "zzsafe",
      file = path, replace = TRUE))
    expect_identical(readRDS(path)$commands[[case$name]], original[[case$name]])
    bytes <- prefix_registry_bytes(path)
    invisible(lapply(c("prefix", "pr"), function(token) {
      expect_error(repl_add_command(token, fun, file = path, replace = TRUE), "built-in")
      expect_error(repl_add_command("fresh-command", fun, alias = token,
        file = path, replace = TRUE), "built-in")
    }))
    expect_error(repl_add_command("another-command", fun, alias = "zzsafe", file = path), "collide")
    expect_error(repl_add_command("zzsafe", fun, file = path, replace = TRUE), "collide")
    if (!case$name %in% c("prefix", "pr"))
      expect_error(repl_add_command("another-command", fun, alias = case$name, file = path), "collide")
    expect_identical(prefix_registry_bytes(path), bytes)
    expect_identical(repl_custom_commands(path)$name, c(names(original), "fresh-command"))
  }))
})

test_that("legacy conflicts can be repaired through explicit removal or alias replacement", {
  local_prefix_registry_cache()
  directory <- withr::local_tempdir()
  invisible(lapply(seq_along(prefix_registry_cases), function(index) {
    case <- prefix_registry_cases[[index]]
    path <- file.path(directory, paste0(index, ".rds"))
    original <- write_prefix_legacy_registry(path, case)
    expect_identical(repl_remove_command("/zzsafe", path), "upgrade-safe")
    expect_identical(readRDS(path)$commands, original[case$name])
    expect_identical(repl_custom_commands(path)$name, case$name)
    expect_identical(repl_remove_command(paste0("/", case$remove), path), case$name)
    expect_equal(nrow(repl_custom_commands(path)), 0L)
    expect_equal(nrow(expect_no_warning(.custom_command_catalog(path))), 0L)
    expect_error(repl_remove_command("prefix", path), "built-in commands cannot be removed")
  }))
  path <- file.path(directory, "repair-alias.rds")
  write_prefix_legacy_registry(path, prefix_registry_cases[[3L]])
  fun <- eval(quote(function(text = "ready") paste0("repaired:", text)), baseenv())
  expect_no_warning(repl_add_command("legacyprefix", fun, alias = "zzrepaired", file = path, replace = TRUE))
  expect_no_warning(.custom_command_catalog(path))
  expect_identical(.custom_command_lookup("zzrepaired", path, TRUE)$fun("ok"), "repaired:ok")
  expect_identical(.custom_command_lookup("zzsafe", path, TRUE)$fun("ok"), "safe:ok")
})

test_that("empty custom metadata validates its display prefix", {
  local_prefix_registry_cache()
  expect_error(.custom_command_metadata(list(), FALSE, "+"), "command prefix")
  expect_error(repl_custom_commands(NULL, command_prefix = "+"), "command prefix")
  expect_equal(nrow(repl_custom_commands(NULL, command_prefix = "slash")), 0L)
})
