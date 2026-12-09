# Offline developer tests; no network and no installed-package dependency.
# Run from the repository root: Rscript --vanilla tools/test-check-clock.R
local({
  arguments <- commandArgs(trailingOnly = FALSE)
  script <- sub("^--file=", "", arguments[grepl("^--file=", arguments)])
  here <- if (length(script)) dirname(normalizePath(script[[1L]])) else "tools"
  env <- new.env(parent = baseenv())
  sys.source(file.path(here, "check-clock.R"), envir = env)
  origin <- as.double(as.POSIXct("2026-11-25 12:00:00", tz = "UTC"))
  cases <- 0L
  assert <- function(value, label) {
    if (!isTRUE(value)) stop(label, call. = FALSE)
    cases <<- cases + 1L
  }
  # Construct IMF-fixdates independently of the parser and of LC_TIME.
  http_date <- function(seconds) {
    value <- as.POSIXlt(seconds, origin = "1970-01-01", tz = "UTC")
    sprintf("%s, %02d %s %04d %02d:%02d:%02d GMT",
      c("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")[[value$wday + 1L]],
      value$mday, c("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug",
        "Sep", "Oct", "Nov", "Dec")[[value$mon + 1L]],
      value$year + 1900L, value$hour, value$min, as.integer(value$sec))
  }
  answer <- function(seconds, status = 200L, extra = character(),
      verified = TRUE, fresh = TRUE) {
    list(headers = c(paste0("HTTP/2 ", status, "\r\n"),
      paste0("Date: ", http_date(seconds), "\r\n"), extra, "\r\n"),
      status = status, tls_verified = verified, cache_busted = fresh)
  }
  reader <- function(wall_adjustment = rep(0, 8L), elapsed = c(0, 0, 2, 2, 4, 4, 6, 6)) {
    position <- 0L
    function() {
      position <<- position + 1L
      list(wall = origin + elapsed[[position]] + wall_adjustment[[position]],
        elapsed = elapsed[[position]])
    }
  }
  transport <- function(offsets = c(0, 0, 0), extras = rep(list(character()), 3L),
      unavailable = integer(), statuses = c(200L, 204L, 200L),
      verified = rep(TRUE, 3L), fresh = rep(TRUE, 3L)) {
    position <- 0L
    function(url, timeout) {
      position <<- position + 1L
      if (position %in% unavailable)
        stop("unreachable proxy https://private-user:private-secret@invalid/", call. = FALSE)
      answer(origin + c(1, 3, 5)[[position]] + offsets[[position]],
        status = statuses[[position]], extra = extras[[position]],
        verified = verified[[position]], fresh = fresh[[position]])
    }
  }
  run <- function(fetch = transport(), now = reader(), ...) {
    env$prism_check_clock(fetch = fetch, now = now, ...)
  }
  rejected <- function(expression, label, pattern = NULL) {
    result <- tryCatch(force(expression), error = function(e) e)
    assert(inherits(result, "prism_clock_error"), paste(label, "must fail closed"))
    assert(is.data.frame(result$observations) && nrow(result$observations) == 3L,
      paste(label, "must retain bounded evidence"))
    if (!is.null(pattern)) assert(grepl(pattern, conditionMessage(result)),
      paste(label, "must explain the failed check"))
    result
  }

  snapshot <- function() {
    out <- list(options = options(), environment = as.list(Sys.getenv()),
      locale = Sys.getlocale(), timezone = Sys.getenv("TZ", unset = NA_character_),
      seed_exists = exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE))
    if (out$seed_exists) out$seed <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    out
  }
  assert_unchanged <- function(before, label) {
    after <- snapshot()
    changed <- function(a, b) {
      keys <- union(names(a), names(b))
      keys[!vapply(keys, function(key) identical(a[[key]], b[[key]]), logical(1L))]
    }
    # Report names only; never dump options or environment values, which may
    # contain credentials on CI. Named comparisons ignore enumeration order.
    opts <- changed(before$options, after$options)
    vars <- changed(before$environment, after$environment)
    assert(!length(opts), paste0(label, ": changed options: ", paste(opts, collapse = ", ")))
    assert(!length(vars), paste0(label, ": changed environment variables: ", paste(vars, collapse = ", ")))
    assert(identical(before$locale, after$locale) && identical(before$timezone, after$timezone),
      paste(label, "must preserve locale and timezone"))
    assert(identical(before$seed_exists, after$seed_exists) && identical(before$seed, after$seed),
      paste(label, "must preserve R random-number state"))
  }
  before <- snapshot()

  # Test actual transport arguments without opening a socket.
  requests <- list()
  mock_request <- function(url, redirect, verify, timeout, TLS) {
    requests[[length(requests) + 1L]] <<- list(url = url, redirect = redirect,
      verify = verify, timeout = timeout, TLS = TLS)
    out <- answer(origin)$headers
    attr(out, "status") <- 200L
    out
  }
  invisible(env$.prism_clock_fetch("https://cran.r-project.org/", 10L, mock_request))
  invisible(env$.prism_clock_fetch("https://cran.r-project.org/", 10L, mock_request))
  assert(all(vapply(requests, function(x) isTRUE(x$verify) && identical(x$TLS, "1.2") &&
    identical(x$redirect, FALSE) && identical(x$timeout, 10L), logical(1))),
    "transport must keep TLS verification and a bounded timeout enabled")
  assert(!identical(requests[[1L]]$url, requests[[2L]]$url) &&
    all(vapply(requests, function(x) startsWith(x$url,
      "https://cran.r-project.org/?prism-clock="), logical(1))),
    "cache keys must be unique and remain on the fixed HTTPS source")
  invalid_url <- tryCatch(env$.prism_clock_fetch("http://cran.r-project.org/",
    10L, mock_request), error = function(e) e)
  assert(inherits(invalid_url, "error") && length(requests) == 2L,
    "insecure or unlisted URLs must be rejected before transport")
  certificate_failure <- function(...) stop("SSL certificate verification failed", call. = FALSE)
  assert(inherits(tryCatch(env$.prism_clock_fetch("https://cran.r-project.org/", 10L,
    certificate_failure), error = function(e) e), "error"),
    "certificate verification failures must never trigger an insecure retry")

  counter_request <- NULL
  mock_counter <- function(command, args, stdout, stderr, timeout) {
    counter_request <<- list(command = command, args = args, stdout = stdout,
      stderr = stderr, timeout = timeout)
    sprintf("%.6f %.6f", origin, 123.5)
  }
  counter <- env$.prism_clock_command("fixed-interpreter", "fixed-script",
    "test-monotonic", mock_counter)
  assert(identical(counter$wall, origin) && identical(counter$elapsed, 123.5) &&
    identical(counter_request$timeout, 3L), "independent counter reads must have bounded execution")
  bad_counter <- function(...) "not a monotonic counter"
  assert(inherits(tryCatch(env$.prism_clock_command("fixed-interpreter", "fixed-script",
    "test-monotonic", bad_counter), error = function(e) e), "error"),
    "malformed counter output must fail closed")
  slow_counter <- function(...) structure(character(), status = 124L)
  assert(inherits(tryCatch(env$.prism_clock_command("fixed-interpreter", "fixed-script",
    "test-monotonic", slow_counter), error = function(e) e), "error"),
    "counter timeout must fail closed")
  # Exercise the direct argv path independently of the host OS. A synthetic
  # PowerShell path is sufficient because the injected runner never executes it.
  root <- tempfile("clock-windows-fixture-")
  ps <- file.path(root, "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
  dir.create(dirname(ps), recursive = TRUE)
  file.create(ps)
  calls <- list()
  direct <- function(command, args, stdout, stderr, timeout) {
    calls[[length(calls) + 1L]] <<- list(command = command, args = args, timeout = timeout)
    if (identical(command, "python-fixture")) return(structure(character(), status = 124L))
    sprintf("%.6f %.6f", origin, 123.5)
  }
  fallback <- env$.prism_clock_windows(find = function(...) "python-fixture",
    run = direct, system_root = root)
  assert(identical(fallback$source, "windows-stopwatch") && length(calls) == 2L &&
    identical(calls[[1L]]$timeout, 3L) && identical(calls[[2L]]$timeout, 10L) &&
    identical(calls[[2L]]$args[1:4], c("-NoLogo", "-NoProfile", "-NonInteractive", "-Command")) &&
    startsWith(calls[[2L]]$args[[5L]], "if(-not "),
    "Windows fallback must use bounded, unquoted argument-vector execution")
  preferred <- env$.prism_clock_windows(find = function(...) "python-fixture",
    run = mock_counter, system_root = root)
  assert(identical(preferred$source, "python-monotonic") &&
    identical(counter_request$args[1:3], c("-I", "-S", "-c")),
    "Windows Python clock must use isolated startup and raw argv")
  assert(inherits(tryCatch(env$.prism_clock_windows(find = function(...) "",
    run = bad_counter, system_root = root), error = identity), "error"),
    "Windows invalid counter output must fail closed")
  unlink(root, recursive = TRUE)

  switched <- reader()
  position <- 0L
  mixed <- function() {
    position <<- position + 1L
    stamp <- switched()
    stamp$source <- if (position == 3L) "other-counter" else "first-counter"
    stamp
  }
  assert(inherits(tryCatch(env$prism_check_clock(fetch = transport(), now = mixed),
    error = identity), "prism_clock_error"), "changing monotonic sources must fail closed")
  ok <- run()
  assert(isTRUE(ok$verified) && sum(ok$observations$accepted) == 3L,
    "three agreeing fresh sources must verify")
  assert(identical(ok$verified_at, "2026-11-25T12:00:06Z") &&
    identical(ok$elapsed_seconds, 6), "evidence must record exact UTC and elapsed time")
  assert(all(ok$observations$offset_seconds == 0.5) &&
    all(ok$observations$duration_seconds == 2), "offsets must account for round trips")
  assert(!any(grepl("[?]", ok$observations$url)), "audit URLs must not contain cache tokens")
  fallback <- run(fetch = transport(unavailable = 1L))
  assert(isTRUE(fallback$verified) && sum(fallback$observations$accepted) == 2L,
    "two independent fallback sources must verify")
  assert(!any(grepl("private-user|private-secret", capture.output(str(fallback)))),
    "transport exception details must not leak proxy credentials")

  invisible(rejected(run(fetch = transport(unavailable = 1:3)), "offline sources", "two independent"))
  invisible(rejected(run(fetch = transport(unavailable = 2:3)), "a single source", "two independent"))
  invisible(rejected(run(fetch = transport(offsets = c(0, 12, 0))),
    "source disagreement", "disagree"))
  invisible(rejected(run(fetch = transport(offsets = rep(60, 3))),
    "sixty-second clock skew", "skewed"))
  invisible(rejected(run(fetch = transport(offsets = rep(-300, 3))),
    "five-minute clock skew", "skewed"))
  invisible(rejected(run(fetch = transport(offsets = rep(58, 3))),
    "uncertain near-limit skew", "skewed"))
  invisible(rejected(run(fetch = transport(extras = list(character(), character(), "Age: 90"))),
    "cached stale time", "stale"))
  invisible(rejected(run(fetch = transport(extras = list("Age: nonsense", character(), character()))),
    "malformed cache age", "stale"))
  invisible(rejected(run(fetch = transport(extras = list("X-Cache: HIT", character(), character()))),
    "cached response without age", "stale"))
  invisible(rejected(run(fetch = transport(extras = list("Warning: 110 stale", character(), character()))),
    "stale response warning", "stale"))
  invisible(rejected(run(fetch = transport(verified = c(FALSE, FALSE, TRUE))),
    "unverified certificates", "two independent"))
  invisible(rejected(run(fetch = transport(fresh = c(FALSE, FALSE, TRUE))),
    "missing cache prevention", "two independent"))
  invisible(rejected(run(fetch = transport(statuses = c(302L, 500L, 200L))),
    "redirect or failed response", "two independent"))
  invisible(rejected(run(now = reader(wall_adjustment = c(0, 0, 10, 10, 10, 10, 10, 10))),
    "wall clock jump", "Clock changed"))
  invisible(rejected(run(now = reader(wall_adjustment = c(0, 0, 3, 0, 0, 0, 0, 0))),
    "temporary wall clock jump", "unstable"))
  invisible(rejected(run(now = reader(elapsed = c(0, 0, 20, 20, 22, 22, 24, 24))),
    "excessive request duration", "unstable"))

  proxy <- answer(origin)
  proxy$headers <- c("HTTP/1.1 200 Connection established\r\n",
    "Date: Thu, 01 Jan 1970 00:00:00 GMT\r\n", "\r\n", proxy$headers)
  assert(identical(env$.prism_clock_headers(proxy)$remote, origin),
    "the final server Date must override proxy CONNECT dates")
  repeated <- answer(origin, extra = paste0("Date: ", http_date(origin + 10)))
  bad_dates <- list("Wed, 31 Feb 2026 12:00:00 GMT", "Wed, 25 Nov 2026 12:00:00 PST",
    "Thu, 25 Nov 2026 12:00:00 GMT", "Wed, 25 Nov 2026 12:00:99 GMT",
    "$(do-not-run)", paste0(http_date(origin), "\r\nAge: 0"))
  invisible(lapply(bad_dates, function(value) {
    result <- tryCatch(env$.prism_clock_http_date(value), error = function(e) e)
    assert(inherits(result, "error"), "malformed or injected Date must be rejected")
  }))
  assert(inherits(tryCatch(env$.prism_clock_headers(repeated),
    error = function(e) e), "error"), "duplicate Date headers must be rejected")
  assert(identical(env$.prism_clock_http_date("Thu, 29 Feb 2024 01:02:03 GMT"),
    as.double(as.POSIXct("2024-02-29 01:02:03", tz = "UTC"))), "valid leap days must parse")
  assert(inherits(tryCatch(run(tolerance = 300), error = function(e) e), "error"),
    "callers must not weaken the sixty-second bound")
  assert(inherits(tryCatch(run(timeout = 11L), error = function(e) e), "error"),
    "callers must not exceed the bounded network budget")

  assert_unchanged(before, "mocked clock verification")

  # Test preservation even when a subprocess helper modifies caller state or
  # throws. Exercise both an existing and a previously absent setting.
  fixture <- function(command, args, timeout, error_on_status, cleanup_tree, echo) {
    stopifnot(identical(timeout, 3L), identical(error_on_status, FALSE),
      identical(cleanup_tree, TRUE), identical(echo, FALSE))
    options(digits = 4L, prism.clock.test.option = TRUE)
    Sys.setenv(PRISM_CLOCK_TEST_NEW = "fixture")
    Sys.unsetenv("PRISM_CLOCK_TEST_EXISTING")
    set.seed(123L)
    if (identical(command, "fail")) stop("fixture failure", call. = FALSE)
    if (identical(command, "timeout")) return(list(stdout = "", stderr = "",
      status = NA_integer_, timeout = TRUE))
    list(stdout = sprintf("%.6f %.6f\n", origin, 123.5), stderr = "",
      status = 0L, timeout = FALSE)
  }
  (function() {
    previous <- Sys.getenv("PRISM_CLOCK_TEST_EXISTING", unset = NA_character_)
    on.exit(if (is.na(previous)) Sys.unsetenv("PRISM_CLOCK_TEST_EXISTING") else
      Sys.setenv(PRISM_CLOCK_TEST_EXISTING = previous), add = TRUE)
    Sys.setenv(PRISM_CLOCK_TEST_EXISTING = "preserve me")
    fixture_before <- snapshot()
    actual <- env$.prism_clock_argv("success", character(), TRUE, TRUE, 3L, run = fixture)
    assert(identical(actual, sprintf("%.6f %.6f", origin, 123.5)),
      "state preservation must not alter captured output")
    assert_unchanged(fixture_before, "successful subprocess")
    assert(inherits(tryCatch(env$.prism_clock_argv("fail", character(), TRUE, TRUE,
      3L, run = fixture), error = identity), "error"), "subprocess errors must propagate")
    assert_unchanged(fixture_before, "failed subprocess")
    timed <- env$.prism_clock_argv("timeout", character(), TRUE, TRUE, 3L, run = fixture)
    assert(identical(attr(timed, "status"), 124L), "timeout must retain its failure status")
    assert_unchanged(fixture_before, "timed-out subprocess")
    # Exercise the branch with an existing seed as well. Restore the fixture's
    # own setup on exit, independently of the probe under test.
    if (fixture_before$seed_exists) on.exit(assign(".Random.seed", fixture_before$seed,
      envir = .GlobalEnv), add = TRUE) else on.exit({
        if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE))
          rm(".Random.seed", envir = .GlobalEnv)
      }, add = TRUE)
    set.seed(987L)
    seeded <- snapshot()
    invisible(env$.prism_clock_argv("success", character(), TRUE, TRUE, 3L, run = fixture))
    assert_unchanged(seeded, "subprocess with existing RNG state")
  })()
  assert_unchanged(before, "state-preservation fixtures")

  # Namespace initialization is not a clock check. Initialize the installed
  # subprocess dependency explicitly, then retain the full invariance checks
  # for actual probes separately from the mocked/network-free verification.
  stopifnot("the installed processx dependency must load" = requireNamespace("processx", quietly = TRUE))
  before_real <- snapshot()
  # Exercise real direct argv even on POSIX, where the normal probe uses /proc.
  python <- unname(Sys.which(if (.Platform$OS.type == "windows") "python" else "python3"))
  if (nzchar(python)) {
    actual <- env$.prism_clock_command(python,
      c("-I", "-S", "-c", "import time; print('%.6f %.6f' % (time.time(), time.monotonic()))"),
      "python-monotonic", run = env$.prism_clock_argv)
    assert(is.finite(actual$elapsed) && abs(actual$wall - as.double(Sys.time())) < 10,
      "direct argv transport must capture the real clock output")
  }
  native_counter <- env$.prism_clock_now()
  assert(is.finite(native_counter$wall) && is.finite(native_counter$elapsed) &&
    native_counter$source %in% c("linux-proc-uptime", "windows-stopwatch", "python-monotonic"),
    "the host must provide an independent native monotonic counter without network access")
  assert_unchanged(before_real, "real clock probes")
  cat("Clock verification: ", cases, " offline assertions passed on R ",
    as.character(getRversion()), ". No network requests made.\n", sep = "")
})
