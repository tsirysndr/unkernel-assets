// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Tsiry Sandratraina
//
// Entry of the single-binary unkernel CLI (build.yml, job cli): unkernel's
// dist/cli.mjs (pnpm build) compiled by `bun build --compile`, with the
// kernel embedded next to it (--asset unkernel.wasm, which is where the CLI
// looks: new URL("./unkernel.wasm", import.meta.url)). This file is copied
// to dist/ first, so ./cli.mjs resolves.
//
// JavaScriptCore keeps memory64 behind an option, which Bun takes from the
// environment when it starts (BUN_JSC_useWasmMemory64); the wasm64 kernels
// (XNU, a plain vmlinux build) do not even parse without it. When it is not
// set, this process runs the executable again with it, on the same console,
// and exits as the child does (Ctrl-C reaches the child from the terminal;
// SIGTERM and SIGHUP are passed on).
if (!process.env.BUN_JSC_useWasmMemory64) {
	const child = Bun.spawn([process.execPath, ...process.argv.slice(2)], {
		stdio: ["inherit", "inherit", "inherit"],
		env: { ...process.env, BUN_JSC_useWasmMemory64: "1" },
	});
	process.on("SIGINT", () => {});
	for (const sig of ["SIGTERM", "SIGHUP"]) process.on(sig, () => child.kill(sig));
	const code = await child.exited;
	process.exit(typeof code === "number" ? code : 1);
}

// The CLI takes the distro images' release URL from the version in the
// package.json above itself (new URL("..", import.meta.url)); inside the
// binary there is no such file, so the URL is given here instead: the
// release the binary belongs to, defined at build time
// (--define UNKERNEL_ASSETS_RELEASE_URL=...). UNKERNEL_RELEASE_URL in the
// environment still wins, as in the npm package.
process.env.UNKERNEL_RELEASE_URL ||= UNKERNEL_ASSETS_RELEASE_URL;
await import("./cli.mjs");
