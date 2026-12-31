#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

FEEDS_PATH="./feeds"
PACKAGE_PATH="./package"

#修补命令统一入口：FIX <名称> <守卫目录> <命令...>
#守卫目录不存在时直接跳过，保证在 bash -e 下不中断
FIX() {
	local NAME=$1
	local GUARD=$2
	shift 2

	[ -d "$GUARD" ] || [ -f "$GUARD" ] || return 0

	echo " "
	if "$@"; then
		echo "$NAME has been fixed!"
	else
		echo "$NAME fix failed; continuing!"
	fi
}

#关闭GnuTLS的TPM2自动探测，避免引入未声明的TSS2依赖
GNUTLS_FILE="$FEEDS_PATH/packages/libs/gnutls/Makefile"
FIX "gnutls" "$GNUTLS_FILE" sed -i '/package.mk/a CONFIGURE_ARGS += --without-tpm2' "$GNUTLS_FILE"

# PPP 2.5.5 does not link correctly with GCC 15/musl and global LTO.
PPP_FILE="$PACKAGE_PATH/network/services/ppp/Makefile"
if [ -f "$PPP_FILE" ]; then
	if sed -i 's/^PKG_BUILD_FLAGS:=.*lto.*$/PKG_BUILD_FLAGS:=gc-sections no-lto/' "$PPP_FILE"; then
		echo "ppp has been fixed!"
	else
		echo "ppp fix failed; continuing!"
	fi
fi

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"
