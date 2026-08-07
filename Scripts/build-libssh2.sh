#!/usr/bin/env bash
#
# build-libssh2.sh — 编译 libssh2 + OpenSSL 为 macOS xcframework
#
# 产物:
#   Vendor/libssh2.xcframework
#   Vendor/OpenSSL.xcframework  (libcrypto + libssl)
#
# 目的:进程内静态链接,零运行时依赖,满足沙盒与公证。
# 参考路径已由 termo/icloudza 验证可行。
#
# 用法:
#   ./Scripts/build-libssh2.sh
#
# 依赖:automake autoconf libtool pkg-config(Mac 上一般已有)
#
# 注意:本脚本仅在 M2 落地时填充实现在;当前为骨架占位。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
VENDOR_DIR="$ROOT_DIR/MantaSFTP/Vendor"
BUILD_DIR="$VENDOR_DIR/build"

LIBSSH2_VERSION="1.11.1"
OPENSSL_VERSION="3.4.0"

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

echo "==> M2 占位脚本:实际构建逻辑在 M2 落地时补全"
echo "    libssh2 $LIBSSH2_VERSION + OpenSSL $OPENSSL_VERSION -> xcframework"
echo "    目标: $VENDOR_DIR"
exit 0
