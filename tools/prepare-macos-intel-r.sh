#!/bin/bash
# Install the exact official Intel R release without upgrading Homebrew.
# setup-r subsequently configures the R library/repos with install-r: false.
# This package's CI uses --no-manual and has no PDF vignettes or shell
# configure script, so qpdf, Ghostscript and checkbashisms need not be
# installed solely to build/check it. Existing utilities remain available.
set -euo pipefail
[[ $(uname -s) == Darwin && $(uname -m) == x86_64 ]]
requested=${1:-release}
[[ $requested == release || $requested == 4.5 || $requested == 4.5.0 ]]
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/prism-intel-r.XXXXXX")
trap 'rm -rf "$work"' EXIT
fetch() {
  curl --fail --silent --show-error --location --retry 3 \
    --retry-max-time 180 --connect-timeout 20 --max-time 240 "$1" -o "$2"
}
# Same resolver as r-lib/actions/setup-r, with explicit Intel architecture.
fetch "https://api.r-hub.io/rversions/resolve/$requested/mac/x86_64" "$work/resolved.json"
python3 "$(dirname "$0")/resolve-macos-intel-r.py" "$work/resolved.json" "$requested" > "$work/resolved.txt"
version=$(sed -n '1p' "$work/resolved.txt")
url=$(sed -n '2p' "$work/resolved.txt")
echo "Resolved Intel R $version: $url"
# Same official gfortran installer that setup-r uses for R >= 4.5.0 on Intel.
# No Homebrew source compilation, and no substituting a different R version.
fetch 'https://github.com/R-macos/gcc-14-branch/releases/download/gcc-14.2-darwin-r2.1/gfortran-14.2-universal.pkg' "$work/gfortran.pkg"
sudo installer -pkg "$work/gfortran.pkg" -target /
fetch "$url" "$work/R.pkg"
sudo installer -pkg "$work/R.pkg" -target /
framework=/Library/Frameworks/R.framework/Resources
# Match setup-r's default remove-openmp-macos behavior with Apple clang.
sudo sed -i .prism-orig -e 's/-fopenmp//g' "$framework/etc/Makeconf"
export PATH="$framework/bin:/opt/gfortran/bin:$PATH"
actual=$(Rscript --vanilla -e 'cat(as.character(getRversion()))')
[[ "$actual" == "$version" ]]
Rscript --vanilla -e 'stopifnot(R.version$arch == "x86_64", .Machine$sizeof.pointer == 8L); cat(R.version.string, "\n")'
gfortran --version
# Put the explicitly selected framework first, even if Homebrew also has R.
printf '%s\n' /opt/gfortran/bin "$framework/bin" >> "$GITHUB_PATH"
printf 'version=%s\n' "$version" >> "$GITHUB_OUTPUT"
# Report existing utilities. Do not trigger an unrelated Homebrew upgrade.
for utility in pkg-config qpdf checkbashisms gs; do
  command -v "$utility" || echo "Optional runner utility unavailable: $utility"
done
