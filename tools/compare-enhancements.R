# Compare two files produced on the same host by benchmark-enhancements.R.
# Usage: Rscript tools/compare-enhancements.R baseline.tsv candidate.tsv [--strict]
# A practical regression flag, not proof of equivalence or a statistically
# calibrated hypothesis test. Repeat measurements when a flag is raised.
args <- commandArgs(trailingOnly = TRUE)
stopifnot("provide baseline and candidate TSV paths, optionally --strict" =
  length(args) %in% 2:3 && (length(args) == 2L || identical(args[[3L]], "--strict")))
read_result <- function(path) {
  d <- utils::read.delim(path, stringsAsFactors = FALSE)
  stopifnot("benchmark columns must be present" = all(c("operation", "median_ms", "iterations", "r_version", "platform") %in% names(d)),
    "benchmark measurements must be nonnegative and finite" = all(is.finite(d$median_ms) & d$median_ms >= 0),
    "benchmark operations must be unique" = !anyDuplicated(d$operation))
  d
}
a <- read_result(args[[1L]]); b <- read_result(args[[2L]])
stopifnot("benchmark runtime and platform must agree" = identical(unique(a$r_version), unique(b$r_version)) && identical(unique(a$platform), unique(b$platform)),
  "candidate must cover every baseline operation" = all(a$operation %in% b$operation))
common <- merge(a, b, by = "operation", suffixes = c("_baseline", "_candidate"))
stopifnot("benchmark iteration counts must agree" = all(common$iterations_baseline == common$iterations_candidate))
# Convert batch timings into per-keystroke timings for the 200-edit sequence.
scale <- ifelse(common$operation == "200-consecutive-inserts", 200, 1)
base <- common$median_ms_baseline / scale
candidate <- common$median_ms_candidate / scale
out <- data.frame(operation = common$operation, baseline_ms = base, candidate_ms = candidate,
  delta_ms = candidate - base, change_pct = ifelse(base > 0, 100 * (candidate - base) / base, NA_real_),
  review = candidate - base > pmax(0.1, base * 0.15))
print(out, row.names = FALSE, digits = 5L)
if (any(out$review)) {
  cat("\nReview operations exceeding both 15% and 0.1 ms per operation. Repeat on an idle host.\n")
  if (length(args) == 3L) quit(save = "no", status = 1L)
} else cat("\nNo common workload exceeded the configured practical regression threshold.\n")
new <- b[!b$operation %in% a$operation, c("operation", "median_ms"), drop = FALSE]
if (nrow(new)) { cat("\nCandidate-only operations (no baseline):\n"); print(new, row.names = FALSE) }
