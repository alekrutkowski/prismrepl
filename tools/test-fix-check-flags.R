# Offline regression tests for the explicit persistent check-profile repair.
# Every write uses an owned temporary file selected through R_CHECK_ENVIRON.
# Compiler provenance is injected here; separate native fixture checks exercise
# a private R build whose actual Makeconf supplies the inherited flag.
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[[1L]])
source(file.path(dirname(normalizePath(script)), "check-profile.R"))
source(file.path(dirname(normalizePath(script)), "fix-check-flags.R"))

#' Exercise Transient and Persistent Probe File Locks Without Timing Races
#' @return NULL invisibly after all cleanup assertions pass.
#' @noRd
test_check_probe_cleanup <- function() {
  directory <- tempfile("prism-probe-cleanup-test-")
  stopifnot("private cleanup-test directory must exist" = dir.create(directory, mode = "0700"))
  on.exit(base::unlink(directory, recursive = TRUE), add = TRUE)
  path <- file.path(directory, "profile-probe-[locked]")
  neighbor <- file.path(directory, "profile-probe-l")
  stopifnot("cleanup fixtures must exist" = dir.create(path) && dir.create(neighbor))
  writeLines("owned output", file.path(path, "stdout.txt"))
  writeLines("must survive", file.path(neighbor, "sentinel.txt"))
  cleanup <- .prism_check_cleanup
  environment(cleanup) <- environment()
  attempts <- 0L
  elapsed <- 0
  sleeps <- numeric()
  proc.time <- function() c(elapsed = elapsed)
  Sys.sleep <- function(seconds) {
    sleeps <<- c(sleeps, seconds)
    elapsed <<- elapsed + seconds
  }
  unlink <- function(x, ...) {
    attempts <<- attempts + 1L
    # A nonzero status, then a misleading zero while a file still exists:
    # cleanup must observe the filesystem, not assume a status proves removal.
    if (attempts == 1L) return(1L)
    if (attempts == 2L) return(0L)
    base::unlink(x, ...)
  }
  stopifnot("transient deletion failures must be retried until the path disappears" =
      isTRUE(cleanup(path)) && attempts == 3L && !file.exists(path),
    "cleanup must wait only between unsuccessful attempts" = length(sleeps) == 2L && all(sleeps > 0),
    "literal path cleanup must preserve a neighboring wildcard match" =
      file.exists(file.path(neighbor, "sentinel.txt")))
  attempts <- 0L
  elapsed <- 0
  sleeps <- numeric()
  stopifnot("an absent directory must need no wait" = isTRUE(cleanup(path)) &&
    attempts == 1L && !length(sleeps))

  stopifnot("persistent-lock fixture must exist" = dir.create(path))
  writeLines("held output", file.path(path, "stderr.txt"))
  unlink <- function(x, ...) { attempts <<- attempts + 1L; 1L }
  attempts <- 0L
  previous <- simpleError("ORIGINAL_PROBE_FAILURE: exit 23; captured stderr")
  error <- tryCatch(cleanup(path, timeout = 0.12, previous = previous), error = identity)
  stopifnot("persistent locks must fail within the separate cleanup deadline" =
      inherits(error, "error") && elapsed <= 0.12 && length(sleeps) > 0L,
    "cleanup failure must retain the original probe diagnostic" =
      grepl(conditionMessage(previous), conditionMessage(error), fixed = TRUE),
    "cleanup failure must identify the retained directory and file" =
      grepl(path, conditionMessage(error), fixed = TRUE) &&
      grepl("stderr.txt", conditionMessage(error), fixed = TRUE),
    "cleanup must report failure rather than pretend the directory disappeared" = file.exists(path),
    "cleanup must leave unrelated files alone even when its deadline expires" =
      file.exists(file.path(neighbor, "sentinel.txt")))
  attempts <- 0L
  sleeps <- numeric()
  error <- tryCatch(cleanup(path, timeout = 0), error = identity)
  stopifnot("zero cleanup allowance must make one attempt and report failure without sleeping" =
    inherits(error, "error") && attempts == 1L && !length(sleeps) &&
      grepl("Private probe cleanup failed", conditionMessage(error), fixed = TRUE))
  cat("PASS: transient probe file locks, verified deletion, literal paths, bounded permanent-lock\n",
    "failure, retained primary diagnostics and no waits after successful cleanup.\n")
  invisible(NULL)
}

