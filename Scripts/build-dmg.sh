#!/usr/bin/env bash
#
# build-dmg.sh - 重新构建 App(含新图标) + 打包 DMG(含 Applications 快捷方式)
#
# 用法: ./Scripts/build-dmg.sh [version]
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT="$ROOT_DIR/MantaSFTP.xcodeproj"
SCHEME="MantaSFTP"
CONFIGURATION="Release"

VERSION="${1:-0.1.0}"

ARCHIVE_PATH="$ROOT_DIR/build/MantaSFTP-$VERSION.xcarchive"
EXPORT_DIR="$ROOT_DIR/build/export"
APP_PATH="$EXPORT_DIR/MantaSFTP.app"
DMG_PATH="$ROOT_DIR/build/MantaSFTP-$VERSION.dmg"

echo "╔══════════════════════════════════════════════════════╗"
echo "║  MantaSFTP $VERSION - 构建 + DMG 打包                   ║"
echo "╚══════════════════════════════════════════════════════╝"
echo ""

# ─── 1. Archive ──────────────────────────────────────────

echo "=== [1/4] xcodebuild archive ==="
rm -rf "$ARCHIVE_PATH"
set +e
xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -archivePath "$ARCHIVE_PATH" \
    -destination 'generic/platform=macOS' \
    CODE_SIGN_IDENTITY="Developer ID Application" \
    DEVELOPMENT_TEAM="N33BWHJDRQ" \
    > "$ROOT_DIR/build/archive.log" 2>&1
ARCHIVE_RC=$?
set -e
tail -3 "$ROOT_DIR/build/archive.log"

if [ $ARCHIVE_RC -ne 0 ] || [ ! -d "$ARCHIVE_PATH" ]; then
    echo "❌ Archive 失败,查看: $ROOT_DIR/build/archive.log"
    exit 1
fi
echo "✓ Archive 完成"
echo ""

# ─── 2. Export ───────────────────────────────────────────

echo "=== [2/4] 导出 .app ==="
EXPORT_OPTIONS="$ROOT_DIR/build/ExportOptions.plist"
mkdir -p "$ROOT_DIR/build"
cat > "$EXPORT_OPTIONS" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>teamID</key>
    <string>N33BWHJDRQ</string>
    <key>signingStyle</key>
    <string>automatic</string>
</dict>
</plist>
PLIST

rm -rf "$EXPORT_DIR"
set +e
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -exportPath "$EXPORT_DIR" \
    > "$ROOT_DIR/build/export.log" 2>&1
EXPORT_RC=$?
set -e
tail -3 "$ROOT_DIR/build/export.log"

if [ $EXPORT_RC -ne 0 ] || [ ! -d "$APP_PATH" ]; then
    echo "❌ 导出失败,查看: $ROOT_DIR/build/export.log"
    exit 1
fi
echo "✓ 导出完成"
echo ""

# ─── 3. 打包 DMG(含 Applications 快捷方式) ───────────────

echo "=== [3/4] 打包 DMG ==="
rm -f "$DMG_PATH"

# 创建临时 DMG 目录
DMG_STAGING="$ROOT_DIR/build/dmg-staging"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"

# 复制 App
cp -R "$APP_PATH" "$DMG_STAGING/MantaSFTP.app"

# 创建 Applications 快捷方式(别名)
# 方法: 创建一个指向 /Applications 的 symlink
ln -s /Applications "$DMG_STAGING/Applications"

# 用 hdiutil 创建 DMG
hdiutil create \
    -volname "MantaSFTP" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH" 2>&1 | tail -3

if [ ! -f "$DMG_PATH" ]; then
    echo "❌ DMG 创建失败"
    exit 1
fi

DMG_SIZE=$(du -h "$DMG_PATH" | cut -f1)
echo "✓ DMG 创建完成: $DMG_PATH ($DMG_SIZE)"
echo ""

# 清理临时目录
rm -rf "$DMG_STAGING"

# ─── 4. 验证 ─────────────────────────────────────────────

echo "=== [4/4] 验证 ==="
echo "DMG 内容:"
hdiutil attach "$DMG_PATH" -nobrowse -mountpoint /tmp/manta-dmg-verify 2>/dev/null
ls -la /tmp/manta-dmg-verify/
echo ""
echo "App 签名验证:"
codesign --verify --deep --strict /tmp/manta-dmg-verify/MantaSFTP.app 2>&1 && echo "✓ 签名有效" || echo "⚠️ 签名问题"
echo ""
echo "spctl 检查:"
spctl --assess --type execute --verbose /tmp/manta-dmg-verify/MantaSFTP.app 2>&1
hdiutil detach /tmp/manta-dmg-verify 2>/dev/null
echo ""

echo "╔══════════════════════════════════════════════════════╗"
echo "║  ✅  DMG 打包完成                                      ║"
echo "║                                                       ║"
echo "║  产物: $DMG_PATH     ║"
echo "║  大小: $DMG_SIZE                                       ║"
echo "║  内容: MantaSFTP.app + Applications 快捷方式          ║"
echo "║                                                       ║"
echo "║  用户拖拽 App 到 Applications 即可安装                 ║"
echo "╚══════════════════════════════════════════════════════╝"
