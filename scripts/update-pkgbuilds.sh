#!/usr/bin/env bash
# Update both AUR packages to the latest (or a requested) Cabin release.
#
# Usage:
#   scripts/update-pkgbuilds.sh [version] [--force]
#
# Environment:
#   GITHUB_TOKEN       Optional GitHub token (recommended in Actions).
#   UPSTREAM_REPO      Upstream GitHub repository (default: OliverWalker1122/Cabin).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPSTREAM_REPO="${UPSTREAM_REPO:-OliverWalker1122/Cabin}"
FORCE=0
REQUESTED_VERSION=""

usage() {
    cat <<'EOF'
Usage: scripts/update-pkgbuilds.sh [version] [--force]

Without a version, the latest non-draft GitHub release is used.
  --force, -f   Recompute checksums and refresh package metadata even if the
                version is already current.
  --help, -h    Show this help.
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
        --force|-f)
            FORCE=1
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        --*)
            die "unknown option: $1"
            ;;
        *)
            [[ -z "$REQUESTED_VERSION" ]] || die "multiple versions given"
            REQUESTED_VERSION="${1#v}"
            ;;
    esac
    shift
done

for tool in curl jq sha256sum sed awk; do
    command -v "$tool" >/dev/null 2>&1 || die "required tool not found: $tool"
done

CURL_AUTH=()
if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    CURL_AUTH=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
fi

api_get() {
    curl -fsSL --retry 3 --retry-delay 2 \
        -H 'Accept: application/vnd.github+json' \
        -H 'X-GitHub-Api-Version: 2022-11-28' \
        -A 'cabin-browser-aur-updater' \
        "${CURL_AUTH[@]}" \
        "$1"
}

current_pkgver() {
    sed -n 's/^pkgver=//p' "$1" | head -n1
}

replace_line() {
    local file="$1"
    local prefix="$2"
    local replacement="$3"
    awk -v prefix="$prefix" -v replacement="$replacement" '
        BEGIN { replaced = 0 }
        index($0, prefix) == 1 {
            print replacement
            replaced = 1
            next
        }
        { print }
        END {
            if (!replaced) {
                print replacement
            }
        }
    ' "$file" >"${file}.tmp"
    mv "${file}.tmp" "$file"
}

TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

release_json="$TMPDIR/release.json"

if [[ -n "$REQUESTED_VERSION" ]]; then
    VERSION="$REQUESTED_VERSION"
    log "Fetching release v${VERSION}"
    api_get "https://api.github.com/repos/${UPSTREAM_REPO}/releases/tags/v${VERSION}" >"$release_json" \
        || die "release v${VERSION} not found in ${UPSTREAM_REPO}"
else
    log "Fetching latest release from ${UPSTREAM_REPO}"
    api_get "https://api.github.com/repos/${UPSTREAM_REPO}/releases/latest" >"$release_json" \
        || die "failed to fetch latest release from ${UPSTREAM_REPO}"
    tag_name="$(jq -r '.tag_name // empty' "$release_json")"
    [[ -n "$tag_name" ]] || die "latest release has no tag_name"
    VERSION="${tag_name#v}"
fi

[[ "$VERSION" =~ ^[0-9A-Za-z][0-9A-Za-z._+-]*$ ]] || die "invalid version: $VERSION"
tag_name="$(jq -r '.tag_name // empty' "$release_json")"
[[ -n "$tag_name" ]] || die "release v${VERSION} has no tag_name"

source_pkg="$ROOT/cabin-browser/PKGBUILD"
bin_pkg="$ROOT/cabin-browser-bin/PKGBUILD"
[[ -f "$source_pkg" ]] || die "missing $source_pkg"
[[ -f "$bin_pkg" ]] || die "missing $bin_pkg"

source_old_version="$(current_pkgver "$source_pkg")"
bin_old_version="$(current_pkgver "$bin_pkg")"

need_update=0
if [[ "$source_old_version" != "$VERSION" || "$bin_old_version" != "$VERSION" || "$FORCE" == 1 ]]; then
    need_update=1
fi

summary_lines=()

if [[ "$need_update" == 0 ]]; then
    log "Already up to date at v${VERSION}; refreshing .SRCINFO only"
    bash "$ROOT/scripts/generate-srcinfo.sh" "$ROOT/cabin-browser" "$ROOT/cabin-browser-bin"
    summary_lines+=("- Action: no upstream update (already at \`v${VERSION}\`)")
