# Rebuild a prismrepl source tarball using the R installation running this script.
# Usage: Rscript --vanilla build-prismrepl-source.R SOURCE.tar.gz [OUTPUT_DIR]
# By default, put the genuine R-built tarball in a 'built' directory next to
# the input. The original archive is never overwritten.

#' Build and Verify a Prismrepl Source Archive
#' @param archive Path to a trusted prismrepl source-format tarball.
#' @param output_dir Directory for the genuine R-built tarball.
#' @return Absolute path to the built archive, invisibly.
build_prismrepl_source <- function(archive, output_dir = file.path(dirname(archive), "built")) {
  stopifnot("R 4.5.0 or later is required" = getRversion() >= "4.5.0",
            "archive must be an existing file" = is.character(archive) &&
              length(archive) == 1L && !is.na(archive) && file.exists(archive) &&
              !dir.exists(archive),
            "output_dir must be a nonempty path" = is.character(output_dir) &&
              length(output_dir) == 1L && !is.na(output_dir) && nzchar(output_dir))
  archive <- normalizePath(archive, winslash = "/", mustWork = TRUE)
  if (!dir.exists(output_dir)) {
    stopifnot("output directory must be created" = dir.create(output_dir, recursive = TRUE))
  }
  output_dir <- normalizePath(output_dir, winslash = "/", mustWork = TRUE)
  staging <- tempfile("prismrepl-source-build-")
  stopifnot("temporary directory must be created" = dir.create(staging))
  original <- getwd()
  on.exit({ setwd(original); unlink(staging, recursive = TRUE) }, add = TRUE)

  members <- utils::untar(archive, list = TRUE, tar = "internal")
  stopifnot("archive must contain one prismrepl source tree" =
              length(members) > 0L && all(grepl("^prismrepl(/|$)", members)) &&
              "prismrepl/DESCRIPTION" %in% members &&
              !any(grepl("(^|/)\\.\\.?(/|$)|[\\\\:]", members)))
  stopifnot("input archive must extract successfully" =
              identical(utils::untar(archive, exdir = staging, tar = "internal"), 0L))
  source_dir <- file.path(staging, "prismrepl")
  desc <- read.dcf(file.path(source_dir, "DESCRIPTION"))
  stopifnot("input must identify one prismrepl source package" =
              nrow(desc) == 1L && all(c("Package", "Version") %in% colnames(desc)) &&
              desc[1L, "Package"] == "prismrepl" && !"Built" %in% colnames(desc),
            "version must be a valid package version" =
              grepl("^[0-9]+([.-][0-9]+)+$", desc[1L, "Version"]))
  filename <- paste0("prismrepl_", desc[1L, "Version"], ".tar.gz")
  destination <- file.path(output_dir, filename)
  stopifnot("destination already exists; choose a different output directory" = !file.exists(destination))

  # Run the actual builder, in a clean directory, using the current R.
  r <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "R.exe" else "R")
  setwd(staging)
  status <- system2(r, c("CMD", "build", shQuote(source_dir)))
  stopifnot("R CMD build must succeed" = identical(status, 0L),
            "R CMD build must produce the expected archive" = file.exists(filename))

  # Read the generated metadata independently before publishing the archive.
  verify <- file.path(staging, "verify")
  stopifnot("verification directory must be created" = dir.create(verify),
            "built DESCRIPTION must extract successfully" =
              identical(utils::untar(filename, files = "prismrepl/DESCRIPTION",
                                      exdir = verify, tar = "internal"), 0L))
  built <- read.dcf(file.path(verify, "prismrepl", "DESCRIPTION"))
  stopifnot("R CMD build metadata must be present" =
              nrow(built) == 1L && all(c("Package", "Version", "Author", "Maintainer", "Packaged") %in% colnames(built)) &&
              !"Built" %in% colnames(built),
            "package and version must be unchanged" =
              identical(built[1L, "Package"], desc[1L, "Package"]) &&
              identical(built[1L, "Version"], desc[1L, "Version"]),
            "Packaged must contain an R-generated UTC timestamp" =
              grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} UTC; .+$",
                    built[1L, "Packaged"]))
  stopifnot("built archive must be copied" = file.copy(filename, destination, overwrite = FALSE),
            "built archive must exist and match the original build" =
              file.exists(destination) &&
              identical(unname(tools::md5sum(filename)), unname(tools::md5sum(destination))))
  cat("\nPackaged: ", built[1L, "Packaged"], "\n", sep = "")
  cat("Built source archive:\n", destination, "\n", sep = "")
  cat("\nCheck it with:\nR CMD check --as-cran ", shQuote(destination), "\n", sep = "")
  invisible(destination)
}

args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% 1:2) {
  stop("Usage: Rscript --vanilla build-prismrepl-source.R SOURCE.tar.gz [OUTPUT_DIR]", call. = FALSE)
}
if (length(args) == 1L) build_prismrepl_source(args[[1L]]) else
  build_prismrepl_source(args[[1L]], args[[2L]])
