#' Recognize a Local Archive Argument Instead of Repository Package Names
#' @param raw One literal command remainder (possibly an unfinished path).
#' @param completing Allow an opening quote or partial archive name during Tab completion.
#' @return A logical scalar.
#' @keywords internal
#' @noRd
.install_path_input <- function(raw, completing = FALSE) {
  stopifnot("raw must be a character scalar" = is.character(raw) &&
              length(raw) == 1L && !is.na(raw),
            "completing must be logical" = .is_flag(completing))
  text <- trimws(raw)
  quoted <- substr(text, 1L, 1L) %in% c('"', "'", "`")
  path <- if (quoted) substring(text, 2L) else text
  if (quoted && endsWith(path, substr(text, 1L, 1L)))
    path <- substr(path, 1L, nchar(path) - 1L)
  out <- grepl("/", path, fixed = TRUE) || grepl("\\", path, fixed = TRUE) ||
    grepl("^[A-Za-z]:|^~", path) ||
    grepl("\\.(tar\\.gz|zip|tgz)$", path, ignore.case = TRUE) ||
    (completing && (quoted || grepl("\\.tar(?:\\.|$)|_", path, perl = TRUE)))
  stopifnot("path recognition must return logical" = .is_flag(out))
  out
}

#' Choose the Installation Type for One Local R Package Archive
#' @param path Literal archive path.
#' @param os R platform OS type.
#' @param system Operating system name.
#' @param pkg_type Platform's native R binary type.
#' @return Source or binary, as accepted by utils::install.packages().
#' @keywords internal
#' @noRd
.install_archive_type <- function(path, os = .Platform$OS.type,
                                  system = Sys.info()[["sysname"]],
                                  pkg_type = .Platform$pkgType) {
  stopifnot("archive path must be nonempty scalar text" = .is_text(path),
            "OS must be scalar text" = .is_text(os),
            "system must be scalar text" = .is_text(system),
            "package type must be scalar text" = .is_text(pkg_type))
  lower <- tolower(path)
  out <- if (endsWith(lower, ".tar.gz")) "source" else if (endsWith(lower, ".zip")) {
    if (os != "windows") stop("A Windows .zip package needs Windows R; use a source .tar.gz archive on this OS.", call. = FALSE)
    "binary"
  } else if (endsWith(lower, ".tgz")) {
    if (system != "Darwin" || !startsWith(pkg_type, "mac.binary"))
      stop("A macOS .tgz binary needs a macOS R build supporting native binary packages; use a source .tar.gz archive otherwise.", call. = FALSE)
    "binary"
  } else stop("Use an R package archive ending in .tar.gz, .zip (Windows) or .tgz (macOS).", call. = FALSE)
  stopifnot("archive installation type must be supported" = out %in% c("source", "binary"))
  out
}

#' Construct an Installer Call for One Local Archive
#' @param path Literal path with any surrounding command quotes removed.
#' @return An unevaluated call with a normalized absolute path and no repository.
#' @keywords internal
#' @noRd
.install_archive_call <- function(path) {
  stopifnot("archive path must be nonempty scalar text" = .is_text(path),
            "an archive path must not contain a newline" = !grepl("[\r\n]", path))
  type <- .install_archive_type(path)
  expanded <- path.expand(path)
  if (!file.exists(expanded) || dir.exists(expanded))
    stop("Local package archive not found or is not a file: ", path, call. = FALSE)
  absolute <- normalizePath(expanded, winslash = "/", mustWork = TRUE)
  out <- substitute(utils::install.packages(ARCHIVE, repos = NULL, type = TYPE),
                    list(ARCHIVE = absolute, TYPE = type))
  stopifnot("installer must receive one literal archive" = is.call(out) &&
              identical(out[[2L]], absolute))
  out
}
