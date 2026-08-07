#!/usr/bin/env bash
#
# build-libssh2.sh - 编译 libssh2 + OpenSSL 为 macOS 静态 xcframework
#
# 产物:
#   MantaSFTP/Vendor/libssh2.xcframework  (含 libssh2.a + libssl.a + libcrypto.a + 头文件)
#
# 目的:进程内静态链接,零运行时依赖,满足沙盒与公证。
# 不依赖 Homebrew,在干净环境可复现。
#
# 用法:
#   ./Scripts/build-libssh2.sh
#
# 依赖:autoconf automake libtool pkg-config(Mac 上一般已有)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
VENDOR_DIR="$ROOT_DIR/MantaSFTP/Vendor"
BUILD_DIR="$VENDOR_DIR/build"

LIBSSH2_VERSION="1.11.1"
OPENSSL_VERSION="3.4.0"

LIBSSH2_TARBALL="libssh2-$LIBSSH2_VERSION.tar.gz"
LIBSSH2_URL="https://www.libssh2.org/download/$LIBSSH2_TARBALL"
LIBSSH2_SRC_DIR="libssh2-$LIBSSH2_VERSION"

OPENSSL_TARBALL="openssl-$OPENSSL_VERSION.tar.gz"
OPENSSL_URL="https://www.openssl.org/source/$OPENSSL_TARBALL"
OPENSSL_SRC_DIR="openssl-$OPENSSL_VERSION"

MACOS_MIN_VERSION="14.0"

# 架构列表
ARCHS=("arm64" "x86_64")

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

echo "╔══════════════════════════════════════════════════════╗"
echo "║  构建 libssh2 $LIBSSH2_VERSION + OpenSSL $OPENSSL_VERSION  ║"
echo "║  目标: macOS arm64 + x86_64 静态库                   ║"
echo "╚══════════════════════════════════════════════════════╝"
echo ""

# ─── 下载源码 ────────────────────────────────────────────

download_source() {
    local url=$1
    local tarball=$2
    local src_dir=$3

    if [ -d "$src_dir" ]; then
        echo "✓ $src_dir 已存在,跳过下载"
        return
    fi

    echo "↓ 下载 $tarball ..."
    curl -fsSL -o "$tarball" "$url"
    tar xzf "$tarball"
    rm -f "$tarball"
    echo "✓ $src_dir 下载完成"
}

echo "=== 下载源码 ==="
download_source "$OPENSSL_URL" "$OPENSSL_TARBALL" "$OPENSSL_SRC_DIR"
download_source "$LIBSSH2_URL" "$LIBSSH2_TARBALL" "$LIBSSH2_SRC_DIR"
echo ""

# ─── 编译 OpenSSL ────────────────────────────────────────

echo "=== 编译 OpenSSL $OPENSSL_VERSION ==="

OPENSSL_INSTALL_BASE="$BUILD_DIR/openssl-install"

for ARCH in "${ARCHS[@]}"; do
    OPENSSL_INSTALL="$OPENSSL_INSTALL_BASE-$ARCH"

    if [ -d "$OPENSSL_INSTALL/lib" ]; then
        echo "✓ OpenSSL $ARCH 已编译,跳过"
        continue
    fi

    echo "-> 编译 OpenSSL for $ARCH..."

    cd "$BUILD_DIR/$OPENSSL_SRC_DIR"

    # 清理上次编译
    make clean 2>/dev/null || true

    if [ "$ARCH" = "arm64" ]; then
        OPENSSL_HOST="darwin64-arm64-cc"
    else
        OPENSSL_HOST="darwin64-x86_64-cc"
    fi

    ./Configure "$OPENSSL_HOST" \
        no-shared \
        no-tests \
        --prefix="$OPENSSL_INSTALL" \
        -mmacosx-version-min="$MACOS_MIN_VERSION"

    make -j"$(sysctl -n hw.ncpu)"
    make install_sw

    make clean 2>/dev/null || true
    cd "$BUILD_DIR"
    echo "✓ OpenSSL $ARCH 编译完成"
done
echo ""

# ─── 编译 libssh2 ────────────────────────────────────────

echo "=== 编译 libssh2 $LIBSSH2_VERSION ==="

LIBSSH2_INSTALL_BASE="$BUILD_DIR/libssh2-install"

for ARCH in "${ARCHS[@]}"; do
    LIBSSH2_INSTALL="$LIBSSH2_INSTALL_BASE-$ARCH"
    OPENSSL_INSTALL="$OPENSSL_INSTALL_BASE-$ARCH"

    if [ -d "$LIBSSH2_INSTALL/lib" ]; then
        echo "✓ libssh2 $ARCH 已编译,跳过"
        continue
    fi

    echo "-> 编译 libssh2 for $ARCH..."

    cd "$BUILD_DIR/$LIBSSH2_SRC_DIR"

    # 清理上次编译
    make clean 2>/dev/null || true

    # 构建 flags
    if [ "$ARCH" = "arm64" ]; then
        CFLAGS="-arch arm64 -mmacosx-version-min=$MACOS_MIN_VERSION"
        HOST_FLAG="--host=aarch64-apple-darwin"
    else
        CFLAGS="-arch x86_64 -mmacosx-version-min=$MACOS_MIN_VERSION"
        HOST_FLAG="--host=x86_64-apple-darwin"
    fi

    CFLAGS="$CFLAGS" \
    PKG_CONFIG_PATH="$OPENSSL_INSTALL/lib/pkgconfig" \
    ./configure \
        $HOST_FLAG \
        --prefix="$LIBSSH2_INSTALL" \
        --disable-shared \
        --enable-static \
        --with-crypto=openssl \
        --with-libssl-prefix="$OPENSSL_INSTALL" \
        LIBS="-L$OPENSSL_INSTALL/lib" \
        CPPFLAGS="-I$OPENSSL_INSTALL/include"

    make -j"$(sysctl -n hw.ncpu)"
    make install

    make clean 2>/dev/null || true
    cd "$BUILD_DIR"
    echo "✓ libssh2 $ARCH 编译完成"
