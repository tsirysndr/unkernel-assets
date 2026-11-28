# unkernel-assets

Prebuilt kernels of [tsirysndr/unkernel](https://github.com/tsirysndr/unkernel)
as wasm modules, attached to this repository's releases by
`.github/workflows/release.yml`:

| Asset | Kernel |
| --- | --- |
| `unkernel.wasm` | Linux with OpenZFS built in (`KW_ZFS=1`, unkernel's `.agents/kernel/zfs.md`): the base bundle, kernel and initramfs; the build fails if the kernel lacks `CONFIG_ZFS` |
| `netbsd.wasm`, `netbsd-mp.wasm` | NetBSD GENERIC and GENERIC_MP |
| `freebsd.wasm`, `freebsd-mp.wasm` | FreeBSD GENERIC and GENERIC_MP |
| `openbsd.wasm`, `openbsd-mp.wasm` | OpenBSD GENERIC and GENERIC.MP |
| `xnu.wasm` | XNU, once unkernel has `kernel/xnu.sh` |

Each comes with a gzipped copy (`<file>.wasm.gz`), and `SHA256SUMS` lists them
all. The release notes name the unkernel commit the assets were built from.

## Checks

`.github/workflows/ci.yml` builds the same kernels on every push to `main`
(and by hand, for any unkernel ref) and boots each on the SDK host: Linux to
its base shell and a `poweroff`, each BSD to single user from its root image
and a `halt -p`, the SMP kernels on 2 CPUs. A boot passes when the CLI exits
0 and the log names the system. `build.yml` is the shared build, called by
both workflows.

## Releasing

- Push a tag `v<version>` to this repository: the workflow builds unkernel's
  `main` and publishes the release `v<version>`.
- Or run the workflow by hand (Actions > Release > Run workflow) with a ref of
  unkernel to build; check "release" to publish it as `v<YYMMDD>-<commit>`,
  leave it unchecked to only build the artifacts.

Running the kernels: `node js/cli.ts --kernel <file>` in an unkernel checkout,
with the disk images `kernel/<os>.sh image` builds (see unkernel's
`.agents/netbsd.md`, `freebsd.md` and `openbsd.md`).
