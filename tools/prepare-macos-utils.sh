#!/bin/bash
# setup-r installs these same four utilities silently before installing R.
# Prepare them separately so Homebrew failures have visible diagnostics and
# a bounded job step, without bypassing setup-r or any native release target.
set -euo pipefail
export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
export HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1
brew --version
if brew list --versions pkg-config@0.29.2 >/dev/null 2>&1; then
  brew unlink pkg-config@0.29.2
fi
# Same dependency names as r-lib/actions/setup-r/src/installer.ts.
for attempt in 1 2 3; do
  if brew install qpdf pkgconfig checkbashisms ghostscript; then
    qpdf --version
    pkg-config --version
    command -v checkbashisms
    gs --version
    exit 0
  fi
  echo "Homebrew utilities installation failed (attempt $attempt/3)" >&2
  if [[ $attempt -lt 3 ]]; then sleep $((attempt * 10)); fi
done
brew config >&2
exit 1
