#!/usr/bin/env bash
# Generate the SRPM that COPR builds from.
#
#   scripts/srpm-make.sh <spec-path> <outdir>
#
# Runs inside COPR's SRPM chroot (root, network available) and can also be used
# locally via `make srpm`. Everything that is not hand-written source — the
# upstream tarball, the vendored crates and the cargo source-replacement config
# — is produced here into a throwaway directory, so the working tree stays
# clean and the repository only ever holds the spec plus this plumbing.
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(cd "$script_dir/.." && pwd)

die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
log()  { printf '==> %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }

[[ $# -eq 2 ]] || die "usage: ${0##*/} <spec-path> <outdir>"

[[ -f "$1" ]] || die "spec not found: $1"
spec=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
outdir=$2

# spec_field <spec> <field> — value of a top-level spec field, case-insensitive
# like rpm itself.
spec_field() {
  awk -v want="$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')" '
    !found {
      key = tolower($1)
      sub(":", "", key)
      if (key == want) {
        sub(/^[^:]*:[ \t]*/, "")
        print
        found = 1
        exit
      }
    }
    END { if (!found) exit 1 }
  ' "$1"
}

name=$(spec_field "$spec" Name) || die "cannot read Name from $spec"
version=$(spec_field "$spec" Version) || die "cannot read Version from $spec"
url=$(spec_field "$spec" URL) || die "cannot read URL from $spec"
source0=$(spec_field "$spec" Source0) || die "cannot read Source0 from $spec"

# Expand the macros the URL is allowed to use; refusing anything else keeps the
# download below predictable.
source0=${source0//%\{url\}/$url}
source0=${source0//%\{name\}/$name}
source0=${source0//%\{version\}/$version}
[[ "$source0" == http*://* ]] || die "Source0 did not expand to an URL: $source0"
[[ "$source0" != *%\{* ]] || die "Source0 uses unsupported macros: $source0"
source0=${source0%%\?*}
source0=${source0%%#*}
tarball=${source0##*/}

# COPR runs this as root with network access; install whatever the SRPM phase
# needs beyond a minimal chroot. Existing tools are never touched, which also
# keeps local runs (`SRPM_MAKE_NO_DNF=1 make srpm`) honest and fast.
install_pkgs() {
  command -v dnf >/dev/null 2>&1 || die "missing $1 and dnf is not available to install it"
  log "installing SRPM build helpers: $*"
  dnf install -y --setopt=install_weak_deps=False "$@" >&2
}

for tool in rpmbuild:rpm-build curl:curl tar:tar xz:xz cargo:cargo rustc:rust git:git-core; do
  cmd=${tool%%:*}
  pkg=${tool#*:}
  if ! have "$cmd" && [[ "${SRPM_MAKE_NO_DNF:-0}" != 1 ]]; then
    install_pkgs "$pkg"
  fi
  have "$cmd" || die "missing required command: $cmd"
done

[[ -x "$repo_root/scripts/vendor-cargo.sh" ]] \
  || die "vendor helper is missing or not executable: scripts/vendor-cargo.sh"

work=$(mktemp -d "${TMPDIR:-/tmp}/srpm-${name}-XXXXXX")
trap 'rm -rf "$work"' EXIT

log "$name $version: $source0"
curl -fL --retry 5 --retry-delay 3 -o "$work/$tarball" "$source0" \
  || die "failed to download $source0"

mkdir -p "$work/src"
tar -xf "$work/$tarball" -C "$work/src"
srcdir=$(find "$work/src" -mindepth 1 -maxdepth 1 -type d -print -quit)
[[ -n "$srcdir" ]] || die "upstream tarball has no top-level directory: $tarball"
[[ $(basename "$srcdir") == "$name-$version" ]] \
  || die "expected top-level directory '$name-$version' in $tarball, got '$(basename "$srcdir")'"

# Vendor the pinned crates and derive the cargo source-replacement config.
"$repo_root/scripts/vendor-cargo.sh" "$srcdir" "$work" "$name" "$version"

for generated in "$name-vendor-$version.tar.xz" cargo-config.toml; do
  [[ -f "$work/$generated" ]] || die "vendor helper did not produce $generated"
done

mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd)

log "building SRPM"
cp "$spec" "$work/"
rpmbuild -bs \
  --define "_sourcedir $work" \
  --define "_srcrpmdir $outdir" \
  --define "_topdir $work/rpmbuild" \
  "$work/$(basename "$spec")" \
  || die "rpmbuild -bs failed for $name"

log "SRPM written to $outdir"
