#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Tsiry Sandratraina
set -euo pipefail
os=$1 arch=$2
target=$arch-unknown-$os
root=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
out=$PWD/dist
mkdir -p "$out"
cd "$work"
mkdir -p sysroot bundle/{bin,licenses}
fetch() { curl -fLsS --retry 4 "$1" -o "$2"; }

case "$target" in
    x86_64-unknown-freebsd) platform=amd64/amd64 ;;
    aarch64-unknown-freebsd) platform=arm64/aarch64 ;;
    x86_64-unknown-netbsd) platform=amd64; machine_headers=amd64 ;;
    aarch64-unknown-netbsd) platform=evbarm-aarch64; machine_headers=aarch64 ;;
    x86_64-unknown-openbsd) platform=amd64 ;;
    aarch64-unknown-openbsd) platform=arm64 ;;
    *) exit 2 ;;
esac
if [[ $os == freebsd ]]; then
    url=https://download.freebsd.org/releases/$platform/15.0-RELEASE
    fetch "$url/MANIFEST" MANIFEST
    fetch "$url/base.txz" base.txz
    awk '$1=="base.txz" {print $2," base.txz"}' MANIFEST | sha256sum -c -
    tar -xJf base.txz -C sysroot ./lib ./usr/lib ./usr/include
    rm base.txz
elif [[ $os == openbsd ]]; then
    url=https://cdn.openbsd.org/pub/OpenBSD/8.0/$platform
    fetch "$url/SHA256" SHA256
    for set in base comp; do
        archive=${set}80.tgz
        fetch "$url/$archive" "$archive"
        awk -v a="$archive" '$2=="("a")" {print $4," "a}' SHA256 | sha256sum -c -
        paths=(./usr/lib)
        if [[ $set == comp ]]; then paths+=(./usr/include); fi
        tar -xzf "$archive" -C sysroot "${paths[@]}"
        rm "$archive"
    done
    mkdir -p sysroot/lib
    # OpenBSD ships versioned DSOs. Give cross-LLD the linker names.
    for lib in sysroot/usr/lib/lib*.so.*; do
        ln -sf "$(basename "$lib")" "${lib%%.so.*}.so"
    done
else
    url=https://archive.netbsd.org/pub/NetBSD-archive/NetBSD-10.1/$platform/binary/sets
    fetch "$url/SHA512" SHA512
    for set in base comp; do
        archive=$set.tar.xz
        fetch "$url/$archive" "$archive"
        awk -v a="$archive" '$2=="("a")" {print $4," "a}' SHA512 | sha512sum -c -
        paths=(./usr/lib)
        if [[ $set == comp ]]; then paths+=(./usr/include); else paths+=(./lib); fi
        tar -xJf "$archive" -C sysroot "${paths[@]}"
        rm "$archive"
    done
    # The comp set installs CPU headers in a named directory. Native C code
    # includes them through the installed system's machine alias.
    ln -s "$machine_headers" sysroot/usr/include/machine
    printf '#include <sys/types.h>\n#include <string.h>\n' |
        clang --target="$target" --sysroot="$work/sysroot" -x c -fsyntax-only -
