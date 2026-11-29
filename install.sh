#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Tsiry Sandratraina
#
# Install the unkernel CLI, one executable, from a release of
# tsirysndr/unkernel-assets:
#
#   curl -fsSL https://raw.githubusercontent.com/tsirysndr/unkernel-assets/main/install.sh | sh
#
# The latest release, into ~/.local/bin. To choose:
#
#   UNKERNEL_VERSION=v261129-71166e8   a release tag instead of the latest
#   UNKERNEL_INSTALL_DIR=/usr/local/bin  where the executable goes
#   sh install.sh [VERSION]            the same, as an argument
#
# The tarball's SHA-256 is checked against the release's SHA256SUMS. Needs
# curl or wget, tar, and sha256sum or shasum. Platforms: darwin and linux on
# x86_64 and aarch64 (x86_64 needs a CPU with AVX2).
set -eu

REPO=${UNKERNEL_REPO:-tsirysndr/unkernel-assets}
VERSION=${1:-${UNKERNEL_VERSION:-latest}}
DIR=${UNKERNEL_INSTALL_DIR:-$HOME/.local/bin}

die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

case $(uname -s) in
Darwin) os=darwin ;;
Linux) os=linux ;;
*) die "$(uname -s) is not a platform with a release (darwin, linux)" ;;
esac
case $(uname -m) in
x86_64 | amd64) arch=x86_64 ;;
arm64 | aarch64) arch=aarch64 ;;
*) die "$(uname -m) is not an architecture with a release (x86_64, aarch64)" ;;
esac
if [ "$arch" = x86_64 ] && [ "$os" = linux ] && [ -r /proc/cpuinfo ] && ! grep -q avx2 /proc/cpuinfo; then
	printf 'install.sh: warning: this CPU has no AVX2, which the x86_64 executable needs\n' >&2
fi

if [ "$VERSION" = latest ]; then
	base=https://github.com/$REPO/releases/latest/download
else
	case $VERSION in v*) ;; *) VERSION=v$VERSION ;; esac
	base=https://github.com/$REPO/releases/download/$VERSION
fi
file=unkernel-$os-$arch.tar.gz

# fetch URL FILE: download, following redirects; fails on an HTTP error.
if command -v curl >/dev/null 2>&1; then
	fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }
	# The tag "latest" resolves to, from the redirect.
	resolve() { curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" | sed 's|.*/tag/||'; }
elif command -v wget >/dev/null 2>&1; then
	fetch() { wget -q -O "$2" "$1"; }
	resolve() { wget -q -O /dev/null -S "https://github.com/$REPO/releases/latest" 2>&1 | sed -n 's|.*[Ll]ocation: .*/tag/\([^ ]*\).*|\1|p' | tail -1; }
else
	die "curl or wget is needed"
fi
if command -v sha256sum >/dev/null 2>&1; then
	sum() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then
	sum() { shasum -a 256 "$1" | cut -d' ' -f1; }
else
	die "sha256sum or shasum is needed"
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/unkernel-install.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

if [ "$VERSION" = latest ]; then
	VERSION=$(resolve 2>/dev/null || true)
	[ -n "$VERSION" ] || VERSION=latest
fi
printf 'install.sh: unkernel %s for %s-%s from https://github.com/%s/releases\n' "$VERSION" "$os" "$arch" "$REPO"

fetch "$base/SHA256SUMS" "$tmp/SHA256SUMS" || die "no SHA256SUMS at $base/ (is $VERSION a release of $REPO?)"
expected=$(sed -n "s|^\([0-9a-f]*\) *\./$file\$|\1|p" "$tmp/SHA256SUMS")
[ -n "$expected" ] || die "$file is not in this release's SHA256SUMS (no executable for $os-$arch?)"
fetch "$base/$file" "$tmp/$file" || die "download of $base/$file failed"
actual=$(sum "$tmp/$file")
[ "$actual" = "$expected" ] || die "$file: SHA-256 $actual, the release says $expected"

tar -xzf "$tmp/$file" -C "$tmp" unkernel
mkdir -p "$DIR"
if [ -w "$DIR" ]; then
	install -m 755 "$tmp/unkernel" "$DIR/unkernel"
else
	printf 'install.sh: %s is not writable, using sudo\n' "$DIR" >&2
	sudo install -m 755 "$tmp/unkernel" "$DIR/unkernel"
fi
printf 'install.sh: installed %s/unkernel\n' "$DIR"

# shellcheck disable=SC2016  # the PATH line is for the user's shell
case ":$PATH:" in
*":$DIR:"*) ;;
*) printf 'install.sh: %s is not in your PATH; add it, for example:\n  export PATH="%s:$PATH"\n' "$DIR" "$DIR" >&2 ;;
esac
# shellcheck disable=SC2016
printf 'Run `unkernel` for Alpine on Linux, `unkernel --os netbsd|freebsd|openbsd` for the BSDs, `unkernel --help` for the rest.\n'
