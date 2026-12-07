#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Tsiry Sandratraina
#
# Install the unkernel and unkernel-native CLIs from a release of
# tsirysndr/unkernel-assets:
#
#   curl -fsSL https://raw.githubusercontent.com/tsirysndr/unkernel-assets/main/install.sh | sh
#
# The latest release, into ~/.local/bin. To choose:
#
#   UNKERNEL_VERSION=v261129-71166e8   a release tag instead of the latest
#   UNKERNEL_INSTALL_DIR=/usr/local/bin  where the executable goes
#   UNKERNEL_CLI=unkernel-native      install only the Rust CLI (or unkernel for only the boot CLI)
#   sh install.sh [VERSION]            the same, as an argument
#
# Each tarball is checked against its release checksum. Needs
# curl or wget, tar, and sha256sum or shasum. Platforms: darwin and linux on
# x86_64 and aarch64 (x86_64 needs a CPU with AVX2).
set -eu

REPO=${UNKERNEL_REPO:-tsirysndr/unkernel-assets}
VERSION=${1:-${UNKERNEL_VERSION:-latest}}
DIR=${UNKERNEL_INSTALL_DIR:-$HOME/.local/bin}

die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

case ${UNKERNEL_CLI:-both} in
both) tools="unkernel unkernel-native" ;;
unkernel|unkernel-native) tools=$UNKERNEL_CLI ;;
*) die "UNKERNEL_CLI must be both, unkernel or unkernel-native" ;;
esac

case $(uname -s) in
Darwin) os=darwin ;;
Linux) os=linux ;;
*) die "$(uname -s) is not a platform with a release (darwin, linux)" ;;
esac
if [ "$os" = linux ] && [ -f /etc/alpine-release ]; then os=linux-musl; fi
case $(uname -m) in
x86_64 | amd64) arch=x86_64 ;;
arm64 | aarch64) arch=aarch64 ;;
*) die "$(uname -m) is not an architecture with a release (x86_64, aarch64)" ;;
esac
if [ "$tools" != unkernel-native ] && [ "$arch" = x86_64 ] && [ "$os" != darwin ] && [ -r /proc/cpuinfo ] && ! grep -q avx2 /proc/cpuinfo; then
	printf 'install.sh: warning: this CPU has no AVX2, which the x86_64 executable needs\n' >&2
fi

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
	VERSION=$(resolve) || die "cannot resolve the latest release"
	[ -n "$VERSION" ] || die "latest release has no tag"
fi
case $VERSION in v*) ;; *) VERSION=v$VERSION ;; esac
base=https://github.com/$REPO/releases/download/$VERSION
printf 'install.sh: %s for %s-%s from %s (%s)\n' "$tools" "$os" "$arch" "$REPO" "$VERSION"

# Verify and unpack all selected programs before replacing either executable.
for tool in $tools; do
	file=$tool-$os-$arch.tar.gz
	case "$tool:$os" in
	unkernel-native:*|*:linux-musl) manifest=$file.sha256 ;;
	*) manifest=SHA256SUMS ;;
	esac
	fetch "$base/$manifest" "$tmp/$manifest" || die "missing $manifest in $VERSION; for older releases use UNKERNEL_CLI=unkernel"
	expected=$(awk -v name="./$file" '$2 == name { print $1 }' "$tmp/$manifest")
	[ -n "$expected" ] || die "missing checksum for $file"
	fetch "$base/$file" "$tmp/$file" || die "download failed for $file"
	actual=$(sum "$tmp/$file")
	[ "$actual" = "$expected" ] || die "checksum mismatch for $file"
	tar -xzf "$tmp/$file" -C "$tmp" "$tool"
done

mkdir -p "$DIR"
for tool in $tools; do
	if [ -w "$DIR" ]; then
		install -m 755 "$tmp/$tool" "$DIR/$tool"
	else
		sudo install -m 755 "$tmp/$tool" "$DIR/$tool"
	fi
	printf 'install.sh: installed %s/%s\n' "$DIR" "$tool"
done
# shellcheck disable=SC2016 # Print the literal PATH expression.
case ":$PATH:" in
*":$DIR:"*) ;;
*) printf 'Add the install directory to PATH: export PATH="%s:$PATH"\n' "$DIR" >&2 ;;
esac
