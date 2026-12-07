# End-to-end event tests for the shared editing paths. Use the actual keymap.
enhance_event <- function(key = "", text = "", type = if (nzchar(text)) "text" else "key",
    modifiers = character()) list(type = type, key = key, text = text,
      modifiers = modifiers, truncated = FALSE)
enhance_text <- function(s) paste0(s$chars, collapse = "")
enhance_config <- function(...) repl_config(color = FALSE, settings_file = NULL, ...)
enhance_step <- function(s, event, config = enhance_config(), history = character(), envir = baseenv())
  .editor_step(s, event, history, envir, config)
enhance_assert_buffer <- function(s) {
  expect_identical(s$chars, .editor_graphemes(enhance_text(s)))
  expect_equal(s$bytes, nchar(enhance_text(s), type = "bytes"))
  expect_equal(s$line_count, stringi::stri_count_fixed(enhance_text(s), "\n") + 1L)
  expect_true(s$cursor >= 0L && s$cursor <= length(s$chars))
  expect_equal(s$undo_cost, sum(vapply(s$undo, `[[`, numeric(1L), "cost")))
}

test_that("console shortcuts distinguish yank, undo, redo and rejected edits", {
  cfg <- enhance_config(max_paste = 5L, max_lines = 1L)
  undo <- enhance_event("z", modifiers = "ctrl")
  redo <- enhance_event("y", modifiers = "ctrl")
  yank <- enhance_event("y", modifiers = "alt")
  initial <- .editor_state("abc")
  cut <- enhance_step(initial, enhance_event("u", modifiers = "ctrl"), cfg)
  expect_identical(enhance_text(cut), "")
  expect_identical(cut$kill, "abc")
  expect_identical(enhance_text(enhance_step(cut, yank, cfg)), "abc")
  restored <- enhance_step(cut, undo, cfg)
  expect_identical(enhance_text(restored), "abc")
  rejected <- enhance_step(restored, enhance_event(text = "too long", type = "paste"), cfg)
  expect_match(rejected$overlay, "Input limit", fixed = TRUE)
  expect_identical(rejected$redo, restored$redo)
  expect_identical(rejected$undo, restored$undo)
  redone <- enhance_step(rejected, redo, cfg)
  expect_identical(enhance_text(redone), "")
  expect_match(enhance_step(redone, redo, cfg)$overlay, "Nothing to redo", fixed = TRUE)
  expect_match(enhance_step(initial, undo, cfg)$overlay, "Nothing to undo", fixed = TRUE)
  enhance_assert_buffer(redone)
  # Cursor motion is not a new edit and does not invalidate a redo branch.
  moved <- enhance_step(restored, enhance_event("left"), cfg)
  expect_identical(moved$redo, restored$redo)
  expect_length(enhance_step(moved, enhance_event(text = "x"), cfg)$redo, 0L)
})

test_that("Unicode, multiline paste, backspace and delete are reversible", {
  cfg <- enhance_config(autopair = FALSE)
  s0 <- .editor_state("a")
  s1 <- enhance_step(s0, enhance_event(text = "\u0301"), cfg)
  s2 <- enhance_step(s1, enhance_event(text = "\r\n\U0001f469\u200d\U0001f4bb", type = "paste"), cfg)
  s3 <- enhance_step(s2, enhance_event("backspace"), cfg)
  s3$cursor <- 0L
  s4 <- enhance_step(s3, enhance_event("delete"), cfg)
  states <- list(s0, s1, s2, s3, s4)
  invisible(lapply(states, enhance_assert_buffer))
  s <- s4
  for (i in 4:1) {
    s <- .editor_undo(s)
    expect_identical(s$chars, states[[i]]$chars)
    enhance_assert_buffer(s)
  }
  for (i in 2:5) {
    s <- .editor_undo(s, redo = TRUE)
    expect_identical(s$chars, states[[i]]$chars)
    enhance_assert_buffer(s)
  }
})

