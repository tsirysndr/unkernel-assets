# unkernel-assets

Prebuilt systems of [tsirysndr/unkernel](https://github.com/tsirysndr/unkernel)
as wasm modules, with the disk images and a single-file CLI that boots them,
attached to this repository's releases by `.github/workflows/release.yml`:

| Asset | What |
| --- | --- |
| `unkernel-<os>-<arch>.tar.gz` | The `unkernel` CLI as one executable for `darwin`, `linux` and Alpine (`linux-musl`) on `x86_64` and `aarch64`: unkernel's `dist/cli.mjs` compiled by [Bun](https://bun.sh) with `unkernel.wasm` embedded, and this release as the place it downloads the other assets from |
| `unkernel-native-<os>-<arch>.tar.gz` | Rust/Wasmtime CLI from `native/wasmtime-host`, including `unkernel-native serve` for private workers. Each archive has a SHA-256 sidecar. |
| `workerd-unkernel-<os>-<arch>.tar.gz` | Patched self-hosted workerd for Linux and macOS (`darwin`) on x86_64 and aarch64, with the Unkernel secondary CPU binding, source revisions and a SHA-256 sidecar. The **Patched workerd** workflow attaches these archives after release publication and can also be run manually against an existing release tag. |
| `worker-linux.tar.gz` | Linux kernel bundle, SMP kernel, base initramfs and writable disk template for automatic private worker setup. |
| `unkernel.wasm` | Linux with OpenZFS built in (`KW_ZFS=1`, unkernel's `.agents/kernel/zfs.md`): the base bundle, kernel and initramfs; the build fails if the kernel lacks `CONFIG_ZFS` |
| `alpine.erofs`, `debian.erofs`, `distros.json` | The distro images Linux boots (`--distro alpine`, the default, or `debian`) and their index |
| `netbsd.wasm`, `netbsd-mp.wasm`, `netbsd.img.gz` | NetBSD GENERIC and GENERIC_MP, and the multi-user disk image of the base sets |
| `freebsd.wasm`, `freebsd-mp.wasm`, `freebsd.img.gz` | FreeBSD GENERIC and GENERIC_MP, and its disk image |
| `openbsd.wasm`, `openbsd-mp.wasm`, `openbsd.img.gz` | OpenBSD GENERIC and GENERIC.MP, and its disk image |
| `zircon.wasm`, `zircon-mp.wasm` | Zircon wasm64 kernels for one or multiple CPUs. Supply a matching Fuchsia boot image (ZBI) to boot userspace. |
| (no `xnu.wasm`) | XNU is built on macOS as a check but not published: it links kwemu (GPL-2.0-or-later) into APSL-2.0 code. `kernel/xnu.sh kernel` builds it on a Mac, `kernel/xnu.sh image` its root disk from that Mac's own macOS |

Each kernel comes with a gzipped copy (`<file>.wasm.gz`), and `SHA256SUMS`
lists assets packaged together. Alpine CLI archives also have individual SHA-256 files. The release notes name the unkernel commit the assets were
built from.

## The CLI

With [Homebrew](https://brew.sh), on macOS or Linux:

```sh
brew install tsirysndr/tap/unkernel
```

Or install both the standalone boot CLI (`unkernel`) and the Rust worker CLI (`unkernel-native`) into `~/.local/bin`:

```sh
curl -fsSL https://raw.githubusercontent.com/tsirysndr/unkernel-assets/main/install.sh | sh
```

`install.sh` picks the executable for this machine (darwin or linux, x86_64
or aarch64), verifies each archive against its release checksum and
installs the selected programs. Use `UNKERNEL_CLI=unkernel-native sh install.sh` for just the Rust CLI or `UNKERNEL_CLI=unkernel sh install.sh` for just the original CLI, including releases that predate the Rust archives. `UNKERNEL_VERSION=v261129-71166e8` (or `sh install.sh VERSION`)
installs that release instead of the latest, `UNKERNEL_INSTALL_DIR` another
directory (`sudo` is used when it is not writable). Or take the tarball from
a release yourself:

```sh
tar xzf unkernel-darwin-aarch64.tar.gz      # or linux-x86_64, linux-aarch64, darwin-x86_64
./unkernel                                  # Alpine on the Linux kernel (the image is downloaded once)
./unkernel --distro debian                  # Debian
./unkernel --distro none                    # the base shell (busybox), no download
./unkernel --os netbsd                      # NetBSD multi-user, to a login (root, no password)
./unkernel --os freebsd --cpus 2            # FreeBSD on 2 CPUs (the -mp kernel)
./unkernel --os openbsd                     # OpenBSD
./unkernel --os xnu --kernel kernel.wasm --disk root.img  # XNU: kernel and root disk both from kernel/xnu.sh on your Mac
./unkernel --kernel URL --initrd URL ...    # any kernel or initrd by URL, cached
./unkernel --help                           # everything else
```

Everything the CLI downloads (`--distro`, `--os`, `--kernel URL`,
`--initrd URL`) is kept in `~/.cache/unkernel` (`UNKERNEL_CACHE_DIR`), from
the release the executable was built with (`UNKERNEL_RELEASE_URL` picks
another). A `--os` disk image is yours after the download: the system writes
it in place (`--snapshot` keeps the writes in memory; delete the cached file
to start over). Ctrl-] quits; the exit code is 0 for a power off.

The executable runs on Bun's JavaScriptCore, which has the JSPI the kernels
need and, behind an option the executable turns on for itself, the memory64
the wasm64 XNU kernel needs. On x86_64 it needs a CPU with AVX2 (Bun's
default build). `cli/entry.mjs` is its entry.

For a private worker, run the enrollment command from the SSH dashboard. The agent installs the worker tools, prepares the Linux assets and precompiles the kernels on the worker.

## Checks

`.github/workflows/ci.yml` builds the same assets on every push to `main`
(and by hand, for any unkernel ref) and boots each on the SDK host: Linux to
its base shell and a `poweroff`, then Alpine and Debian from the distro
images; each BSD to single user from its root image and a `halt -p`, the SMP
kernels on 2 CPUs, then multi-user from its disk image to a login. A boot
passes when the CLI exits 0 and the log names the system. The executables
are built and checked in the same workflow (`build.yml`, job `cli`): each
boots the base shell and NetBSD multi-user (`--os netbsd`, from a local copy
of the release) on its own platform.

## Releasing

- Push a tag `v<version>` to this repository: the workflow builds unkernel's
  `main` and publishes the release `v<version>`.
- Or run the workflow by hand (Actions > Release > Run workflow) with a ref of
  unkernel to build; check "release" to publish it as `v<YYMMDD>-<commit>`,
  leave it unchecked to only build the artifacts.

The executables of a release download from that release; the ones `ci.yml`
builds download from this repository's latest release.

Running the kernels from an unkernel checkout: `node js/cli.ts --kernel
<file>`, with the disk images `kernel/<os>.sh image` builds (see unkernel's
`.agents/netbsd.md`, `freebsd.md`, `openbsd.md` and `xnu.md`).

### Herder on FreeBSD, NetBSD, and OpenBSD

Release assets named `herder-<os>-<arch>.tar.gz` contain `herder`, `herdr`,
and `hc` (a link to `herdr-core`). Choose `freebsd` or `netbsd` and
`x86_64` or `aarch64` (ARM64), or use `openbsd` with `aarch64` for OpenBSD 8.0. Each archive has a matching `.sha256` file.
Extract it and add its `bin` directory to your PATH.

The release workflow builds all five bundles. To rebuild them for an existing
release, run **Herder for BSD** in Actions and enter the release tag.
