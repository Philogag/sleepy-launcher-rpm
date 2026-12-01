#!/usr/bin/env bash
# Regenerate the vendored crate archive and the cargo source-replacement config
# for an unpacked upstream tree.
#
#   scripts/vendor-cargo.sh <srcdir> <outdir> <name> <version>
#
# Produces in <outdir>:
#   <name>-vendor-<version>.tar.xz   vendor/ tree, unpacked by %setup -a1
#   cargo-config.toml                [source."git+…"] tables for %prep
#
# Network is required: cargo downloads the crates pinned in Cargo.lock (git
# dependencies included). The Cargo.lock is the only version authority — this
# script refuses to resolve versions on its own.
set -euo pipefail

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*" >&2; }

[[ $# -eq 4 ]] || die "usage: ${0##*/} <srcdir> <outdir> <name> <version>"

srcdir=$1
outdir=$2
name=$3
version=$4

command -v cargo >/dev/null 2>&1 || die "cargo not found"
command -v tar >/dev/null 2>&1 || die "tar not found"

[[ -d "$srcdir" ]] || die "source directory not found: $srcdir"
[[ -f "$srcdir/Cargo.toml" ]] || die "Cargo.toml not found in $srcdir"
[[ -f "$srcdir/Cargo.lock" ]] \
  || die "Cargo.lock not found in $srcdir — refusing to vendor an unpinned dependency tree"

# The spec version has to match the crate version, otherwise the vendor archive
# and the sources in the SRPM would describe different releases.
crate_version=$(awk '
  /^\[package\]/ { inpkg = 1; next }
  /^\[/          { inpkg = 0 }
  inpkg && /^[ \t]*version[ \t]*=/ {
    line = $0
    sub(/^[^=]*=[ \t]*/, "", line)
    gsub(/["'\'']/, "", line)
    sub(/[ \t]+$/, "", line)
    print line
    exit
  }
' "$srcdir/Cargo.toml")
[[ -n "$crate_version" ]] || die "cannot read [package] version from $srcdir/Cargo.toml"
[[ "$crate_version" == "$version" ]] \
  || die "version mismatch: Cargo.toml has $crate_version, spec has $version"

mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd)

tmp=$(mktemp -d "${TMPDIR:-/tmp}/cargo-vendor-${name}-XXXXXX")
trap 'rm -rf "$tmp"' EXIT

cd "$srcdir"

# --versioned-dirs keeps several versions of one crate (e.g. md-5 0.10 and 0.11
# are both in the lock file) from overwriting each other in vendor/.
log "vendoring $name $version"
cargo vendor --locked --versioned-dirs vendor >"$tmp/cargo-config.toml"

# A dependency-less crate produces no vendor/ at all; keep the archive shape
# constant so %%cargo_prep -v vendor always finds its directory.
mkdir -p vendor

# Keep only the git source replacements. %cargo_prep already writes the
# crates-io replacement and the vendored-sources directory, and duplicating
# those tables would make .cargo/config.toml invalid TOML.
awk '
  /^\[source\."git\+/ { keep = 1 }
  /^\[/ && !/^\[source\."git\+/ { keep = 0 }
  keep
' "$tmp/cargo-config.toml" >"$outdir/cargo-config.toml"

if ! grep -q '^\[source\."git+' "$outdir/cargo-config.toml"; then
  # Not an error: it just means the dependency tree is registry-only.
  log "warning: Cargo.lock pins no git sources; cargo-config.toml is empty"
fi

tarball="$outdir/$name-vendor-$version.tar.xz"
rm -f "$tarball"
tar -cJf "$tarball" vendor

log "wrote $(basename "$tarball")"
