test_that("every prefix completes mixed Windows paths with exact literal quoting", {
  # Exercise the Windows branch on every host without changing base .Platform
  # or requiring a Windows filesystem. The public entrypoint still routes the
  # command, calculates its replacement span and preserves the typed prefix.
  windows_complete <- .complete_command_path
  environment(windows_complete) <- list2env(list(
    .Platform = list(OS.type = "windows"),
    list.files = function(path, ...) {
      expect_identical(path, "C:/Users/R  user/Temp/prism path/working_dir/")
      c("report with  spaces.R", "unrelated.R")
    },
    dir.exists = function(path) rep(FALSE, length(path))),
    parent = environment(windows_complete))
  local_mocked_bindings(.complete_command_path = windows_complete)

  mixed <- "C:\\Users\\R  user\\Temp/prism path\\working_dir/report wi"
  target <- "C:\\Users\\R  user\\Temp\\prism path\\working_dir\\report with  spaces.R"
  invisible(lapply(unname(repl_command_prefixes()), function(prefix) {
    invisible(lapply(c("", '"'), function(quote) {
      head <- paste0(prefix, "source ")
      input <- paste0(head, quote, mixed)
      result <- complete_r(input, commands_file = NULL)
      expected <- paste0(quote, target, quote)
      expect_identical(result$candidates, expected)
      expect_identical(result[c("start", "end")],
        list(start = nchar(head), end = nchar(input)))
      completed <- paste0(substr(input, 1L, result$start), result$candidates,
        substring(input, result$end + 1L))
      expect_identical(completed, paste0(head, expected))
      expect_identical(.command_parse(completed, commands_file = NULL)$args, target)
    }))
  }))
})