test_that("seeded edit deltas round trip against full reference snapshots", {
  withr::local_seed(478L)
  pieces <- c("", "x", "\n", "\u0301", "\U0001f1e7\U0001f1ea", "\U0001f469\u200d\U0001f4bb", "text")
  start <- .editor_state("a\nb")
  snapshots <- list(start)
  s <- start
  for (i in seq_len(75L)) {
    endpoints <- sort(sample.int(length(s$chars) + 1L, 2L, replace = TRUE) - 1L)
    next_state <- .editor_replace(s, endpoints[[1L]], endpoints[[2L]], sample(pieces, 1L))
    if (!identical(next_state$chars, s$chars)) snapshots[[length(snapshots) + 1L]] <- next_state
    s <- next_state
    enhance_assert_buffer(s)
  }
  expect_length(s$undo, length(snapshots) - 1L)
  for (i in rev(seq_len(length(snapshots) - 1L))) {
    s <- .editor_undo(s)
    expect_identical(s$chars, snapshots[[i]]$chars)
    enhance_assert_buffer(s)
  }
  for (i in seq.int(2L, length(snapshots))) {
    s <- .editor_undo(s, redo = TRUE)
    expect_identical(s$chars, snapshots[[i]]$chars)
    enhance_assert_buffer(s)
  }
})

test_that("completion and history recall are undoable; cancelled search does not edit history", {
  cfg <- enhance_config()
  e <- new.env(parent = emptyenv()); e$alphabet <- 1L
  s <- enhance_step(.editor_state("alph"), enhance_event("tab"), cfg, envir = e)
  expect_identical(enhance_text(s), "alphabet")
  expect_identical(enhance_text(.editor_undo(s)), "alph")
  expect_identical(enhance_text(.editor_undo(.editor_undo(s), TRUE)), "alphabet")
  history <- c("old entry", "last entry")
  initial <- .editor_state("draft", history)
  recalled <- enhance_step(initial, enhance_event("p", modifiers = "ctrl"), cfg, history)
  expect_identical(enhance_text(recalled), "last entry")
  expect_identical(.editor_undo(recalled)$history_index, initial$history_index)
  searching <- enhance_step(initial, enhance_event("r", modifiers = "ctrl"), cfg, history)
  expect_identical(enhance_text(searching), "last entry")
  cancelled <- enhance_step(searching, enhance_event("escape"), cfg, history)
  expect_identical(cancelled$chars, initial$chars)
  expect_identical(cancelled$undo, initial$undo)
  accepted <- enhance_step(searching, enhance_event("enter"), cfg, history)
  expect_identical(enhance_text(.editor_undo(accepted)), "draft")
})

test_that("reindent is idempotent and preserves syntax and literal contents", {
  inputs <- c("x <- DT %>%\n.[age > 18] %>%\n.[, .(\nmean = mean(x),\nn = .N\n), by = g]",
    "f <- function(x) {\n  if (x > 0) {\n x + 1\n} else {\n 0\n}\n}\n",
    "x <- list(\n a = 'one\n  two',\n b = 2\n)\n",
    "x <- 1 +\n # continuation\n 2\n")
  for (input in inputs) {
    out <- .reindent_source(input)
    expect_identical(parse(text = out, keep.source = FALSE), parse(text = input, keep.source = FALSE))
    expect_identical(.reindent_source(out), out)
    expect_equal(stringi::stri_count_fixed(out, "\n"), stringi::stri_count_fixed(input, "\n"))
  }
  cfg <- enhance_config()
  initial <- .editor_state(inputs[[1L]])
  indented <- enhance_step(initial, enhance_event("f4"), cfg)
  expect_identical(enhance_text(indented), .reindent_source(inputs[[1L]]))
  expect_identical(.editor_undo(indented)$chars, initial$chars)
  expect_identical(.editor_undo(.editor_undo(indented), TRUE)$chars, indented$chars)
})

