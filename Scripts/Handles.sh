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

#避免TP-Link TPDS单调用者处理函数被GCC/LTO内联，导致栈帧超过1408字节。
#使用宽松的空白匹配，并保留上游已存在的noinline属性，兼容源码格式变化。
ZMESH_TPDS_FILE="$PACKAGE_PATH/zmesh/src/modules/proto_tplink_tpds.c"
if [ -f "$ZMESH_TPDS_FILE" ]; then
	ZMESH_FIX_APPLIED=false
	for FUNCTION in \
		tp_ensure_token_salt tp_load_auth_peers tp_save_auth_peers \
		tp_handle_wsc_m1 tp_handle_wsc_m3 tp_handle_wsc_m5 tp_handle_wsc_m7 tp_handle_wsc_m_done \
		tp_parse_tlv_0x96 tp_handle_vendor_sub tp_send_topo_response \
		tp_handle_link_metric_query tp_send_ap_cap_report
	do
		if sed -E -i \
		"s/^([[:space:]]*)static[[:space:]]+void[[:space:]]+(${FUNCTION})([[:space:]]*\()/\\1static __attribute__((noinline)) void \\2\\3/" \
		"$ZMESH_TPDS_FILE"; then
		ZMESH_FIX_APPLIED=true
		fi
		sed -i "s/^static void \(${FUNCTION}(\)/static __attribute__((noinline)) void \1/" "$ZMESH_TPDS_FILE"
		done
	if [ "$ZMESH_FIX_APPLIED" = true ]; then
		echo " "
		echo "zmesh tpds frame-size fix has been applied!"
	fi
fi

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"
