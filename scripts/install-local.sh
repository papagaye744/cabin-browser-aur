#!/usr/bin/env bash
# Build and install a package from this repository locally with makepkg.
#
# Usage:
#   scripts/install-local.sh [cabin-browser|cabin-browser-bin] [makepkg args...]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
    cat <<'EOF'
Usage: scripts/install-local.sh <cabin-browser|cabin-browser-bin> [makepkg args...]

Examples:
  scripts/install-local.sh cabin-browser-bin
  scripts/install-local.sh cabin-browser
EOF
}

if [[ $# -lt 1 || "$1" == "-h" || "$1" == "--help" ]]; then
    usage
    exit 0
fi

pkg="$1"
shift

case "$pkg" in
    cabin-browser|cabin-browser-bin) ;;
    *)
        usage >&2
        exit 1
        ;;
esac

[[ -f "$ROOT/$pkg/PKGBUILD" ]] || {
    printf 'error: %s/PKGBUILD not found\n' "$pkg" >&2
    exit 1
}

if ((EUID == 0)); then
    printf 'error: run makepkg as a regular user, not root (use sudo only for the final install prompt)\n' >&2
    exit 1
fi

cd "$ROOT/$pkg"
exec makepkg -si "$@"