fi
# Absolute library links in release sets refer to the guest root.
while IFS= read -r -d '' link; do
    dest=$(readlink "$link")
    if [[ $dest == /* ]]; then ln -sfn "$work/sysroot$dest" "$link"; fi
done < <(find sysroot/lib sysroot/usr/lib -type l -print0)
for driver in cc c++; do
    if [[ $os == freebsd ]]; then
        cat > "$driver" <<EOF
#!/usr/bin/env bash
args=()
for arg do [[ \$arg == --target=$target ]] || args+=("\$arg"); done
exec zig $driver -target $arch-freebsd.15.0 -L"$work/sysroot/usr/lib" -L"$work/sysroot/lib" "\${args[@]}"
EOF
    else
        compiler=clang
        if [[ $driver == c++ ]]; then compiler=clang++; fi
        cat > "$driver" <<EOF
#!/bin/sh
exec $compiler --target=$target --sysroot="$work/sysroot" -fuse-ld=lld -L"$work/sysroot/usr/lib" -L"$work/sysroot/lib" "\$@"
EOF
    fi
    chmod +x "$driver"
done
key=${target//-/_}
export "CARGO_TARGET_${key^^}_LINKER=$work/cc"
export "CC_$key=$work/cc" "CXX_$key=$work/c++" "AR_$key=llvm-ar"
export "BINDGEN_EXTRA_CLANG_ARGS_$key=--target=$target --sysroot=$work/sysroot"
export CARGO_INCREMENTAL=0 CARGO_PROFILE_RELEASE_LTO=off CARGO_PROFILE_RELEASE_STRIP=debuginfo
flags=()
if [[ $target == aarch64-unknown-netbsd || $os == openbsd ]]; then
    # Tier 3 target. Rustup distributes the source but no prebuilt standard library.
    rustup toolchain install nightly-2026-11-10 --profile minimal --component rust-src
    export RUSTUP_TOOLCHAIN=nightly-2026-11-10
    flags+=('-Zbuild-std=std,panic_abort')
else
    rustup toolchain install 1.100.0 --profile minimal --target "$target"
    export RUSTUP_TOOLCHAIN=1.100.0
fi
if [[ $os != freebsd ]]; then export LIBGHOSTTY_VT_SIMD=false; fi

build() {
    local app=$1 repo=$2 sha=$3 patch=$4
    git init -q "$app"
    (
        cd "$app"
        git fetch -q --depth=1 "https://github.com/$repo.git" "$sha"
        git checkout -q --detach FETCH_HEAD
        git submodule update --init --recursive --depth=1
        if [[ $app == herder ]]; then
            fetch https://static.crates.io/crates/boringtun/boringtun-0.7.1.crate boringtun.crate
            echo '15dd6a8a89cbe8997f37ca0cf035e6ea4d64cd2ecea4aed83ffb9f99f7126939  boringtun.crate' | sha256sum -c -
            mkdir -p vendor/boringtun
            tar -xzf boringtun.crate -C vendor/boringtun --strip-components=1
            (cd vendor/boringtun && patch -p1 < "$root/patches/boringtun-0.7.1-netbsd.patch")
            cp "$root/licenses/boringtun-0.7.1-LICENSE" "$work/bundle/licenses/boringtun-LICENSE"
            if [[ $os == netbsd ]]; then
                flags+=(--config profile.release.package.herder-daemon.opt-level=1 --config profile.release.package.herder-tui.opt-level=1)
            fi
        fi
        git apply "$root/patches/$patch"
        cargo build "${flags[@]}" --release --locked --target "$target" -p "$app"
        install -m755 "target/$target/release/$app" "$work/bundle/bin/$app"
        cp LICENSE "$work/bundle/licenses/$app-LICENSE"
        if [[ $app == herdr-core ]]; then
            cp crates/herdr-core/THIRD-PARTY-NOTICES "$work/bundle/licenses/"
        fi
    )
    rm -rf "$app"
}
build herdr-core herdrdev/herdr-core d21484342a1431b018f41e753b328ad049983649 herdr-core-v0.1.23-bsd.patch
build herdr herdrdev/herdr 2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01 herdr-v0.9.5-bsd.patch
build herder herder-sh/herder 8760f166fb7aa7c1164e54f3ee9b0eee70093efc herder-v0.27.3-bsd.patch

ln -s herdr-core bundle/bin/hc
machine=AArch64
if [[ $arch == x86_64 ]]; then machine='Advanced Micro Devices X86-64'; fi
for exe in bundle/bin/*; do
    readelf -h "$exe" | grep -F "Machine:" | grep -F "$machine"
    case "$os" in
        freebsd) readelf -lW "$exe" | grep -F /libexec/ld-elf.so.1 ;;
        openbsd) readelf -lW "$exe" | grep -F /usr/libexec/ld.so ;;
        netbsd) readelf -lW "$exe" | grep -F /libexec/ld.elf_so ;;
    esac
done
cp -R "$root/patches" bundle/
name=herder-$os-$arch.tar.gz
tar -czf "$out/$name" -C bundle .
(cd "$out" && sha256sum "$name" > "$name.sha256")
