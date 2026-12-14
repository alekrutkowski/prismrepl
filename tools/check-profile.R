# Developer-only helpers for a scoped, audited R CMD check invocation.
# This file is excluded from the CRAN package by .Rbuildignore.

#' Canonicalize a Profile Path Even Before Its Creation
#' @param path Profile path (nonempty scalar character).
#' @return An absolute path with existing ancestor aliases resolved.
#' @noRd
.prism_check_path <- function(path) {
  stopifnot("profile path must be nonempty" = is.character(path) &&
    length(path) == 1L && !is.na(path) && nzchar(path))
  path <- path.expand(path)
  if (file.exists(path) || dir.exists(path))
    return(normalizePath(path, winslash = "/", mustWork = TRUE))
  parent <- dirname(path)
  # Resolve the closest existing ancestor first. In particular /var and
  # /private/var on macOS, and short/long path aliases on Windows, must not
  # change identity just because a profile is created or removed.
  stopifnot("profile path must have an existing ancestor" = !identical(parent, path))
  parent <- .prism_check_path(parent)
  file.path(parent, basename(path), fsep = "/")
}

#' Split Actual Compiler Flag Tokens, Ignoring Empty Whitespace Fields
#' @param value One character value, possibly NA when unset.
#' @return Nonempty flag tokens.
#' @noRd
.prism_check_flag_tokens <- function(value) {
  stopifnot("known flags must be one string" = is.character(value) && length(value) == 1L)
  if (is.na(value)) return(character())
  tokens <- strsplit(trimws(value), "[[:space:]]+")[[1L]]
  tokens[nzchar(tokens)]
}

#' Retain a Bounded Tail of Captured Subprocess Output
#' @param output Captured character output, possibly empty or NULL.
#' @param limit Maximum number of captured characters to retain.
#' @return One nonempty diagnostic string.
#' @noRd
.prism_check_output <- function(output, limit = 4000L) {
  stopifnot("captured output must be character or NULL" = is.null(output) || is.character(output),
    "output limit must be a positive whole number" = is.numeric(limit) && length(limit) == 1L &&
      is.finite(limit) && limit >= 1 && limit == trunc(limit))
  text <- iconv(paste(output, collapse = "\n"), from = "", to = "UTF-8", sub = "byte")
  size <- nchar(text)
  out <- if (!nzchar(text)) "<empty>" else if (size > limit)
    paste0("<truncated; last ", limit, " characters>\n", substring(text, size - limit + 1L)) else text
  stopifnot("output diagnostic must be one nonempty string" = is.character(out) &&
    length(out) == 1L && !is.na(out) && nzchar(out))
  out
}

#' Read One Compiler Setting Without an Independent Shorter Deadline
#' @param r R executable used by the enclosing, bounded profile probe.
#' @param variable Compiler configuration variable to query.
#' @param defaults Whether to exclude user and site Makevars files.
#' @return A successful status and the captured configuration text.
#' @noRd
.prism_check_config <- function(r, variable, defaults = FALSE) {
  stopifnot("r must be one executable path" = is.character(r) && length(r) == 1L && !is.na(r) && nzchar(r),
    "configuration variable must be nonempty" = is.character(variable) && length(variable) == 1L &&
      !is.na(variable) && nzchar(variable),
    "defaults must be one logical value" = is.logical(defaults) && length(defaults) == 1L && !is.na(defaults))
  mode <- if (defaults) "default" else "active"
  label <- paste0("R CMD config ", variable, " (", mode, ")")
  # Captured by the parent, including when its shared deadline kills the worker.
  cat("Compiler configuration query: ", label, "\n", sep = "", file = stderr())
  args <- c("CMD", "config", if (defaults) c("--no-user-files", "--no-site-files"), variable)
  # processx::run() owns one deadline for startup and all eight queries, and
  # kills the child process tree. Do not divide that budget into smaller limits.
  output <- tryCatch(suppressWarnings(system2(r, args, stdout = TRUE, stderr = TRUE,
    timeout = 0)), error = function(error) stop(paste0(label, " could not execute: ",
      conditionMessage(error)), call. = FALSE))
  status <- attr(output, "status")
  status <- if (is.null(status)) 0L else as.integer(status)
  if (!identical(status, 0L)) stop(paste0(label, " failed; exit status: ",
    paste(status, collapse = ", "),
    if (!is.null(attr(output, "errmsg"))) paste0("\nExecution error: ", attr(output, "errmsg")),
    "\nCaptured stdout/stderr:\n", .prism_check_output(output)), call. = FALSE)
  out <- list(status = status, output = as.character(output))
  stopifnot("configuration query must return successful captured text" =
    identical(out$status, 0L) && is.character(out$output))
  out
}

