# Run unchanged against the original and the candidate installations, in separate R sessions.
# Usage: Rscript tools/benchmark-enhancements.R baseline.tsv
#        Rscript tools/benchmark-enhancements.R candidate.tsv
library(prismrepl)
ns <- asNamespace("prismrepl")
config <- repl_config(color = FALSE, settings_file = NULL)
text <- list(type = "text", key = "", text = "z", modifiers = character(), truncated = FALSE)
left <- list(type = "key", key = "left", text = "", modifiers = character(), truncated = FALSE)
set.seed(42)
df <- data.frame(x = runif(1000000L), y = sample(letters, 1000000L, TRUE))
small <- ns$.editor_state("x <- mean(1:100)")
large <- ns$.editor_state(paste(rep("x <- mean(1:100)", 500L), collapse = "\n"))
run <- function(label, n, op) {
  invisible(op()); invisible(gc())
  times <- replicate(5L, system.time(invisible(lapply(seq_len(n), function(i) op())))[["elapsed"]] * 1000 / n)
  data.frame(operation = label, median_ms = median(times), min_ms = min(times), max_ms = max(times), iterations = n)
}
edit <- function(s, event) ns$.editor_step(s, event, character(), .GlobalEnv, config)
# The cumulative workload also exercises a saturated journal in the candidate.
sequence <- function() Reduce(function(s, i) edit(s, text), seq_len(200L), init = small)
results <- list(run("typing-short", 500L, function() edit(small, text)),
  run("typing-long", 200L, function() edit(large, text)),
  run("200-consecutive-inserts", 5L, sequence),
  run("cursor-long", 500L, function() edit(large, left)),
  run("render-long", 30L, function() ns$.editor_frame(large, 100L, 30L, "r> ", "+  ", character(), config)),
  run("inline-short-frame", 100L, function() ns$.editor_display_frame(small, c(width = 100L, height = 30L), "r> ", "+  ", character(), config)),
  run("preview-million-rows", 100L, function() preview_object(df, rows = 12L)))
single <- ns$.editor_state(paste0('x <- "', strrep("a", 32768L), 'TAIL"'))
results <- c(results, list(run("long-single-line-geometry", 15L, function()
  ns$.editor_wrap_geometry(single, 100L, "r> ", "+  ", config)),
  run("inline-long-single-line", 10L, function()
    ns$.editor_display_frame(single, c(width = 100L, height = 30L), "r> ", "+  ", character(), config))))
if (exists(".table_order", ns, inherits = FALSE)) {
  spec <- ns$.explorer_preview_spec(df)
  results <- c(results, list(run("explicit-sort-million", 3L, function() ns$.table_order(spec, 1L)),
    run("explicit-numeric-filter-million", 10L, function() ns$.table_column_matches(spec, 1L, ">0.9")),
    run("idle-signature", 200L, function() ns$.editor_signature(ns$.editor_state("stats::lm("), .GlobalEnv))))
}
output <- do.call(rbind, results)
output$package_version <- as.character(utils::packageVersion("prismrepl"))
output$r_version <- R.version.string
output$platform <- R.version$platform
print(output, row.names = FALSE)
args <- commandArgs(trailingOnly = TRUE)
if (length(args)) write.table(output, args[[1L]], sep = "\t", row.names = FALSE, quote = FALSE)
cat("\n", R.version.string, "\n", R.version$platform, "\n", sep = "")