done
echo ""

# ─── 创建 fat 静态库 ─────────────────────────────────────

echo "=== 合并 fat 静态库 ==="

FAT_DIR="$BUILD_DIR/fat"
mkdir -p "$FAT_DIR/lib" "$FAT_DIR/include"

# 合并 libssh2
lipo -create \
    "$LIBSSH2_INSTALL_BASE-arm64/lib/libssh2.a" \
    "$LIBSSH2_INSTALL_BASE-x86_64/lib/libssh2.a" \
    -output "$FAT_DIR/lib/libssh2.a"

# 合并 libssl
lipo -create \
    "$OPENSSL_INSTALL_BASE-arm64/lib/libssl.a" \
    "$OPENSSL_INSTALL_BASE-x86_64/lib/libssl.a" \
    -output "$FAT_DIR/lib/libssl.a"

# 合并 libcrypto
lipo -create \
    "$OPENSSL_INSTALL_BASE-arm64/lib/libcrypto.a" \
    "$OPENSSL_INSTALL_BASE-x86_64/lib/libcrypto.a" \
    -output "$FAT_DIR/lib/libcrypto.a"

# 复制头文件(用 arm64 版的,两个架构头文件一样)
cp -R "$LIBSSH2_INSTALL_BASE-arm64/include/"* "$FAT_DIR/include/"
cp -R "$OPENSSL_INSTALL_BASE-arm64/include/openssl" "$FAT_DIR/include/"

echo "✓ fat 库创建完成"
echo "  libssh2.a: $(du -h "$FAT_DIR/lib/libssh2.a" | cut -f1)"
echo "  libssl.a:  $(du -h "$FAT_DIR/lib/libssl.a" | cut -f1)"
echo "  libcrypto.a: $(du -h "$FAT_DIR/lib/libcrypto.a" | cut -f1)"
echo ""

# ─── 创建 xcframework ───────────────────────────────────

echo "=== 创建 xcframework ==="

# libssh2.xcframework 包含 libssh2.a + libssl.a + libcrypto.a + 头文件
FRAMEWORK_DIR="$VENDOR_DIR/libssh2.xcframework"

# 清理旧的
rm -rf "$FRAMEWORK_DIR"

# 创建 macOS library slice
MACOS_DIR="$FRAMEWORK_DIR/macos-arm64_x86_64"
mkdir -p "$MACOS_DIR/Headers" "$MACOS_DIR/lib"

# 复制静态库
cp "$FAT_DIR/lib/libssh2.a" "$MACOS_DIR/lib/"
cp "$FAT_DIR/lib/libssl.a" "$MACOS_DIR/lib/"
cp "$FAT_DIR/lib/libcrypto.a" "$MACOS_DIR/lib/"

# 复制头文件
cp -R "$FAT_DIR/include/"* "$MACOS_DIR/Headers/"

# 创建 slice Info.plist
cat > "$MACOS_DIR/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>libssh2.a</string>
    <key>CFBundleIdentifier</key>
    <string>io.manta.sftp.libssh2</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>libssh2</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>1.11.1</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>MinimumOSVersion</key>
    <string>14.0</string>
</dict>
</plist>
PLIST

# 创建 xcframework Info.plist
cat > "$FRAMEWORK_DIR/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>AvailableLibraries</key>
    <array>
        <dict>
            <key>LibraryIdentifier</key>
            <string>macos-arm64_x86_64</string>
            <key>LibraryPath</key>
            <string>libssh2.a</string>
            <key>HeadersPath</key>
            <string>Headers</string>
            <key>SupportedArchitectures</key>
            <array>
                <string>arm64</string>
                <string>x86_64</string>
            </array>
            <key>SupportedPlatform</key>
            <string>macos</string>
        </dict>
    </array>
    <key>CFBundlePackageType</key>
    <string>XFWK</string>
    <key>CFBundleShortVersionString</key>
    <string>1.11.1</string>
    <key>CFBundleVersion</key>
    <string>1</string>
</dict>
</plist>
PLIST

echo "✓ xcframework 创建完成: $FRAMEWORK_DIR"
echo ""

# ─── 清理中间产物 ───────────────────────────────────────

echo "=== 清理中间产物 ==="
rm -rf "$BUILD_DIR/openssl-install-arm64" "$BUILD_DIR/openssl-install-x86_64"
rm -rf "$BUILD_DIR/libssh2-install-arm64" "$BUILD_DIR/libssh2-install-x86_64"
echo "✓ 清理完成"
echo ""

echo "╔══════════════════════════════════════════════════════╗"
echo "║  ✅  libssh2 xcframework 构建完成                     ║"
echo "║                                                       ║"
echo "║  产物: MantaSFTP/Vendor/libssh2.xcframework          ║"
echo "║  包含: libssh2.a + libssl.a + libcrypto.a (arm64+x86)║"
echo "║  头文件: libssh2.h, libssh2_sftp.h, openssl/*        ║"
echo "╚══════════════════════════════════════════════════════╝"