test_that("signatures handle nested calls, named arguments, comments and opt-out", {
  withr::local_options(list(prismrepl.signatures = TRUE))
  e <- new.env(parent = baseenv())
  e$f <- function(alpha, beta, ...) NULL
  e$g <- function(x, y) NULL
  signature <- function(text) .editor_signature(.editor_state(text), e)
  expect_identical(signature("f(g(1, "), "g(x, [y])")
  expect_identical(signature("f(g(1, 2), "), "f(alpha, [beta], ...)")
  expect_identical(signature("f(beta = "), "f(alpha, [beta], ...)")
  expect_identical(signature('f("a,b", '), "f(alpha, [beta], ...)")
  expect_identical(signature("f(1, # comma, in comment\n"), "f(alpha, [beta], ...)")
  expect_null(signature("f(1)"))
  expect_null(signature(":import a.csv"))
  expect_null(signature(paste0("f(", strrep(" ", 4096L))))
  delayedAssign("pending", stop("must not force"), assign.env = e)
  expect_null(signature("pending("))
  expect_identical(unname(binding_info(e, "pending")), "promise")
  options(prismrepl.signatures = FALSE)
  expect_null(signature("f("))
})

test_that("both source editors support complete find/replace/undo event workflows", {
  cfg <- enhance_config()
  apply <- function(s, event) .function_editor_apply(s, event, cfg, baseenv())
  for (script in c(FALSE, TRUE)) {
    state <- .function_editor_state("abc ABC a.c")
    state$script <- script
    find <- apply(state, enhance_event("f3"))
    expect_true(find$searching)
    find <- apply(find, enhance_event(text = "abc"))
    find <- apply(find, enhance_event("enter"))
    expect_false(find$searching)
    expect_length(find$editor$find_spans$starts, 2L)
    expect_equal(find$editor$cursor, 0L)
    next_match <- apply(find, enhance_event("n", modifiers = "ctrl"))
    expect_equal(next_match$editor$cursor, 4L)
    wrap <- apply(next_match, enhance_event("n", modifiers = "ctrl"))
    expect_equal(wrap$editor$cursor, 0L)
    replace <- apply(find, enhance_event("f6"))
    replace <- apply(replace, enhance_event(text = "abc"))
    replace <- apply(replace, enhance_event("enter"))
    expect_identical(replace$search_field, "replacement")
    replace <- apply(replace, enhance_event(text = "xyz"))
    replace <- apply(replace, enhance_event("enter"))
    expect_identical(enhance_text(replace$editor), "xyz ABC a.c")
    undone <- apply(replace, enhance_event("z", modifiers = "ctrl"))
    expect_identical(undone$editor$chars, state$editor$chars)
    redone <- apply(undone, enhance_event("y", modifiers = "ctrl"))
    expect_identical(redone$editor$chars, replace$editor$chars)
    all <- apply(undone, enhance_event("f7"))
    all <- apply(all, enhance_event(text = "abc"))
    all <- apply(all, enhance_event("enter"))
    all <- apply(all, enhance_event("enter")) # empty replacement deletes matches
    expect_identical(enhance_text(all$editor), "  a.c")
    expect_identical(.editor_undo(all$editor)$chars, state$editor$chars)
    cancel <- apply(apply(state, enhance_event("f7")), enhance_event("escape"))
    expect_false(cancel$searching)
    expect_identical(cancel$editor$chars, state$editor$chars)
  }
})

test_that("replace-all rejects growth beyond input limits without modifying undo history", {
  s <- .function_editor_state("x x")
  s$query <- "x"; s$replacement <- "lengthy"
  rejected <- .function_editor_replace_matches(s, enhance_config(max_paste = 4L), all = TRUE)
  expect_identical(rejected$editor$chars, s$editor$chars)
  expect_identical(rejected$editor$undo, s$editor$undo)
  expect_match(rejected$status, "Input limit", fixed = TRUE)
})

