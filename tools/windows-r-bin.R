# Query the actual installation of the invoking Rscript, not PATH's R.exe.
stopifnot("Windows R is required" = .Platform$OS.type == "windows")
bins <- unique(c(R.home("bin"), file.path(R.home(), "bin", .Platform$r_arch),
                 file.path(R.home(), "bin")))
valid <- vapply(bins, function(bin) all(file.exists(file.path(bin,
  c("R.exe", "Rterm.exe", "Rscript.exe")))), logical(1L))
stopifnot("R.exe, Rterm.exe and Rscript.exe must share an R bin directory" = any(valid))
cat(normalizePath(bins[which(valid)[1L]], winslash = "/", mustWork = TRUE))
