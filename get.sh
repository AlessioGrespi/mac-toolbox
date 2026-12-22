#!/bin/bash
# get.sh: download the latest Toolbox release, check it and install it.
#   curl -fsSL https://raw.githubusercontent.com/AlessioGrespi/mac-toolbox/main/get.sh | bash
# Options go to install.sh:  … | bash -s -- --no-launch
# TOOLBOX_BASE_URL replaces the download location (for testing; file:// works).
set -euo pipefail

# All in a function, called on the last line: a download that is cut short runs nothing.
main() {
  local base=${TOOLBOX_BASE_URL:-https://github.com/AlessioGrespi/mac-toolbox/releases/latest/download}
  local zip=mac-toolbox.zip want got
  [ "$(uname)" = Darwin ] || { echo "Toolbox is for macOS only." >&2; exit 1; }

  tmp=$(mktemp -d "${TMPDIR:-/tmp}/toolbox-get.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  echo "Downloading $base/$zip"
  curl -fsSL -o "$tmp/$zip" "$base/$zip"
  curl -fsSL -o "$tmp/$zip.sha256" "$base/$zip.sha256"

  want=$(awk '{ print $1; exit }' "$tmp/$zip.sha256")
  got=$(shasum -a 256 "$tmp/$zip" | awk '{ print $1 }')
  if [ -z "$want" ] || [ "$want" != "$got" ]; then
    echo "Checksum mismatch: nothing was installed." >&2
    echo "  expected ${want:-nothing}, got $got" >&2
    exit 1
  fi

  ditto -x -k "$tmp/$zip" "$tmp/unpacked"
  # stdin is this script when piped to bash: keep the installer away from it.
  /bin/bash "$tmp/unpacked/mac-toolbox/install.sh" "$@" </dev/null
}
main "$@"
