test_that("local install treats the whole path as one literal argument", {
  paths <- c("C:\\Users\\Alek\\My Downloads\\autopar_0.2.2.tar.gz",
    "\\\\server\\share name\\pkg_1.0.zip", "~/packages/a  package.tar.gz",
    "./donn\u00e9es/it's a package.tar.gz", "pkg_1.0.tar.gz", "pkg_1.0.TGZ")
  invisible(lapply(unname(repl_command_prefixes()), function(prefix) {
    invisible(lapply(c("install", "i"), function(command) {
      invisible(lapply(paths, function(path) {
        invisible(lapply(c(path, paste0('"', path, '"'), paste0("`", path, "`")), function(arg) {
          parsed <- .command_parse(paste0(prefix, command, " ", arg), NULL)
          expect_identical(parsed$command, "install")
          expect_identical(parsed$args, path)
        }))
      }))
    }))
  }))
  expect_identical(.command_parse(":install cli data.table utf8", NULL)$args,
    c("cli", "data.table", "utf8"))
  expect_identical(.command_parse(":install 'cli' 'utf8'", NULL)$args, c("cli", "utf8"))
  expect_identical(.command_parse(":install --refresh", NULL)$args, "--refresh")
  expect_error(.command_parse(":install ./a\nb.tar.gz", NULL), "newline")
})

test_that("local archives have a platform-specific explicit installation type", {
  expect_identical(.install_archive_type("p.tar.gz", "windows", "Windows", "win.binary"), "source")
  expect_identical(.install_archive_type("p.TAR.GZ", "unix", "Linux", "source"), "source")
  expect_identical(.install_archive_type("p.ZIP", "windows", "Windows", "win.binary"), "binary")
  expect_identical(.install_archive_type("p.tgz", "unix", "Darwin", "mac.binary"), "binary")
  expect_error(.install_archive_type("p.zip", "unix", "Linux", "source"), "Windows")
  expect_error(.install_archive_type("p.tgz", "unix", "Linux", "source"), "macOS")
  expect_error(.install_archive_type("p.tgz", "unix", "Darwin", "source"), "macOS")
  expect_error(.install_archive_type("p.txt"), "archive ending")
})

test_that("local installation dispatch uses a literal absolute path without a repository", {
  directory <- withr::local_tempdir(pattern = "local package ")
  directory <- normalizePath(directory, winslash = "/", mustWork = TRUE)
  path <- file.path(directory, "a  package_1.0.tar.gz")
  writeLines("not a real archive: this test must never run the installer", path)
  state <- new.env(parent = emptyenv())
  state$config <- repl_config(settings_file = NULL, commands_file = NULL, color = FALSE)
  env <- new.env(parent = baseenv())
  calls <- list()
  local_mocked_bindings(.command_evaluate = function(call, state, envir, external = FALSE, ...) {
    calls[[length(calls) + 1L]] <<- list(call = call, external = external)
    invisible(NULL)
  }, .installation_repositories = function() c(CRAN = "https://example.invalid"))
  .repl_command(paste0(":install ", path), state, env)
  .repl_command(paste0('/i "', path, '"'), state, env)
  expected <- substitute(utils::install.packages(PATH, repos = NULL, type = "source"),
    list(PATH = normalizePath(path, winslash = "/", mustWork = TRUE)))
  expect_identical(calls, rep(list(list(call = expected, external = TRUE)), 2L))
  expect_error(.repl_command(paste0(":install ", path, ".tar.gz"), state, env), "not found")
  expect_error(.repl_command(paste0(":install ", directory), state, env), "archive ending")
  dir.create(file.path(directory, "folder.tar.gz"))
  expect_error(.repl_command(paste0(":install ", file.path(directory, "folder.tar.gz")), state, env), "not a file")
  expect_length(calls, 2L)
  .repl_command(":install cli utf8 cli", state, env)
  expect_identical(calls[[3L]]$call[[2L]], c("cli", "utf8"))
  expect_true(calls[[3L]]$external)
})

test_that("archive path completion filters files and does not request the CRAN index", {
  directory <- withr::local_tempdir(pattern = "prism package path ")
  directory <- normalizePath(directory, winslash = "/", mustWork = TRUE)
  target <- file.path(directory, "autopar  package_0.2.2.tar.gz")
  writeLines("fixture", target)
  writeLines("fixture", file.path(directory, "autopar README.txt"))
  dir.create(file.path(directory, "another folder"))
  local_mocked_bindings(.cran_package_names = function(...) stop("unexpected CRAN lookup"))
  invisible(lapply(unname(repl_command_prefixes()), function(prefix) {
    input <- paste0(prefix, "i ", directory, "/autopar")
    completed <- complete_r(input, commands_file = NULL)
    expect_identical(completed$candidates, target)
    expect_identical(completed$start, nchar(paste0(prefix, "i ")))
    expect_identical(completed$end, nchar(input))
    expect_identical(complete_r(paste0(prefix, 'install "', directory, "/autopar"),
      commands_file = NULL)$candidates, paste0('"', target, '"'))
    expect_identical(complete_r(paste0(prefix, "install ", directory, "/another"),
      commands_file = NULL)$candidates, paste0(directory, "/another folder/"))
    expect_length(complete_r(paste0(prefix, "install ", directory, "/missing"),
      commands_file = NULL)$candidates, 0L)
  }))
})

test_that("Windows archive completion preserves backslashes and quotes", {
  complete <- .complete_command_path
  environment(complete) <- list2env(list(
    .Platform = list(OS.type = "windows"),
    list.files = function(path, ...) {
      expect_identical(path, "C:/Users/Alek/My Downloads/")
      c("autopar  package_0.2.2.tar.gz", "autopar_0.2.2.zip", "autopar.txt")
    },
    dir.exists = function(path) rep(FALSE, length(path))), parent = environment(complete))
  directory <- "C:\\Users\\Alek\\My Downloads\\"
  invisible(lapply(c("", '"'), function(q) {
    input <- paste0("/install ", q, directory, "auto")
    result <- complete(input, nchar("/install "), nchar(input), FALSE, 20L,
      suffixes = "\\.(tar\\.gz|zip)$")
    expected <- paste0(q, directory, c("autopar  package_0.2.2.tar.gz", "autopar_0.2.2.zip"), q)
    expect_setequal(result$candidates, expected)
    expect_length(result$candidates, length(expected))
    expect_identical(result$start, nchar("/install "))
    expect_identical(result$end, nchar(input))
  }))
})