#' Exercise Probe Failure Diagnostics with Controlled Child Processes
#' @return NULL invisibly after all assertions pass.
#' @noRd
test_check_probe_failures <- function() {
  directory <- tempfile("prism-probe-failures-test-")
  stopifnot("private failure-test directory must exist" = dir.create(directory, mode = "0700"))
  on.exit(unlink(directory, recursive = TRUE), add = TRUE)
  failed <- function(fun, details, fixture = "probe diagnostics") {
    error <- tryCatch({ fun(); NULL }, error = identity)
    if (!inherits(error, "error")) stop("Fixture '", fixture,
      "' must fail, but returned successfully.", call. = FALSE)
    message <- conditionMessage(error)
    missing <- details[!vapply(details, function(detail)
      grepl(detail, message, fixed = TRUE), logical(1L))]
    if (length(missing)) stop("Fixture '", fixture, "' is missing required diagnostics:\n",
      paste(missing, collapse = "\n"), "\nActual error:\n", message, call. = FALSE)
    remaining <- list.files(directory, pattern = "^profile-probe-", full.names = TRUE)
    if (length(remaining)) stop("Fixture '", fixture,
      "' left private probe directories:\n", paste(remaining, collapse = "\n"), call. = FALSE)
    message
  }
  path <- file.path(directory, "result.rds")
  process <- list(status = 0L, stdout = "worker stdout", stderr = "worker stderr", timeout = FALSE)
  failed(function() .prism_check_result(process, path, 30),
    c("Exit status: 0", "Timed out: FALSE", "Result file: missing", "worker stdout", "worker stderr"))
  payload <- list(runtime = list(version = "test"))
  saveRDS(payload, path)
  stopifnot("a successful probe must return the actual serialized result" =
    identical(.prism_check_result(process, path, 30), payload))
  failed(function() .prism_check_result(modifyList(process, list(status = 23L)), path, 30),
    c("Exit status: 23", "Result file: present", "worker stdout", "worker stderr"))
  failed(function() .prism_check_result(modifyList(process, list(timeout = TRUE)), path, 0.1),
    c("Timed out: TRUE", "Shared deadline: 0.1 seconds", "Result file: present"))
  writeLines("invalid serialized result", path)
  failed(function() suppressWarnings(.prism_check_result(process, path, 30)),
    c("result file could not be read", "Exit status: 0", "worker stderr"))
  saveRDS("invalid result type", path)
  failed(function() .prism_check_result(process, path, 30), "did not contain a metadata list")
  bounded <- .prism_check_output(paste0(strrep("x", 100), "TAIL"), 16L)
  stopifnot("long diagnostics must be bounded and preserve their tail" =
      grepl("<truncated; last 16 characters>", bounded, fixed = TRUE) &&
      endsWith(bounded, paste0(strrep("x", 12), "TAIL")) && nchar(bounded) < 80,
    "empty captured streams must be explicit" = identical(.prism_check_output(character()), "<empty>"))
  incomplete <- rawToChar(c(charToRaw("incomplete UTF-8: "), as.raw(195L)))
  Encoding(incomplete) <- "UTF-8"
  stopifnot("a timeout midway through a UTF-8 character must retain readable diagnostics" =
    grepl("incomplete UTF-8:", .prism_check_output(incomplete), fixed = TRUE) &&
      !is.na(nchar(.prism_check_output(incomplete))))

  query <- .prism_check_config
  environment(query) <- environment()
  calls <- list()
  output <- "-O2"
  system2 <- function(command, args, stdout, stderr, timeout) {
    calls[[length(calls) + 1L]] <<- list(command = command, args = args,
      stdout = stdout, stderr = stderr, timeout = timeout)
    if (inherits(output, "error")) stop(output)
    output
  }
  actual <- query("owned-R", "CFLAGS")
  stopifnot("successful queries must retain their exact output" =
      identical(actual, list(status = 0L, output = "-O2")),
    "the outer watchdog must own the complete budget, without per-query truncation" =
      identical(calls[[1L]], list(command = "owned-R", args = c("CMD", "config", "CFLAGS"),
        stdout = TRUE, stderr = TRUE, timeout = 0)))
  output <- structure(c("compiler diagnostic", "configuration detail"), status = 7L, errmsg = "execution detail")
  failed(function() query("owned-R", "CPPFLAGS", defaults = TRUE),
    c("R CMD config CPPFLAGS (default)", "exit status: 7", "execution detail",
      "compiler diagnostic", "configuration detail"))
  stopifnot("default compiler queries must exclude both override files" =
    identical(calls[[2L]]$args, c("CMD", "config", "--no-user-files", "--no-site-files", "CPPFLAGS")))
  output <- structure("timed-out command output", status = 124L)
  failed(function() query("owned-R", "CC"),
    c("R CMD config CC (active)", "exit status: 124", "timed-out command output"))
  output <- simpleError("controlled launch failure")
  failed(function() query("owned-R", "CPICFLAGS"),
    c("R CMD config CPICFLAGS (active)", "could not execute", "controlled launch failure"))
  stopifnot("failed compiler queries must never retry" = length(calls) == 4L)

  variables <- c("R_ENVIRON", "R_ENVIRON_USER", "R_PROFILE", "R_PROFILE_USER")
  prior <- Sys.getenv(variables, unset = NA_character_)
  on.exit({
    Sys.unsetenv(names(prior)[is.na(prior)])
    if (any(!is.na(prior))) do.call(Sys.setenv, as.list(prior[!is.na(prior)]))
  }, add = TRUE)
  startup <- file.path(directory, "owned startup.Rprofile")
  Sys.setenv(R_ENVIRON = "", R_ENVIRON_USER = "", R_PROFILE = "", R_PROFILE_USER = startup)
  writeLines(c('cat("PROBE_STDOUT_DIAGNOSTIC\\n")',
    'cat("PROBE_STDERR_DIAGNOSTIC\\n", file = stderr())',
    'quit(save = "no", status = 23L, runLast = FALSE)'), startup)
  r <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "R.exe" else "R")
  failed(function() prism_check_context(r, directory, profile = "", workdir = directory),
    c("Exit status: 23", "Timed out: FALSE", "Result file: missing",
      "PROBE_STDOUT_DIAGNOSTIC", "PROBE_STDERR_DIAGNOSTIC"), fixture = "startup exit 23")
  writeLines(c("system2 <- function(command, args, ...) {",
    '  if (identical(args[[length(args)]], "CPPFLAGS") && "--no-user-files" %in% args)',
    '    structure("CHILD_CONFIG_FAILURE_DETAIL", status = 19L) else "-O2"',
    "}"), startup)
  message <- failed(function() prism_check_context(r, directory, profile = "", workdir = directory),
    c("Exit status: 1", "Result file: missing", "R CMD config CPPFLAGS (default)",
      "exit status: 19", "CHILD_CONFIG_FAILURE_DETAIL"), fixture = "default CPPFLAGS failure")
  stopifnot("the worker must stop at the failed query without advancing or writing a result" =
    !grepl("R CMD config CPICFLAGS (default)", message, fixed = TRUE))
  # This checks the parent watchdog even when startup is slow; it does not
  # assume the child has reached a compiler query before the deadline.
  late_startup <- file.path(directory, "startup-finished-after-timeout.txt")
  writeLines(c("Sys.sleep(60)", sprintf("writeLines('late startup', %s)",
    encodeString(late_startup, quote = '"'))), startup)
  started <- proc.time()[["elapsed"]]
  failed(function() prism_check_context(r, directory, profile = "", timeout = 0.1, workdir = directory),
    c("Timed out: TRUE", "Shared deadline: 0.1 seconds", "Result file: missing"), fixture = "startup timeout")
  stopifnot("a timed-out launcher's output handles must not keep the probe waiting for its descendant" =
      proc.time()[["elapsed"]] - started < 30,
    "the timed-out descendant must not finish its startup script" = !file.exists(late_startup))
  stopifnot("failed probes must remove their private staging directories" =
    !length(list.files(directory, pattern = "^profile-probe-")))

  # Exercise the actual probe's exit handler with deterministic sharing denials.
  # These fixtures run on every OS, including systems that allow unlinking open files.
  probe <- prism_check_context
  environment(probe) <- environment()
  real_cleanup <- .prism_check_cleanup
  cleanup <- real_cleanup
  cleanup_environment <- new.env(parent = environment(cleanup))
  cleanup_environment$attempts <- 0L
  cleanup_environment$unlink <- function(x, ...) {
    attempts <- cleanup_environment$attempts + 1L
    cleanup_environment$attempts <- attempts
    if (attempts < 3L) 1L else base::unlink(x, ...)
  }
  environment(cleanup) <- cleanup_environment
  .prism_check_cleanup <- cleanup
  failed(function() probe(r, directory, profile = "", timeout = 0.1, workdir = directory),
    c("Timed out: TRUE", "Shared deadline: 0.1 seconds", "Result file: missing"),
    fixture = "startup timeout with transient file locks")
  stopifnot("the real timeout exit handler must retry transient file locks" =
    cleanup_environment$attempts >= 3L && !file.exists(late_startup))

  # A permanent lock must not erase the exit status or captured child output.
  cleanup_environment$unlink <- function(...) 1L
  .prism_check_cleanup <- function(path, previous = NULL) cleanup(path, timeout = 0, previous = previous)
  writeLines(c('cat("ORIGINAL_CLEANUP_STDERR\\n", file = stderr())',
    'quit(save = "no", status = 23L, runLast = FALSE)'), startup)
  error <- tryCatch(probe(r, directory, profile = "", workdir = directory), error = identity)
  stopifnot("a permanent lock must preserve the real probe failure and explain cleanup failure" =
    inherits(error, "error") && all(vapply(c("Exit status: 23", "ORIGINAL_CLEANUP_STDERR",
      "Private probe cleanup failed", "Remaining paths:", "stderr.txt"),
      function(detail) grepl(detail, conditionMessage(error), fixed = TRUE), logical(1L))))
  remaining <- list.files(directory, pattern = "^profile-probe-", full.names = TRUE)
  invisible(lapply(remaining, real_cleanup))
  stopifnot("the permanent-lock fixture must clean its deliberately retained directories" =
    !length(list.files(directory, pattern = "^profile-probe-")))

  writeLines('system2 <- function(...) "-O2"', startup)
  error <- tryCatch(probe(r, directory, profile = "", workdir = directory), error = identity)
  remaining <- list.files(directory, pattern = "^profile-probe-", full.names = TRUE)
  stopifnot("a successful worker must still fail if its private directory cannot be removed" =
      inherits(error, "error") && grepl("Private probe cleanup failed", conditionMessage(error), fixed = TRUE),
    "the successful-worker fixture must have produced its actual metadata result" =
      length(remaining) == 1L && file.exists(file.path(remaining, "result.rds")),
    "a cleanup-only failure must not inherit another probe's diagnostic" =
      !grepl("Exit status: 23", conditionMessage(error), fixed = TRUE))
  invisible(lapply(remaining, real_cleanup))
  stopifnot("the successful-worker fixture must clean its deliberately retained directory" =
    !length(list.files(directory, pattern = "^profile-probe-")))
  cat("PASS: probe failures retain exit status, timeout, result-file state and captured output;\n",
    "compiler query failures name the variable and source, preserve details and never retry;\n",
    "the parent watchdog remains enforced and failed probes clean private staging files.\n")
  invisible(NULL)
}