#' Require Successful Probe Completion Before Reading Its Result
#' @param result Captured processx::run() result.
#' @param path Private result file written by the worker.
#' @param timeout Shared subprocess deadline in seconds.
#' @return The serialized worker result, after successful completion.
#' @noRd
.prism_check_result <- function(result, path, timeout) {
  stopifnot("probe process result must be a list" = is.list(result),
    "probe result path must be nonempty" = is.character(path) && length(path) == 1L && !is.na(path) && nzchar(path),
    "probe deadline must be positive" = is.numeric(timeout) && length(timeout) == 1L &&
      is.finite(timeout) && timeout > 0)
  present <- file.exists(path) && !dir.exists(path)
  fail <- function(reason) stop(paste0("The matching R startup/profile probe failed: ", reason,
    "\nExit status: ", if (length(result$status)) paste(result$status, collapse = ", ") else "<unavailable>",
    "\nTimed out: ", if (length(result$timeout)) paste(result$timeout, collapse = ", ") else "<unavailable>",
    "\nShared deadline: ", timeout, " seconds",
    "\nResult file: ", if (present) "present" else "missing",
    "\nCaptured stdout:\n", .prism_check_output(result$stdout, 8000L),
    "\nCaptured stderr:\n", .prism_check_output(result$stderr, 8000L)), call. = FALSE)
  if (!identical(result$status, 0L) || !identical(result$timeout, FALSE) || !present)
    fail("successful exit and a result file are both required")
  out <- tryCatch(readRDS(path), error = function(error)
    fail(paste0("the result file could not be read: ", conditionMessage(error))))
  if (!is.list(out)) fail("the result file did not contain a metadata list")
  stopifnot("successful probe result must be a metadata list" = is.list(out))
  out
}

#' Remove a Private Probe Directory After Process-Tree Termination
#' @param path The exact staging directory owned by this probe.
#' @param timeout Maximum additional cleanup time in seconds, including zero
#'   for a single deletion attempt. This does not extend the worker deadline.
#' @param previous NULL or the original probe condition, retained if cleanup fails.
#' @return TRUE invisibly after the directory has actually disappeared.
#' @noRd
.prism_check_cleanup <- function(path, timeout = 5, previous = NULL) {
  stopifnot("probe cleanup path must be nonempty" = is.character(path) &&
    length(path) == 1L && !is.na(path) && nzchar(path),
    "cleanup timeout must be nonnegative" = is.numeric(timeout) && length(timeout) == 1L &&
      is.finite(timeout) && timeout >= 0,
    "previous probe failure must be absent or a condition" =
      is.null(previous) || inherits(previous, "condition"))
  started <- proc.time()[["elapsed"]]
  repeat {
    # Windows may retain descendant-held files briefly after kill_tree().
    # Retry only this owned path; never rerun the probe or expand wildcards.
    suppressWarnings(unlink(path, recursive = TRUE, force = TRUE, expand = FALSE))
    removed <- !file.exists(path)
    if (removed) break
    remaining <- timeout - (proc.time()[["elapsed"]] - started)
    if (remaining <= 0) {
      residue <- list.files(path, all.files = TRUE, no.. = TRUE,
        recursive = TRUE, include.dirs = TRUE)
      stop(paste0(if (!is.null(previous)) paste0(conditionMessage(previous), "\n"),
        "Private probe cleanup failed after ", timeout, " seconds: ", path,
        "\nRemaining paths: ", if (length(residue)) paste(utils::head(residue, 20L),
          collapse = ", ") else "<directory remains>"), call. = FALSE)
    }
    Sys.sleep(min(0.05, remaining))
  }
  stopifnot("successful cleanup must remove the private probe path" = isTRUE(removed))
  invisible(removed)
}

