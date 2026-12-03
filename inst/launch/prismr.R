# Explicit user-owned startup script for the prismr shell launcher.
# Copy this file to start_prismrepl.R as described in the README. This script
# is not sourced by package installation, loading or an ordinary R session.
local({
  wrapper <- Sys.getenv("R_PROFILE_USER", unset = "")
  previous <- Sys.getenv("PRISMREPL_PREVIOUS_PROFILE", unset = "")

  # Restore the original selection before sourcing it. Child R processes and
  # calls to Sys.getenv() in the user's profile must not see the wrapper.
  Sys.unsetenv("PRISMREPL_PREVIOUS_PROFILE")
  if (nzchar(previous)) Sys.setenv(R_PROFILE_USER = previous) else
    Sys.unsetenv("R_PROFILE_USER")

  # R normally selects an explicit profile, or the first existing profile in
  # the initial working directory and R's home directory, in that order.
  profiles <- if (nzchar(previous)) path.expand(previous) else
    c(".Rprofile", path.expand("~/.Rprofile"))
  profiles <- profiles[file.exists(profiles) & !dir.exists(profiles) & file.access(profiles, 4L) == 0L]
  if (length(profiles)) {
    profile <- normalizePath(profiles[[1L]], winslash = "/", mustWork = TRUE)
    same <- nzchar(wrapper) && identical(profile,
      normalizePath(path.expand(wrapper), winslash = "/", mustWork = FALSE))
    if (.Platform$OS.type == "windows" && nzchar(wrapper))
      same <- same || identical(tolower(profile), tolower(normalizePath(
        path.expand(wrapper), winslash = "/", mustWork = FALSE)))
    if (same) {
      warning("Prism startup wrapper cannot source itself; skipping the recursive profile.", call. = FALSE)
    } else {
      sys.source(profile, envir = globalenv(), keep.source = getOption("keep.source", FALSE))
    }
  }

  # Do not open the console here: R has not yet restored .RData, called .First
  # or attached its default packages. later's automatic global event loop runs
  # callbacks at the top-level prompt. Ordinary scripted R remains ordinary R.
  if (interactive()) {
    if (!requireNamespace("later", quietly = TRUE) ||
        utils::packageVersion("later") < "1.4.6") {
      message("Prism launcher requires the optional 'later' package (1.4.6 or newer). ",
              "Install it from the ordinary R prompt, or call prismrepl::repl() directly.")
    } else {
      started <- FALSE
      later::later(function() {
        if (started) return(invisible(NULL))
        started <<- TRUE
        tryCatch(prismrepl::repl(),
          interrupt = function(e) message("Prism launch interrupted; returning to R."),
          error = function(e) message("Prism could not start: ", conditionMessage(e)))
        invisible(NULL)
      }, delay = 0, loop = later::global_loop())
    }
  }
  invisible(NULL)
}, envir = new.env(parent = baseenv()))