test_fix_check_flags <- function() {
  directory <- tempfile("prism-persistent-flags-test-")
  stopifnot("private test directory must exist" = dir.create(directory, mode = "0700"))
  on.exit(unlink(directory, recursive = TRUE), add = TRUE)
  prior <- Sys.getenv("R_CHECK_ENVIRON", unset = NA_character_)
  on.exit(if (is.na(prior)) Sys.unsetenv("R_CHECK_ENVIRON") else Sys.setenv(R_CHECK_ENVIRON = prior), add = TRUE)
  original_probe <- prism_check_context
  inherit <- active <- TRUE
  prism_check_context <- function(...) {
    # Force the private test selection and let the worker reject any startup
    # override before a test could reach an actual user check profile.
    result <- original_probe(..., profile = Sys.getenv("R_CHECK_ENVIRON", unset = ""))
    strip <- function(entry) {
      entry$output <- gsub("(^|[[:space:]])-mno-omit-leaf-frame-pointer([[:space:]]|$)", " ", entry$output)
      entry
    }
    result$config$default <- lapply(result$config$default, strip)
    result$config$active <- lapply(result$config$active, strip)
    if (inherit) result$config$default$CFLAGS$output <- paste(result$config$default$CFLAGS$output,
      "-mno-omit-leaf-frame-pointer")
    if (active) result$config$active$CFLAGS$output <- paste(result$config$active$CFLAGS$output,
      "-mno-omit-leaf-frame-pointer")
    result
  }
  repair <- prism_fix_check_flags
  environment(repair) <- environment()
  failed <- function(fun, message) {
    error <- tryCatch({ fun(); NULL }, error = identity)
    stopifnot("the expected safe refusal must occur" = inherits(error, "error") &&
      grepl(message, conditionMessage(error), fixed = TRUE))
  }
  profile <- file.path(directory, "check profile.Renviron")
  original <- charToRaw(paste0("# Existing UTF-8 comment: caf\u00e9.\r\n",
    '_R_CHECK_COMPILATION_FLAGS_KNOWN_="${_R_CHECK_COMPILATION_FLAGS_KNOWN_} -Wpedantic"\r\n',
    "_R_CHECK_SYSTEM_CLOCK_=TRUE\r\n_R_CHECK_FUTURE_FILE_TIMESTAMPS_=TRUE\r\n",
    "_R_CHECK_FUTURE_FILE_TIMESTAMPS_LEEWAY_=5m\r\n"))
  writeBin(original, profile)
  Sys.chmod(profile, "0600")
  Sys.setenv(R_CHECK_ENVIRON = profile)
  before_mode <- file.info(profile)$mode
  inspected <- repair("inspect")
  stopifnot("inspection must not alter the profile" = identical(original, .prism_flag_bytes(profile)),
    "inspection must report inherited provenance" = isTRUE(inspected$origin[["inherited"]]))
  repaired <- repair()
  installed <- .prism_flag_bytes(profile)
  stopifnot("apply must create a verified repair" = identical(repaired$status, "repaired"),
    "the original byte prefix must be preserved" = identical(installed[seq_along(original)], original),
    "the backup must contain the exact original bytes" = identical(.prism_flag_bytes(repaired$backup), original),
    "profile file permissions must be preserved" = identical(before_mode, file.info(profile)$mode))
  count <- length(list.files(directory, all.files = TRUE))
  again <- repair()
  stopifnot("repeated apply must be idempotent" = identical(again$status, "already repaired") &&
    is.null(again$backup) && identical(installed, .prism_flag_bytes(profile)) &&
    identical(count, length(list.files(directory, all.files = TRUE))))
  tail <- charToRaw("# A later user comment stays after undo.\nPRISM_FLAG_TEST_TAIL=keep\n")
  writeBin(c(installed, tail), profile)
  undo <- repair("undo")
  stopifnot("undo must preserve every non-owned byte, including later user additions" =
    identical(.prism_flag_bytes(profile), c(original, tail)),
    "undo must save the exact pre-undo bytes" = identical(.prism_flag_bytes(undo$backup), c(installed, tail)))
  unchanged <- repair("undo")
  stopifnot("undo without a managed block must not write" = identical(unchanged$status, "unchanged") && is.null(unchanged$backup))

  invisible(repair())
  altered <- sub("_R_CHECK_COMPILATION_FLAGS_=TRUE", "_R_CHECK_COMPILATION_FLAGS_=FALSE",
    rawToChar(.prism_flag_bytes(profile)), fixed = TRUE)
  writeBin(charToRaw(altered), profile)
  failed(function() repair("undo"), "managed block has been edited")
  stopifnot("a modified managed block must remain untouched after refusal" =
    identical(.prism_flag_bytes(profile), charToRaw(altered)))
  writeBin(original, profile)
  inherit <- FALSE
  failed(function() repair(), "present only in local overrides")
  stopifnot("a local-only flag must not change the profile" = identical(.prism_flag_bytes(profile), original))
  active <- FALSE
  none <- repair()
  stopifnot("a build without the flag must need no changes" = identical(none$status, "unchanged") &&
    identical(.prism_flag_bytes(profile), original))
  inherit <- active <- TRUE
  invisible(repair())
  inherit <- active <- FALSE
  removed <- repair()
  stopifnot("revalidating another build must remove this tool's obsolete declaration" =
    identical(removed$status, "not needed") && identical(.prism_flag_bytes(profile), original))

  stopifnot("unset, empty and whitespace-only known flags have no tokens" =
    all(vapply(c(NA_character_, "", "  \t "), function(value)
      identical(.prism_check_flag_tokens(value), character()), logical(1L))),
    "nonempty flags retain their order" = identical(.prism_check_flag_tokens(
      "  -Wpedantic \t -Wconversion  "), c("-Wpedantic", "-Wconversion")))
  new_profile <- file.path(directory, "new-user-directory", "check.Renviron")
  canonical <- .prism_check_path(new_profile)
  Sys.setenv(R_CHECK_ENVIRON = new_profile)
  inherit <- active <- TRUE
  created <- repair()
  stopifnot("a new profile must be created without a fictitious old backup" =
    file.exists(new_profile) && is.null(created$backup),
    "profile identity must survive creation under a previously absent directory" =
      identical(canonical, .prism_check_path(new_profile)) && identical(canonical, created$profile))
  invisible(repair("undo"))
  stopifnot("undo must remove an otherwise empty tool-created file" = !file.exists(new_profile),
    "profile identity must survive removal" = identical(canonical, .prism_check_path(new_profile)))
  Sys.setenv(R_CHECK_ENVIRON = "")
  failed(function() repair(), "R_CHECK_ENVIRON disables")

  prefix <- c(charToRaw("# Original Latin-1 byte: "), as.raw(233L), charToRaw("\r\n"))
  sample <- list(runtime = list(version = "4.5.0", platform = "test", home = "/private/test"),
    config = list(default = list(CC = list(output = "cc"))))
  block <- .prism_flag_block(sample, TRUE)
  stopifnot("byte-based block removal must preserve non-UTF-8 comments" =
    identical(.prism_flag_split(c(prefix, block, tail))$bytes, c(prefix, tail)))
  failed(function() .prism_flag_split(c(block, block)), "incomplete or duplicated")
  cat("PASS: R", as.character(getRversion()),
    "persistent profile repair, exact byte preservation, backups, idempotence,\n",
    "undo with later edits, edited-block refusal, inherited-only guard, cross-build\n",
    "revalidation, new-profile cleanup, disabled-profile refusal and unchanged clocks/compiler.\n")
  invisible(NULL)
}

test_check_probe_cleanup()
test_check_probe_failures()
test_fix_check_flags()
