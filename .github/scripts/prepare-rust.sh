#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

RUST_FEED="$PWD/feeds/packages/lang/rust"
RUST_MAKEFILE="$RUST_FEED/Makefile"
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPORT_DIR="${GITHUB_WORKSPACE:-$PWD}/build-reports"
mkdir -p "$REPORT_DIR"

# The current ImmortalWrt packages branch no longer ships lang/rust.
# The old feed mapped these two OpenWrt musl architectures to Rust triples.
OPENWRT_ARCH=$(make --no-print-directory -s -f - TOPDIR="$PWD" ci-openwrt-arch <<'MAKE'
include $(TOPDIR)/rules.mk
.PHONY: ci-openwrt-arch
ci-openwrt-arch:
	@printf '%s\n' '$(ARCH)'
MAKE
)
case "$OPENWRT_ARCH" in
	aarch64) RUST_TARGET=aarch64-unknown-linux-musl ;;
	x86_64) RUST_TARGET=x86_64-unknown-linux-musl ;;
	*)
		echo "Unsupported OpenWrt architecture: $OPENWRT_ARCH" >&2
		exit 1
		;;
esac

case "$RUST_TARGET" in
	aarch64-unknown-linux-musl|x86_64-unknown-linux-musl) ;;
	*)
		echo "Unsupported Rust target: $RUST_TARGET" >&2
		exit 1
		;;
esac
if [[ ! -f "$RUST_MAKEFILE" ]]; then
	echo "Rust feed is absent; using runner toolchain $RUST_TARGET without patching it" | tee "$REPORT_DIR/rust-toolchain.txt"
	RUST_MAKEFILE=""
fi

RUSTUP_BIN=$(command -v rustup || true)
if [ -z "$RUSTUP_BIN" ]; then
	for candidate in "$HOME/.cargo/bin/rustup" /usr/bin/rustup; do
		if [ -x "$candidate" ]; then RUSTUP_BIN=$candidate; break; fi
	done
fi
if [ -z "$RUSTUP_BIN" ]; then
	echo "rustup is missing from the GitHub runner" >&2
	exit 1
fi
PATH="$(dirname "$RUSTUP_BIN"):$PATH"
export PATH
RUST_TOOLCHAIN=$(rustup show active-toolchain | awk '{print $1}')
printf 'Rust toolchain: %s\nRust target: %s\n' "$RUST_TOOLCHAIN" "$RUST_TARGET" | tee "$REPORT_DIR/rust-toolchain.txt"

rustup target add --toolchain "$RUST_TOOLCHAIN" "$RUST_TARGET"
RUST_ROOT=$(rustup run "$RUST_TOOLCHAIN" rustc --print sysroot)
test -d "$RUST_ROOT/lib/rustlib/$RUST_TARGET/lib"
for tool in cargo rustc rustdoc; do
	test -x "$RUST_ROOT/bin/$tool"
done

if [[ -n "$RUST_MAKEFILE" ]]; then
	# Replace the source bootstrap before OpenWrt expands its host build rules.
	{
		printf 'CI_RUST_ROOT:=%s\n' "$RUST_ROOT"
		cat "$SCRIPT_DIR/rust-prebuilt.mk"
	} > "$RUST_FEED/ci-prebuilt.mk"
	# shellcheck disable=SC2016 # Match the literal Make expression.
	sed -i '/^include \.\/ci-prebuilt.mk$/d; /^$(eval $(call HostBuild))$/i include ./ci-prebuilt.mk' "$RUST_MAKEFILE"
	grep -Fxq 'include ./ci-prebuilt.mk' "$RUST_MAKEFILE"
	sha256sum "$RUST_MAKEFILE" >> "$REPORT_DIR/rust-toolchain.txt"
fi

"$RUST_ROOT/bin/rustc" --version | tee -a "$REPORT_DIR/rust-toolchain.txt"
echo "Using runner Rust $RUST_TOOLCHAIN for $RUST_TARGET" | tee -a "$REPORT_DIR/rust-toolchain.txt"