#' Probe the Environment of the Standard Checker in a Fresh R Process
#' @param request_path Private serialized request from prism_check_context().
#' @return NULL invisibly; the result is written to the requested private path.
#' @noRd
.prism_check_worker <- function(request_path) {
  request <- readRDS(request_path)
  before_home <- R.home()
  requested <- Sys.getenv("R_CHECK_ENVIRON", unset = NA_character_)
  selected <- requested
  if (is.na(selected)) {
    candidates <- c(if (nzchar(.Platform$r_arch))
      paste0("~/.R/check.Renviron.", .Platform$r_arch), "~/.R/check.Renviron")
    existing <- Filter(file.exists, candidates)
    selected <- if (length(existing)) existing[[1L]] else "~/.R/check.Renviron"
  }
  selected <- if (nzchar(selected)) .prism_check_path(selected) else ""
  if (!is.null(request$expected_profile)) stopifnot(
    "R startup replaced the requested check profile; inspect R_CHECK_ENVIRON in startup files" =
      identical(selected, request$expected_profile))
  exists <- nzchar(selected) && file.exists(selected)
  if (exists) {
    stopifnot("the selected check profile must be a readable regular file" =
      !dir.exists(selected) && file.access(selected, 4L) == 0L,
      "the selected check profile must load successfully" = readRenviron(selected))
  }
  stopifnot("the check profile must not change the selected R installation" = identical(before_home, R.home()))
  fields <- c("_R_CHECK_COMPILATION_FLAGS_", "_R_CHECK_COMPILATION_FLAGS_KNOWN_",
    "_R_CHECK_SYSTEM_CLOCK_", "_R_CHECK_FUTURE_FILE_TIMESTAMPS_",
    "_R_CHECK_FUTURE_FILE_TIMESTAMPS_LEEWAY_", "PRISMREPL_CHECK_PROFILE_TOKEN")
  query <- function(variable, defaults = FALSE) .prism_check_config(request$r, variable, defaults)
  variables <- c("CC", "CFLAGS", "CPPFLAGS", "CPICFLAGS")
  config <- list(active = stats::setNames(lapply(variables, query), variables),
    default = stats::setNames(lapply(variables, query, defaults = TRUE), variables))
  result <- list(r = normalizePath(request$r, winslash = "/", mustWork = TRUE),
    runtime = list(version = as.character(getRversion()), home = before_home,
      architecture = .Platform$r_arch, platform = R.version$platform),
    profile = list(requested = requested, path = selected, exists = exists,
      after_read = Sys.getenv("R_CHECK_ENVIRON", unset = NA_character_),
      md5 = if (exists) unname(tools::md5sum(selected)) else NA_character_),
    working_directory = normalizePath(getwd(), winslash = "/", mustWork = TRUE),
    settings = Sys.getenv(fields, unset = NA_character_),
    makevars = Sys.getenv(c("R_MAKEVARS_USER", "R_MAKEVARS_SITE"), unset = NA_character_),
    config = config)
  saveRDS(result, request$result)
  invisible(NULL)
}

#' Observe Startup, the Effective Check Profile and Compiler Provenance
#' @param r Absolute path to the same R executable used for the check.
#' @param directory Existing private staging directory owned by the caller.
#' @param profile NULL preserves normal profile selection; a string explicitly
#'   selects that profile, with an empty string disabling the original profile.
#' @param timeout Maximum total time in seconds for startup and all compiler
#'   queries. The parent terminates the worker and its child process tree.
#' @param workdir Exact working directory of the later R CMD check process.
#' @return A list of runtime identity, profile metadata, selected settings and
#'   active/default C compiler configuration. No complete environment or profile
#'   contents are returned. The calling process is not modified.
prism_check_context <- function(r, directory, profile = NULL, timeout = 30,
    workdir = getwd()) {
  stopifnot("r must name an existing executable" = is.character(r) && length(r) == 1L &&
    !is.na(r) && file.exists(r) && !dir.exists(r),
    "directory must exist" = is.character(directory) && length(directory) == 1L && dir.exists(directory),
    "workdir must exist" = is.character(workdir) && length(workdir) == 1L && dir.exists(workdir),
    "profile must be absent or one string" = is.null(profile) ||
      (is.character(profile) && length(profile) == 1L && !is.na(profile)),
    "timeout must be positive" = is.numeric(timeout) && length(timeout) == 1L &&
      is.finite(timeout) && timeout > 0,
    "processx is required for bounded subprocesses" = requireNamespace("processx", quietly = TRUE))
  r <- normalizePath(r, winslash = "/", mustWork = TRUE)
  directory <- normalizePath(directory, winslash = "/", mustWork = TRUE)
  workdir <- normalizePath(workdir, winslash = "/", mustWork = TRUE)
  staging <- tempfile("profile-probe-", tmpdir = directory)
  stopifnot("private probe directory must be created" = dir.create(staging, mode = "0700"))
  previous <- NULL
  on.exit(.prism_check_cleanup(staging, previous = previous), add = TRUE)
  withCallingHandlers({
    script <- file.path(staging, "probe.R")
    request_path <- file.path(staging, "request.rds")
    result_path <- file.path(staging, "result.rds")
    stdout_path <- file.path(staging, "stdout.txt")
    stderr_path <- file.path(staging, "stderr.txt")
    expected <- if (is.null(profile)) NULL else if (nzchar(profile))
      .prism_check_path(profile) else ""
    request <- list(r = r, expected_profile = expected, result = result_path)
    writeLines(c(".prism_check_path <-", deparse(.prism_check_path, width.cutoff = 100L),
      ".prism_check_output <-", deparse(.prism_check_output, width.cutoff = 100L),
      ".prism_check_config <-", deparse(.prism_check_config, width.cutoff = 100L),
      "worker <-", deparse(.prism_check_worker, width.cutoff = 100L),
      "worker(commandArgs(trailingOnly = TRUE)[[1L]])"), script, useBytes = TRUE)
    saveRDS(request, request_path)
    invisible(Sys.chmod(c(script, request_path), "0600"))
    environment <- c("current", R_DEFAULT_PACKAGES = "", LC_COLLATE = "C",
      if (!is.null(expected)) c(R_CHECK_ENVIRON = expected))
    # R.exe on Windows launches Rterm.exe. Private output files avoid a
    # descendant-held pipe EOF wait before processx's deferred kill_tree().
    # Termination can still release Windows file handles asynchronously;
    # the exit handler verifies deletion within a separate cleanup budget.
    result <- processx::run(r, c("--no-restore", "--no-save", "--no-echo",
      paste0("--file=", script), "--args", request_path), env = environment,
      wd = workdir, timeout = timeout, error_on_status = FALSE, cleanup_tree = TRUE,
      stdout = stdout_path, stderr = stderr_path)
    result$stdout <- readLines(stdout_path, warn = FALSE, skipNul = TRUE)
    result$stderr <- readLines(stderr_path, warn = FALSE, skipNul = TRUE)
    out <- .prism_check_result(result, result_path, timeout)
    stopifnot("probe must return complete runtime and configuration metadata" = is.list(out) &&
      identical(out$r, r) && identical(out$working_directory, workdir) &&
      is.list(out$runtime) && is.list(out$profile) &&
      is.character(out$settings) && is.list(out$config))
    out
  }, error = function(error) previous <<- error,
    interrupt = function(interrupt) previous <<- interrupt)
}

