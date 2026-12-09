# Preflight for the dedicated full-library integration check. Do not silently
# skip an unavailable reader in this job. The normal CRAN checks remain separate.
fields <- read.dcf("DESCRIPTION")
readers <- c("data.table", "openxlsx2", "readxl", "jsonlite", "xml2", "yaml",
  "RcppTOML", "haven", "R.utils", trimws(strsplit(fields[1L, "Enhances"], ",", fixed = TRUE)[[1L]]))
missing <- Filter(function(package) !requireNamespace(package, quietly = TRUE), readers)
if (length(missing)) stop("Reader validation requires loadable packages: ",
  paste(missing, collapse = ", "), call. = FALSE)
cat(paste(readers, vapply(readers, function(package) as.character(utils::packageVersion(package)),
  character(1L)), sep = ": "), sep = "\n")
