# Run unchanged against 0.7.0.9010 and the candidate, in separate R sessions.
# Rscript tools/benchmark-arrays.R [output.tsv]
# Cached matrix/data-frame/array pages are comparable across versions; the
# uncached array preview is a different (now tabular rather than flat) workload.
ns <- asNamespace("prismrepl")
node <- function(x) {
  out <- ns$.explorer_node(x, "fixture", 30L)
  out$view <- "preview"
  out
}
run <- function(label, n, op) {
  invisible(op(1L)); invisible(gc())
  times <- replicate(5L, system.time(invisible(lapply(seq_len(n), function(i) op(i))))[["elapsed"]] * 1000 / n)
  data.frame(operation = label, median_ms = median(times), min_ms = min(times), max_ms = max(times), iterations = n)
}
# R's default array order means a plane is contiguous; the fixture is 4M cells.
x <- array(seq_len(4000000L), c(10000L, 20L, 20L))
a <- node(x)
m <- node(matrix(seq_len(200000L), 10000L, 20L))
d <- node(data.frame(x = seq_len(10000L), y = rep("value", 10000L)))
content <- function(n) ns$.explorer_content(n, 100L)
page <- function(n, i) {
  n$offset <- (i %% 50L) * 30L
  content(n)
}
results <- list(run("cached-matrix-page", 5000L, function(i) content(m)),
  run("cached-data-frame-page", 5000L, function(i) content(d)),
  run("cached-array-page", 5000L, function(i) content(a)),
  run("uncached-matrix-page", 100L, function(i) page(m, i)),
  run("uncached-data-frame-page", 100L, function(i) page(d, i)),
  run("uncached-array-page", 100L, function(i) page(a, i)))
if (exists(".explorer_array_set_slice", ns, inherits = FALSE)) {
  results <- c(results, list(run("switch-array-slice", 100L, function(i) {
    current <- a
    current$array_slice <- as.integer(i %% 20L + 1L)
    content(current)
  })))
}
output <- do.call(rbind, results)
output$package_version <- as.character(utils::packageVersion("prismrepl"))
output$r_version <- R.version.string
output$platform <- R.version$platform
print(output, row.names = FALSE)
args <- commandArgs(trailingOnly = TRUE)
if (length(args)) utils::write.table(output, args[[1L]], sep = "\t", row.names = FALSE, quote = FALSE)