else
    deb_name="cabin_${VERSION}_amd64.deb"
    deb_asset_json="$(jq -c --arg name "$deb_name" '.assets[]? | select(.name == $name)' "$release_json")"
    if [[ -z "$deb_asset_json" ]]; then
        available="$(jq -r '[.assets[]?.name] | join(", ")' "$release_json")"
        die "release ${tag_name} does not contain ${deb_name}; available assets: ${available}"
    fi

    deb_sha256="$(jq -r '.digest // empty' <<<"$deb_asset_json" | sed -n 's/^sha256://p')"
    if [[ -z "$deb_sha256" ]]; then
        sums_url="$(jq -r '.assets[]? | select((.name | ascii_upcase) == "SHA256SUMS.TXT") | .browser_download_url' "$release_json" | head -n1)"
        if [[ -n "$sums_url" ]]; then
            log "Release asset has no digest; reading ${deb_name} sha256 from SHA256SUMS.txt"
            curl -fsSL --retry 3 --retry-delay 2 "$sums_url" -o "$TMPDIR/SHA256SUMS.txt"
            deb_sha256="$(awk -v file="$deb_name" '{ name = $2; sub(/^\*/, "", name) } name == file { print $1; exit }' "$TMPDIR/SHA256SUMS.txt")"
        fi
    fi
    if [[ -z "$deb_sha256" ]]; then
        deb_url="$(jq -r '.browser_download_url' <<<"$deb_asset_json")"
        log "No digest or SHA256SUMS entry found; downloading ${deb_name} to compute sha256"
        curl -fL --retry 3 --retry-delay 2 -sS "$deb_url" -o "$TMPDIR/${deb_name}"
        deb_sha256="$(sha256sum "$TMPDIR/${deb_name}" | awk '{print $1}')"
    fi
    [[ "$deb_sha256" =~ ^[0-9a-f]{64}$ ]] || die "failed to determine sha256 for ${deb_name}"

    tarball_name="cabin-browser-${VERSION}.tar.gz"
    tarball_url="https://github.com/${UPSTREAM_REPO}/archive/refs/tags/v${VERSION}.tar.gz"
    log "Downloading source archive v${VERSION}"
    curl -fL --retry 3 --retry-delay 2 -sS "$tarball_url" -o "$TMPDIR/${tarball_name}"
    source_sha256="$(sha256sum "$TMPDIR/${tarball_name}" | awk '{print $1}')"

    electron_major="$(sed -n 's/^_electron_major=//p' "$source_pkg" | head -n1)"
    package_json="$(curl -fsSL --retry 3 -A 'cabin-browser-aur-updater' \
        "https://raw.githubusercontent.com/${UPSTREAM_REPO}/v${VERSION}/package.json" || true)"
    if [[ -n "$package_json" ]]; then
        electron_spec="$(jq -r '.devDependencies.electron // .dependencies.electron // empty' <<<"$package_json")"
        detected_major="$(sed -nE 's/^[^0-9]*([0-9]+).*/\1/p' <<<"$electron_spec")"
        if [[ "$detected_major" =~ ^[0-9]+$ ]]; then
            electron_major="$detected_major"
        else
            log "Warning: could not detect Electron major version; keeping ${electron_major}"
        fi
    else
        log "Warning: could not read upstream package.json; keeping Electron major ${electron_major}"
    fi
    [[ "$electron_major" =~ ^[0-9]+$ ]] || die "invalid Electron major version: $electron_major"

    replace_line "$source_pkg" 'pkgver=' "pkgver=${VERSION}"
    if [[ "$source_old_version" != "$VERSION" ]]; then
        replace_line "$source_pkg" 'pkgrel=' 'pkgrel=1'
    fi
    replace_line "$source_pkg" '_electron_major=' "_electron_major=${electron_major}"
    replace_line "$source_pkg" 'sha256sums=' "sha256sums=('${source_sha256}')"

    replace_line "$bin_pkg" 'pkgver=' "pkgver=${VERSION}"
    if [[ "$bin_old_version" != "$VERSION" ]]; then
        replace_line "$bin_pkg" 'pkgrel=' 'pkgrel=1'
    fi
    replace_line "$bin_pkg" 'sha256sums_x86_64=' "sha256sums_x86_64=('${deb_sha256}')"

    bash "$ROOT/scripts/generate-srcinfo.sh" "$ROOT/cabin-browser" "$ROOT/cabin-browser-bin"

    log "Updated packages to v${VERSION} (Electron ${electron_major})"
    summary_lines+=("- Upstream version: \`v${VERSION}\`")
    summary_lines+=("- Electron major: \`${electron_major}\`")
    summary_lines+=("- Source archive sha256: \`${source_sha256}\`")
    summary_lines+=("- Debian package sha256: \`${deb_sha256}\`")
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    {
        printf 'version=%s\n' "$VERSION"
        printf 'changed=%s\n' "$([[ "$need_update" == 1 ]] && echo true || echo false)"
    } >>"$GITHUB_OUTPUT"
fi

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
        printf '## Cabin AUR sync\n\n'
        printf '%s\n' "${summary_lines[@]}"
    } >>"$GITHUB_STEP_SUMMARY"
fi
