#!/usr/bin/env bash
# Generate .SRCINFO files from the PKGBUILDs in this repository.
# This mirrors `makepkg --printsrcinfo` without requiring makepkg on the runner.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

emit_value() {
    local key="$1"
    local value="${2:-}"
    [[ -n "$value" ]] || return 0
    printf '\t%s = %s\n' "$key" "$value"
}

emit_list() {
    local key="$1"
    shift
    local item
    for item in "$@"; do
        [[ -n "$item" ]] || continue
        printf '\t%s = %s\n' "$key" "$item"
    done
}

generate_one() {
    local dir="$1"
    [[ -f "$dir/PKGBUILD" ]] || die "PKGBUILD not found in $dir"

    (
        set +u
        cd "$dir"
        # shellcheck disable=SC1091
        source ./PKGBUILD

        local pkgbase_name="${pkgbase:-$pkgname}"
        local arch_name

        printf 'pkgbase = %s\n' "$pkgbase_name"
        emit_value pkgdesc "${pkgdesc:-}"
        emit_value pkgver "$pkgver"
        emit_value pkgrel "$pkgrel"
        emit_value epoch "${epoch:-}"
        emit_value url "${url:-}"

        if declare -p arch >/dev/null 2>&1; then
            emit_list arch "${arch[@]}"
        fi
        if declare -p groups >/dev/null 2>&1; then
            emit_list groups "${groups[@]}"
        fi
        if declare -p license >/dev/null 2>&1; then
            emit_list license "${license[@]}"
        fi
        if declare -p makedepends >/dev/null 2>&1; then
            emit_list makedepends "${makedepends[@]}"
        fi
        if declare -p checkdepends >/dev/null 2>&1; then
            emit_list checkdepends "${checkdepends[@]}"
        fi
        if declare -p depends >/dev/null 2>&1; then
            emit_list depends "${depends[@]}"
        fi
        if declare -p optdepends >/dev/null 2>&1; then
            emit_list optdepends "${optdepends[@]}"
        fi
        if declare -p provides >/dev/null 2>&1; then
            emit_list provides "${provides[@]}"
        fi
        if declare -p conflicts >/dev/null 2>&1; then
            emit_list conflicts "${conflicts[@]}"
        fi
        if declare -p replaces >/dev/null 2>&1; then
            emit_list replaces "${replaces[@]}"
        fi
        if declare -p backup >/dev/null 2>&1; then
            emit_list backup "${backup[@]}"
        fi
        if declare -p options >/dev/null 2>&1; then
            emit_list options "${options[@]}"
        fi

        if declare -p source >/dev/null 2>&1; then
            emit_list source "${source[@]}"
        fi
        for arch_name in "${arch[@]}"; do
            local arch_key="${arch_name//-/_}"
            if declare -p "source_${arch_key}" >/dev/null 2>&1; then
                local arr_name="source_${arch_key}"
                local -n source_ref="$arr_name"
                emit_list "$arr_name" "${source_ref[@]}"
                unset -n source_ref
            fi
        done
        if declare -p noextract >/dev/null 2>&1; then
            emit_list noextract "${noextract[@]}"
        fi
        if declare -p validpgpkeys >/dev/null 2>&1; then
            emit_list validpgpkeys "${validpgpkeys[@]}"
        fi

        if declare -p sha256sums >/dev/null 2>&1; then
            emit_list sha256sums "${sha256sums[@]}"
        fi
        for arch_name in "${arch[@]}"; do
            local arch_key="${arch_name//-/_}"
            local arr_name="sha256sums_${arch_key}"
            if declare -p "$arr_name" >/dev/null 2>&1; then
                local -n sha_ref="$arr_name"
                emit_list "$arr_name" "${sha_ref[@]}"
                unset -n sha_ref
            fi
        done
        if declare -p sha512sums >/dev/null 2>&1; then
            emit_list sha512sums "${sha512sums[@]}"
        fi
        for arch_name in "${arch[@]}"; do
            local arch_key="${arch_name//-/_}"
            local arr_name="sha512sums_${arch_key}"
            if declare -p "$arr_name" >/dev/null 2>&1; then
                local -n sha512_ref="$arr_name"
                emit_list "$arr_name" "${sha512_ref[@]}"
                unset -n sha512_ref
            fi
        done
        if declare -p b2sums >/dev/null 2>&1; then
            emit_list b2sums "${b2sums[@]}"
        fi
        if declare -p md5sums >/dev/null 2>&1; then
            emit_list md5sums "${md5sums[@]}"
        fi

        printf '\n'
        printf 'pkgname = %s\n' "$pkgname"
    )
}

if (($# == 0)); then
    set -- cabin-browser cabin-browser-bin
fi

for pkgdir in "$@"; do
    if [[ ! -d "$pkgdir" && -d "$ROOT/$pkgdir" ]]; then
        pkgdir="$ROOT/$pkgdir"
    fi
    [[ -d "$pkgdir" ]] || die "package directory not found: $pkgdir"
    tmp="$(mktemp "${pkgdir}/.SRCINFO.XXXXXX")"
    if ! generate_one "$pkgdir" >"$tmp"; then
        rm -f "$tmp"
        exit 1
    fi
    mv "$tmp" "$pkgdir/.SRCINFO"
    chmod 644 "$pkgdir/.SRCINFO"
    printf 'generated %s/.SRCINFO\n' "$pkgdir" >&2
done