test_that("scripts preserve UTF-8 BOM, CRLF and absent final newline on disk", {
  directory <- withr::local_tempdir()
  path <- file.path(directory, "my script.R")
  bom <- as.raw(c(239L, 187L, 191L))
  original <- c(bom, charToRaw(enc2utf8("# caf\u00e9\r\nx <- 1")))
  writeBin(original, path)
  cfg <- enhance_config()
  target <- .script_edit_target(path, cfg)
  expect_identical(target$source, enc2utf8("# caf\u00e9\nx <- 1"))
  expect_true(target$bom)
  expect_identical(target$newline, "\r\n")
  saved <- .script_edit_save(target, target$source)
  expect_true(saved$ok)
  expect_identical(readBin(path, "raw", n = 100L), original)
  again <- .script_edit_save(saved$target, "x <- 2\n")
  expect_true(again$ok)
  expect_identical(readBin(path, "raw", n = 100L), c(bom, charToRaw("x <- 2\r\n")))
  expect_error(.script_edit_target(directory, cfg), "directory")
  expect_error(.script_edit_target(path, enhance_config(max_paste = 1L)), "max_paste")
  writeBin(as.raw(c(120L, 0L, 121L)), path)
  expect_error(.script_edit_target(path, cfg), "NUL")
  writeBin(as.raw(255L), path)
  expect_error(.script_edit_target(path, cfg), "UTF-8")
})

test_that("script editing requires explicit save or discard and F5 stages without evaluating", {
  cfg <- enhance_config()
  s <- .function_editor_state("x <- 1")
  s$script <- TRUE
  apply <- function(s, event) .function_editor_apply(s, event, cfg, baseenv())
  s <- apply(s, enhance_event(text = "#"))
  close <- apply(s, enhance_event("x", modifiers = "ctrl"))
  expect_false(close$quit)
  expect_match(close$status, "Unsaved changes", fixed = TRUE)
  expect_true(apply(close, enhance_event("x", modifiers = "ctrl"))$quit)
  expect_true(apply(s, enhance_event("s", modifiers = "ctrl"))$save)
  staged <- apply(s, enhance_event("f5"))
  expect_true(staged$quit)
  expect_false(staged$save)
  expect_identical(staged$staged, enhance_text(s$editor))
})

test_that("the live source editor computes signatures once per idle period", {
  cfg <- enhance_config()
  e <- new.env(parent = baseenv()); e$f <- function(x) x
  target <- .function_edit_target("f", e)
  timeout <- enhance_event(type = "timeout")
  events <- c(rep(list(timeout), 7L), list(enhance_event(text = "#")),
    rep(list(timeout), 7L), list(enhance_event("x", modifiers = "ctrl")))
  calls <- 0L; cursor <- 0L
  local_mocked_bindings(
    .viewer_start = function(...) list(handle = TRUE, guard = NULL, shared = FALSE),
    .viewer_finish = function(...) invisible(NULL),
    term_size = function() c(width = 100L, height = 20L),
    term_write = function(...) invisible(NULL),
    term_read = function(...) { cursor <<- cursor + 1L; events[[cursor]] },
    .editor_signature = function(...) { calls <<- calls + 1L; "test signature" })
  result <- .run_function_editor(target, e, cfg)
  expect_equal(calls, 2L)
  expect_false(result$saved)
  expect_true(result$dirty)
})

