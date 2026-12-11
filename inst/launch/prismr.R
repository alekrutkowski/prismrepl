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

  # Startup has not yet restored .RData, called .First or attached default
  # packages. On Windows Rterm runs its own reader on a separate thread while
  # processing idle events; a later callback at that point competes for input.
  # Enter from a completed top-level task instead, when Rterm is not reading.
  if (interactive()) {
    started <- FALSE
    launch <- function() {
      if (started) return(invisible(NULL))
      started <<- TRUE
      tryCatch(prismrepl::repl(),
        interrupt = function(e) message("Prism launch interrupted; returning to R."),
        error = function(e) message("Prism could not start: ", conditionMessage(e)))
      invisible(NULL)
    }
    if (.Platform$OS.type == "windows") {
      # An explicit, one-shot first expression avoids both a second reader
      # and overriding .First, which can itself be restored from .RData.
      # Any other first expression leaves ordinary R in control.
      base::addTaskCallback(function(expr, value, ok, visible) {
        if (isTRUE(ok) && (identical(expr, 0) || identical(expr, 0L))) launch()
        FALSE
      }, name = "prismrepl-launch")
      message("Prism launcher: type 0 and press Enter to start Prism.")
    } else if (!requireNamespace("later", quietly = TRUE) ||
        utils::packageVersion("later") < "1.4.6") {
      message("Prism launcher requires the optional 'later' package (1.4.6 or newer). ",
              "Install it from the ordinary R prompt, or call prismrepl::repl() directly.")
    } else {
      later::later(launch, delay = 0, loop = later::global_loop())
    }
  }
  invisible(NULL)
}, envir = new.env(parent = baseenv()))