#' Identify the Leaf-Frame Flag in Active and Build-Default C Settings
#' @param context Result of prism_check_context().
#' @return Named logical values for active and inherited flag occurrences.
prism_check_leaf_origin <- function(context) {
  stopifnot("context must contain active and default configuration" =
    is.list(context$config$active) && is.list(context$config$default))
  found <- function(config) {
    text <- unlist(lapply(config, `[[`, "output"), use.names = FALSE)
    tokens <- unlist(strsplit(text, "[[:space:]]+"), use.names = FALSE)
    tokens <- gsub("^['\"]|['\"]$", "", tokens)
    "-mno-omit-leaf-frame-pointer" %in% tokens
  }
  out <- c(active = found(context$config$active), inherited = found(context$config$default))
  stopifnot("flag provenance must contain two nonmissing logical values" = is.logical(out) &&
    length(out) == 2L && !anyNA(out))
  out
}

#' Compose a Private Check Profile While Preserving Existing Profile Bytes
#' @param context Result of prism_check_context().
#' @param directory Existing private staging directory owned by the caller.
#' @param clock_verified TRUE only after the caller has independently verified
#'   fresh UTC; then only the checker's duplicate remote-clock lookup is disabled.
#' @return Path, marker token, provenance and profile metadata. The caller owns
#'   cleanup of the returned temporary file. No user or R installation file changes.
prism_check_make_profile <- function(context, directory, clock_verified = FALSE) {
  stopifnot("context must contain profile metadata and settings" =
    is.list(context$profile) && is.character(context$settings),
    "directory must exist" = is.character(directory) && length(directory) == 1L && dir.exists(directory),
    "clock_verified must be logical" = is.logical(clock_verified) && length(clock_verified) == 1L && !is.na(clock_verified))
  origin <- prism_check_leaf_origin(context)
  directory <- normalizePath(directory, winslash = "/", mustWork = TRUE)
  original <- context$profile$path
  exists_now <- nzchar(original) && file.exists(original)
  stopifnot("the original profile must not change after preflight" =
    identical(exists_now, context$profile$exists) && (!exists_now ||
      identical(unname(tools::md5sum(original)), context$profile$md5)))
  path <- tempfile("check-profile-", tmpdir = directory, fileext = ".Renviron")
  stopifnot("the temporary profile must be created" = file.create(path))
  invisible(Sys.chmod(path, "0600"))
  if (exists_now) stopifnot("the original profile bytes must be preserved" =
    file.copy(original, path, overwrite = TRUE, copy.mode = FALSE) &&
      identical(unname(tools::md5sum(path)), context$profile$md5))
  token <- basename(tempfile("prism-profile-token-"))
  known <- context$settings[["_R_CHECK_COMPILATION_FLAGS_KNOWN_"]]
  known <- .prism_check_flag_tokens(known)
  add_leaf <- isTRUE(origin[["inherited"]]) && !"-mno-omit-leaf-frame-pointer" %in% known
  declarations <- c("# One-process prismrepl check profile; original settings are above.",
    if (add_leaf) '_R_CHECK_COMPILATION_FLAGS_KNOWN_="${_R_CHECK_COMPILATION_FLAGS_KNOWN_} -mno-omit-leaf-frame-pointer"',
    "_R_CHECK_COMPILATION_FLAGS_=TRUE", "_R_CHECK_FUTURE_FILE_TIMESTAMPS_=TRUE",
    "_R_CHECK_FUTURE_FILE_TIMESTAMPS_LEEWAY_=5m",
    paste0("_R_CHECK_SYSTEM_CLOCK_=", if (clock_verified) "FALSE" else "TRUE"),
    paste0('PRISMREPL_CHECK_PROFILE_TOKEN="', token, '"'))
  connection <- file(path, open = "ab")
  on.exit(close(connection), add = TRUE)
  writeBin(charToRaw(paste0("\n", paste(declarations, collapse = "\n"), "\n")), connection)
  out <- list(path = normalizePath(path, winslash = "/", mustWork = TRUE), token = token,
    known_flag_added = add_leaf, leaf_origin = origin, clock_verified = clock_verified,
    source_profile = context$profile)
  stopifnot("prepared profile must exist and carry its marker" = file.exists(out$path) &&
    is.character(out$token) && length(out$token) == 1L && nzchar(out$token))
  out
}

