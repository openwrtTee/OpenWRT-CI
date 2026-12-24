#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

set -euo pipefail

RUST_MAKEFILE=""
for candidate in "$PWD/tools/rust/Makefile" "$PWD/feeds/packages/lang/rust/Makefile"; do
	if [ -f "$candidate" ]; then
		RUST_MAKEFILE=$candidate
		break
	fi
done
if [ -z "$RUST_MAKEFILE" ]; then
	echo "Could not find the OpenWrt Rust package Makefile" >&2
	exit 1
fi
RUST_FEED=$(dirname "$RUST_MAKEFILE")

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPORT_DIR="${GITHUB_WORKSPACE:-$PWD}/build-reports"
mkdir -p "$REPORT_DIR"

# Ask the feed for its target triple so CI and OpenWrt use the same mapping.
RUST_VALUES=""
for candidate in "$PWD/include/rust-values.mk" "$PWD/feeds/packages/lang/rust/rust-values.mk"; do
	if [ -f "$candidate" ]; then
		RUST_VALUES=$candidate
		break
	fi
done
if [ -z "$RUST_VALUES" ]; then
	echo "Could not find the OpenWrt Rust target mapping" >&2
	exit 1
fi
RUST_TARGET=$(make --no-print-directory -s -f - TOPDIR="$PWD" RUST_VALUES="$RUST_VALUES" ci-rust-target <<'MAKE'
include $(TOPDIR)/rules.mk
include $(RUST_VALUES)
.PHONY: ci-rust-target
ci-rust-target:
	@printf '%s\n' '$(RUSTC_TARGET_ARCH)'
MAKE
)
if [ -z "$RUST_TARGET" ]; then
	echo "Could not determine the Rust target triple" >&2
	exit 1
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

# Replace the source bootstrap before OpenWrt expands its host build rules.
{
	printf 'CI_RUST_ROOT:=%s\n' "$RUST_ROOT"
	cat "$SCRIPT_DIR/rust-prebuilt.mk"
} > "$RUST_FEED/ci-prebuilt.mk"
# Include the prebuilt override immediately before HostBuild is evaluated.
# This placement works for both the core tools/rust Makefile and older feed
# package layouts that keep the Rust package in feeds/packages.
TMP_MAKEFILE=$(mktemp)
RUST_FEED_REL=${RUST_FEED#"$PWD/"}
RUST_PREBUILT_INCLUDE="include \$(TOPDIR)/$RUST_FEED_REL/ci-prebuilt.mk"
awk -v include_line="$RUST_PREBUILT_INCLUDE" '
/^include .*\/ci-prebuilt\.mk$/ { next }
/^\$\(eval \$\(call HostBuild\)\)$/ {
	print include_line
}
{ print }
' "$RUST_MAKEFILE" > "$TMP_MAKEFILE"
cat "$TMP_MAKEFILE" > "$RUST_MAKEFILE"
rm -f "$TMP_MAKEFILE"
grep -Fxq "$RUST_PREBUILT_INCLUDE" "$RUST_MAKEFILE"

# Restored host staging directories can contain stamped Rust targets whose
# install symlinks were not restored. Install the runner toolchain directly
# so bindgen and other Rust host tools never depend on that stale stamp.
STAGING_BIN="$PWD/staging_dir/host/bin"
mkdir -p "$STAGING_BIN"
for tool in cargo rustc rustdoc; do
	ln -sfn "$RUST_ROOT/bin/$tool" "$STAGING_BIN/$tool"
	test -x "$STAGING_BIN/$tool"
done

"$RUST_ROOT/bin/rustc" --version | tee -a "$REPORT_DIR/rust-toolchain.txt"
echo "Using runner Rust $RUST_TOOLCHAIN for $RUST_TARGET" | tee -a "$REPORT_DIR/rust-toolchain.txt"
sha256sum "$RUST_MAKEFILE" >> "$REPORT_DIR/rust-toolchain.txt"