test_that("undo and redo restore automatic delimiter pairs and their cursor metadata", {
  cfg <- enhance_config(autopair = TRUE)
  initial <- .editor_state("f")
  paired <- enhance_step(initial, enhance_event(text = "("), cfg)
  expect_identical(enhance_text(paired), "f()")
  expect_equal(paired$cursor, 2L)
  expect_length(paired$autopairs$close, 1L)
  undone <- .editor_undo(paired)
  expect_identical(undone$chars, initial$chars)
  expect_null(undone$autopairs)
  redone <- .editor_undo(undone, redo = TRUE)
  expect_identical(redone$autopairs, paired$autopairs)
  expect_equal(redone$cursor, paired$cursor)
  deleted <- enhance_step(redone, enhance_event("backspace"), cfg)
  expect_identical(enhance_text(deleted), "f")
  expect_identical(.editor_undo(deleted)$autopairs, paired$autopairs)
})

test_that("legacy preferences migrate yank while explicit new remappings are preserved", {
  path <- tempfile(fileext = ".dcf"); on.exit(unlink(path), add = TRUE)
  writeLines(c("Version: 1", "Key-yank: Ctrl+Y"), path)
  old <- .read_preferences(path, strict = TRUE)$keybindings
  expect_identical(old$yank, "Alt+Y")
  expect_identical(old$redo, "Ctrl+Y")
  writeLines(c("Version: 1", "Key-yank: Ctrl+Y", "Key-redo: Alt+R"), path)
  explicit <- .read_preferences(path, strict = TRUE)$keybindings
  expect_identical(explicit$yank, "Ctrl+Y")
  expect_identical(explicit$redo, "Alt+R")
})


test_that("find spans and cursor positions use zero-based grapheme indices", {
  # The first and last graphemes, an adjacent match, and a match inside a
  # combining grapheme must all remain in bounds, including across lines.
  editor <- .editor_state("abc ABC a.c")
  locations <- .editor_find_locations(editor, "abc")
  expect_identical(locations$starts, c(0L, 4L))
  expect_identical(locations$ends, c(2L, 6L))
  expect_identical(.editor_find_locations(editor, "a.c")$starts, 8L)
  expect_identical(.editor_find_locations(editor, "a.c")$ends, 10L)
  expect_length(.editor_find_locations(editor, "missing")$starts, 0L)
  expect_length(.editor_find_locations(editor, "")$ends, 0L)
  expect_length(.editor_find_locations(.editor_state(), "x")$starts, 0L)
  unicode <- .editor_state("e\u0301x\n\U0001f469\u200d\U0001f4bbx")
  expect_identical(.editor_find_locations(unicode, "x")$starts, c(1L, 4L))
  expect_identical(.editor_find_locations(unicode, "x")$ends, c(1L, 4L))
  expect_identical(.editor_find_locations(unicode, "\u0301")$starts, 0L)
  expect_identical(.editor_find_locations(unicode, "\u0301")$ends, 0L)
  adjacent <- .editor_find_locations(.editor_state("aaaa"), "aa")
  expect_identical(adjacent$starts, c(0L, 2L))
  expect_identical(adjacent$ends, c(1L, 3L))
})

test_that("find-all highlights exact visible graphemes at the start and end of source", {
  cfg <- repl_config(theme = "black", match_pairs = FALSE, color = TRUE,
    color_depth = 16777216L, settings_file = NULL)
  cfg$highlight_cache <- new.env(parent = emptyenv())
  state <- .function_editor_state("abc ABC abc")
  state$query <- "abc"
  state <- .function_editor_find_all(state)
  geometry <- .editor_wrap_geometry(state$editor, 80L, "r> ", "+  ", cfg)
  frame <- .editor_wrapped_frame(state$editor, geometry, 80L, 5L, cfg)
  expect_identical(as.character(cli::ansi_strip(frame$lines[[1L]])), "r> abc ABC abc")
  expected <- vapply(c("abc", "ABC"), style_text, character(1L), role = "pair_match",
    theme = cfg$theme, color = TRUE)
  expect_true(all(vapply(expected, function(mark) grepl(mark, frame$lines[[1L]], fixed = TRUE), logical(1L))))
  expect_equal(stringi::stri_count_fixed(frame$lines[[1L]], expected[[1L]]), 2L)
})