#' Verify the Composed Profile After the Same R Startup Sequence
#' @param context Original context returned by prism_check_context().
#' @param prepared Result of prism_check_make_profile().
#' @param r Same R executable used for the actual check.
#' @param directory Private staging directory.
#' @param timeout Maximum probe time in seconds.
#' @param workdir Exact working directory of the later R CMD check process.
#' @return Effective context after verifying profile selection, compiler identity,
#'   preserved known flags, timestamp checking and the private profile marker.
prism_check_verify_profile <- function(context, prepared, r, directory, timeout = 30,
    workdir = getwd()) {
  stopifnot("prepared profile must be an existing file" = is.list(prepared) &&
    is.character(prepared$path) && length(prepared$path) == 1L && file.exists(prepared$path))
  out <- prism_check_context(r, directory, profile = prepared$path, timeout = timeout,
    workdir = workdir)
  expected_clock <- if (prepared$clock_verified) "FALSE" else "TRUE"
  settings <- out$settings
  previous_known <- .prism_check_flag_tokens(context$settings[["_R_CHECK_COMPILATION_FLAGS_KNOWN_"]])
  current_known <- .prism_check_flag_tokens(settings[["_R_CHECK_COMPILATION_FLAGS_KNOWN_"]])
  stopifnot("the selected R runtime must remain unchanged" = identical(out$runtime, context$runtime),
    "the check working directory must remain unchanged" = identical(out$working_directory, context$working_directory),
    "the complete compiler configuration must remain unchanged" = identical(out$config, context$config),
    "the selected Makevars files must remain unchanged" = identical(out$makevars, context$makevars),
    "the requested private profile must actually load after startup" =
      identical(settings[["PRISMREPL_CHECK_PROFILE_TOKEN"]], prepared$token),
    "the copied profile must not redirect R_CHECK_ENVIRON for nested checks" =
      identical(out$profile$after_read, prepared$path),
    "compilation flag checking must remain enabled" = identical(settings[["_R_CHECK_COMPILATION_FLAGS_"]], "TRUE"),
    "future file timestamp checking must remain enabled" = identical(settings[["_R_CHECK_FUTURE_FILE_TIMESTAMPS_"]], "TRUE"),
    "future file timestamps must retain R's five-minute leeway" = identical(settings[["_R_CHECK_FUTURE_FILE_TIMESTAMPS_LEEWAY_"]], "5m"),
    "the requested external-clock policy must be effective" = identical(settings[["_R_CHECK_SYSTEM_CLOCK_"]], expected_clock),
    "existing known flags must be preserved" = all(previous_known %in% current_known),
    "a verified inherited leaf-frame flag must be recognized" =
      !prepared$leaf_origin[["inherited"]] || "-mno-omit-leaf-frame-pointer" %in% current_known)
  out
}
