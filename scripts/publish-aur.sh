#!/usr/bin/env bash
# Publish package directories from this repository to the AUR.
#
# Usage:
#   scripts/publish-aur.sh [--dry-run] [package-name ...]
#
# Requires SSH access to aur@aur.archlinux.org (configure ssh-agent or
# ~/.ssh/config before running). By default both packages are published.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DRY_RUN=0
PACKAGES=()

AUR_GIT_NAME="${AUR_GIT_NAME:-Papa Gaye}"
AUR_GIT_EMAIL="${AUR_GIT_EMAIL:-papagaye744@gmail.com}"

usage() {
    cat <<'EOF'
Usage: scripts/publish-aur.sh [--dry-run] [package-name ...]

Package names are directories in this repository (default: cabin-browser and
cabin-browser-bin). Each directory is mirrored into its AUR git repository.
  --dry-run   Show what would change without committing or pushing.
  --help, -h  Show this help.
EOF
}

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

log() {
    printf '==> %s\n' "$*" >&2
}

while (($#)); do
    case "$1" in
        --dry-run)
            DRY_RUN=1
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        --*)
            die "unknown option: $1"
            ;;
        *)
            PACKAGES+=("$1")
            ;;
    esac
    shift
done

if ((${#PACKAGES[@]} == 0)); then
    PACKAGES=(cabin-browser cabin-browser-bin)
fi

for tool in git ssh tar; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
done

bash "$ROOT/scripts/generate-srcinfo.sh" "${PACKAGES[@]}"

TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

for pkg in "${PACKAGES[@]}"; do
    src_dir="$ROOT/$pkg"
    [[ -f "$src_dir/PKGBUILD" ]] || die "missing $src_dir/PKGBUILD"
    [[ -f "$src_dir/.SRCINFO" ]] || die "missing $src_dir/.SRCINFO"

    work_dir="$TMPDIR/$pkg"
    log "$pkg: cloning https://aur.archlinux.org/${pkg}.git"
    if ! git clone --quiet "https://aur.archlinux.org/${pkg}.git" "$work_dir"; then
        die "$pkg: failed to clone AUR repository"
    fi

    if git -C "$work_dir" rev-parse --verify --quiet HEAD >/dev/null; then
        branch="$(git -C "$work_dir" symbolic-ref --short HEAD 2>/dev/null || echo master)"
    else
        branch="master"
        git -C "$work_dir" checkout --quiet -B "$branch"
    fi

    # Mirror our package directory into the AUR repository.
    while IFS= read -r -d '' tracked; do
        rm -f "$work_dir/$tracked"
    done < <(git -C "$work_dir" ls-files -z)
    (cd "$src_dir" && tar --exclude=.git -cf - .) | (cd "$work_dir" && tar -xf -)

    git -C "$work_dir" config user.name "$AUR_GIT_NAME"
    git -C "$work_dir" config user.email "$AUR_GIT_EMAIL"

    if [[ -z "$(git -C "$work_dir" status --porcelain)" ]]; then
        log "$pkg: already up to date on AUR"
        continue
    fi

    git -C "$work_dir" add -A
    if [[ "$DRY_RUN" == 1 ]]; then
        log "$pkg: dry-run changes:"
        git -C "$work_dir" diff --cached --stat >&2
        continue
    fi

    pkgver="$(sed -n 's/^pkgver=//p' "$src_dir/PKGBUILD" | head -n1)"
    pkgrel="$(sed -n 's/^pkgrel=//p' "$src_dir/PKGBUILD" | head -n1)"
    git -C "$work_dir" commit --quiet -m "Update to ${pkgver}-${pkgrel}"

    remote="ssh://aur@aur.archlinux.org/${pkg}.git"
    pushed=0
    for attempt in 1 2 3; do
        if git -C "$work_dir" push --quiet "$remote" "HEAD:${branch}"; then
            pushed=1
            break
        fi
        log "$pkg: push attempt ${attempt} failed"
        sleep "$((attempt * 5))"
    done
    [[ "$pushed" == 1 ]] || die "$pkg: failed to push to AUR"
    log "$pkg: published ${pkgver}-${pkgrel}"
done
