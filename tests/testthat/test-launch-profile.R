test_that("the opt-in startup wrapper delegates the normal profile without launching scripts", {
  root <- withr::local_tempdir(pattern = "prism launcher ")
  root <- normalizePath(root, winslash = "/", mustWork = TRUE)
  home <- file.path(root, "home")
  project <- file.path(root, "project")
  empty <- file.path(root, "empty")
  invisible(lapply(c(home, project, empty), dir.create))
  wrapper <- system.file("launch", "prismr.R", package = "prismrepl", mustWork = TRUE)
  explicit <- file.path(root, "explicit profile.R")
  writeLines('profile_probe <- "home"', file.path(home, ".Rprofile"))
  writeLines('profile_probe <- "project"', file.path(project, ".Rprofile"))
  writeLines(c('profile_probe <- "explicit"',
    'selector_probe <- Sys.getenv("R_PROFILE_USER", unset = "missing")',
    'marker_probe <- Sys.getenv("PRISMREPL_PREVIOUS_PROFILE", unset = "missing")'), explicit)
  rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
  run_profile <- function(directory, previous = "", profile = wrapper) {
    withr::local_envvar(c(R_PROFILE_USER = profile, PRISMREPL_PREVIOUS_PROFILE = previous,
      R_USER = home, HOME = home, R_TESTS = "", R_DEFAULT_PACKAGES = "NULL"))
    code <- paste0('cat("PROBE=", get0("profile_probe", envir=globalenv(), ifnotfound="none"), "\n", sep="");',
      'cat("INTERACTIVE=", interactive(), "\n", sep="");',
      'cat("SELECTOR=", get0("selector_probe", envir=globalenv(), ifnotfound="none"), "\n", sep="");',
      'cat("MARKER=", Sys.getenv("PRISMREPL_PREVIOUS_PROFILE", unset="missing"), "\n", sep="")')
    processx::run(rscript, c("--no-environ", "--no-site-file", "-e", code), wd = directory,
      timeout = 30000L, error_on_status = FALSE)
  }
  project_result <- run_profile(project)
  home_result <- run_profile(empty)
  explicit_result <- run_profile(project, explicit)
  missing_result <- run_profile(project, file.path(root, "missing.R"))
  recursive_result <- run_profile(project, wrapper)
  # An empty variable disables profile loading on POSIX. An unset variable
  # instead selects .Rprofile in the project or home directory. withr's NA
  # explicitly unsets it while restoring the caller's environment on exit.
  normal_result <- run_profile(project, profile = NA_character_)
  normal_home <- run_profile(empty, profile = NA_character_)
  invisible(lapply(list(project_result, home_result, explicit_result, missing_result,
                         recursive_result, normal_result, normal_home), function(result) {
    expect_identical(result$status, 0L, info = paste(result$stdout, result$stderr))
    expect_match(result$stdout, "INTERACTIVE=FALSE", fixed = TRUE)
    expect_false(grepl("prismrepl [0-9]+[.][0-9]+", result$stdout))
  }))
  expect_match(project_result$stdout, "PROBE=project", fixed = TRUE)
  expect_match(home_result$stdout, "PROBE=home", fixed = TRUE)
  expect_match(explicit_result$stdout, "PROBE=explicit", fixed = TRUE)
  expect_match(explicit_result$stdout, paste0("SELECTOR=", explicit), fixed = TRUE)
  expect_match(explicit_result$stdout, "MARKER=missing", fixed = TRUE)
  expect_match(missing_result$stdout, "PROBE=none", fixed = TRUE)
  expect_match(recursive_result$stdout, "PROBE=none", fixed = TRUE)
  expect_match(recursive_result$stderr, "cannot source itself", fixed = TRUE)
  expect_match(normal_result$stdout, "PROBE=project", fixed = TRUE)
  expect_match(normal_home$stdout, "PROBE=home", fixed = TRUE)
  if (.Platform$OS.type != "windows") {
    disabled_result <- run_profile(project, profile = "")
    expect_identical(disabled_result$status, 0L)
    expect_match(disabled_result$stdout, "PROBE=none", fixed = TRUE)
  }
})
