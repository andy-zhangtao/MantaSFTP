#!/usr/bin/env bash
#
# notarize.sh - 打包、签名、公证、装订、生成 DMG
#
# 完整流程:
#   1. xcodebuild archive (Release, Developer ID 签名)
#   2. xcodebuild -exportArchive (导出 .app)
#   3. 验证代码签名
#   4. 压缩为 zip(仅用于提交 Apple 公证)
#   5. notarytool submit (提交公证,等待通过)
#   6. stapler staple (装订公证票据到 .app)
#   7. 打包 DMG(含 Applications 快捷方式)
#   8. sign_update (对 DMG 生成 Sparkle 签名)
#
# 前置条件:
#   - Apple Developer 账号(Team ID: N33BWHJDRQ)
#   - Developer ID Application 证书已安装到钥匙串
#   - Apple ID + App-Specific Password(用于 notarytool)
#    notarytool 首次使用需要存储凭据:
#    xcrun notarytool store-credentials "manta-notary" \
#      --apple-id "你的AppleID" \
#      --team-id "N33BWHJDRQ" \
#      --password "App专用密码"
#
# 用法:
#   ./Scripts/notarize.sh                      # 默认版本 0.1.0
#   ./Scripts/notarize.sh 0.1.0                # 指定版本号
#   ./Scripts/notarize.sh 0.1.0 manta-notary   # 指定版本+keychain profile
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT="$ROOT_DIR/MantaSFTP.xcodeproj"
SCHEME="MantaSFTP"
CONFIGURATION="Release"

# 参数
VERSION="${1:-0.1.0}"
KEYCHAIN_PROFILE="${2:-manta-notary}"

# 产物路径
ARCHIVE_PATH="$ROOT_DIR/build/MantaSFTP-$VERSION.xcarchive"
EXPORT_DIR="$ROOT_DIR/build/export"
APP_PATH="$EXPORT_DIR/MantaSFTP.app"
ZIP_PATH="$ROOT_DIR/build/MantaSFTP-$VERSION.zip"        # 仅用于公证提交
DMG_PATH="$ROOT_DIR/build/MantaSFTP-$VERSION.dmg"        # 最终发布产物

# Sparkle 工具路径(SPM 缓存里)
SPARKLE_BIN="$HOME/Library/Developer/Xcode/DerivedData/MantaSFTP-*/SourcePackages/artifacts/sparkle/Sparkle/bin"
SIGN_UPDATE=$(find $SPARKLE_BIN -name "sign_update" 2>/dev/null | head -1)

echo "╔══════════════════════════════════════════════════════╗"
echo "║  MantaSFTP $VERSION 公证 + DMG 打包                     ║"
echo "║  Team ID: N33BWHJDRQ                                 ║"
echo "║  Keychain Profile: $KEYCHAIN_PROFILE                 ║"
echo "║  最终产物: DMG                                        ║"
echo "╚══════════════════════════════════════════════════════╝"
echo ""

# ─── 检查前置条件 ─────────────────────────────────────────

echo "=== 检查前置条件 ==="

if ! security find-identity -v -p codesigning | grep -q "Developer ID Application"; then
    echo "❌ 未找到 Developer ID Application 证书"
    echo "   请在 钥匙串访问 中安装 Developer ID 证书"
    exit 1
fi
echo "✓ Developer ID 证书已安装"

if ! xcrun notarytool history --keychain-profile "$KEYCHAIN_PROFILE" &>/dev/null; then
    echo "⚠️  Keychain profile '$KEYCHAIN_PROFILE' 未找到"
    echo "   首次使用需要存储公证凭据:"
    echo ""
    echo "   xcrun notarytool store-credentials \"$KEYCHAIN_PROFILE\" \\"
    echo "     --apple-id \"你的AppleID@email.com\" \\"
    echo "     --team-id \"N33BWHJDRQ\" \\"
    echo "     --password \"App专用密码\""
    echo ""
    echo "   获取 App 专用密码: https://appleid.apple.com -> 登录 -> App 专用密码"
    read -p "已存储凭据后按回车继续,或 Ctrl+C 退出..."
else
    echo "✓ Keychain profile '$KEYCHAIN_PROFILE' 可用"
fi
echo ""

# ─── 1. Archive ──────────────────────────────────────────

echo "=== [1/8] xcodebuild archive (Release) ==="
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
    echo "❌ Archive 失败 (退出码 $ARCHIVE_RC),查看日志: $ROOT_DIR/build/archive.log"
    exit 1
fi
echo "✓ Archive 完成: $ARCHIVE_PATH"
echo ""

# ─── 2. Export ───────────────────────────────────────────

echo "=== [2/8] 导出 .app ==="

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
    echo "❌ 导出失败 (退出码 $EXPORT_RC),查看日志: $ROOT_DIR/build/export.log"
    exit 1
fi
echo "✓ 导出完成: $APP_PATH"
echo ""

# ─── 3. 验证签名 ─────────────────────────────────────────

echo "=== [3/8] 验证代码签名 ==="
if codesign --verify --deep --strict "$APP_PATH" 2>/dev/null; then
    echo "✓ 代码签名验证通过"
else
    echo "❌ 代码签名验证失败"
    codesign --verify --deep --strict --verbose=2 "$APP_PATH" 2>&1
    exit 1
fi
echo ""

# ─── 4. 压缩 zip(仅用于公证提交) ─────────────────────────

echo "=== [4/8] 压缩为 zip(用于公证) ==="
rm -f "$ZIP_PATH"
cd "$EXPORT_DIR"
ditto -c -k --keepParent "MantaSFTP.app" "$ZIP_PATH"
cd "$ROOT_DIR"
ZIP_SIZE=$(du -h "$ZIP_PATH" | cut -f1)
echo "✓ zip 完成: $ZIP_PATH ($ZIP_SIZE)"
echo ""

# ─── 5. 提交公证 ─────────────────────────────────────────

echo "=== [5/8] 提交 Apple 公证 ==="
echo "   提交后通常需要 2-15 分钟,请耐心等待..."
echo ""

SUBMISSION_OUTPUT=$(xcrun notarytool submit "$ZIP_PATH" \
    --keychain-profile "$KEYCHAIN_PROFILE" \
    --wait 2>&1)

echo "$SUBMISSION_OUTPUT"

if echo "$SUBMISSION_OUTPUT" | grep -q "status: Accepted"; then
    echo ""
    echo "✅ 公证成功!"
elif echo "$SUBMISSION_OUTPUT" | grep -q "status: Invalid"; then
    echo ""
    echo "❌ 公证失败(Apple 拒绝)"
    SUBMISSION_ID=$(echo "$SUBMISSION_OUTPUT" | grep "id:" | head -1 | awk '{print $2}')
    if [ -n "$SUBMISSION_ID" ]; then
        echo "   查看详细日志:"
        echo "   xcrun notarytool log $SUBMISSION_ID --keychain-profile $KEYCHAIN_PROFILE"
    fi
    exit 1
else
    echo ""
    echo "⚠️  公证状态未知,请手动检查"
    exit 1
fi
echo ""

# ─── 6. 装订公证票据到 .app ──────────────────────────────

echo "=== [6/8] 装订公证票据 (stapler) ==="
xcrun stapler staple "$APP_PATH" 2>&1
if [ $? -eq 0 ]; then
    echo "✓ 装订完成"
else
    echo "⚠️  装订失败,但公证已通过(用户可联网验证)"
fi
xcrun stapler validate "$APP_PATH" 2>&1
echo ""

# ─── 7. 打包 DMG(含 Applications 快捷方式) ───────────────

echo "=== [7/8] 打包 DMG ==="
rm -f "$DMG_PATH"

# 创建临时 DMG 目录
DMG_STAGING="$ROOT_DIR/build/dmg-staging"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"

# 复制公证后的 App
cp -R "$APP_PATH" "$DMG_STAGING/MantaSFTP.app"

# 创建 Applications 快捷方式
ln -s /Applications "$DMG_STAGING/Applications"

# 创建 DMG
hdiutil create \
    -volname "MantaSFTP" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH" 2>&1 | tail -2

rm -rf "$DMG_STAGING"

if [ ! -f "$DMG_PATH" ]; then
    echo "❌ DMG 创建失败"
    exit 1
fi

DMG_SIZE=$(du -h "$DMG_PATH" | cut -f1)
echo "✓ DMG 创建完成: $DMG_PATH ($DMG_SIZE)"
echo ""

# 清理公证用的临时 zip(不再需要)
rm -f "$ZIP_PATH"
echo "✓ 已清理临时 zip"
echo ""

# ─── 8. Sparkle 签名(对 DMG) ─────────────────────────────

echo "=== [8/8] 生成 Sparkle 更新签名 ==="
if [ -n "$SIGN_UPDATE" ] && [ -x "$SIGN_UPDATE" ]; then
    SPARKLE_SIG=$("$SIGN_UPDATE" "$DMG_PATH" 2>&1)
    echo "✓ Sparkle 签名:"
    echo "   $SPARKLE_SIG"
    echo ""
    echo "   将以下内容填入 appcast.xml 的 <enclosure> 标签:"
    echo "   sparkle:edSignature=\"$SPARKLE_SIG\""
    echo "   length=\"$(stat -f%z "$DMG_PATH")\""
    echo "   type=\"application/octet-stream\""
else
    echo "⚠️  未找到 sign_update 工具,手动执行:"
    echo "   find ~/Library/Developer/Xcode/DerivedData -name sign_update"
    echo "   然后对 DMG 签名: sign_update $DMG_PATH"
fi
echo ""

# ─── 最终验证 ────────────────────────────────────────────

echo "=== 最终验证 ==="
echo "DMG 内容:"
hdiutil attach "$DMG_PATH" -nobrowse -mountpoint /tmp/manta-verify 2>/dev/null
ls -la /tmp/manta-verify/
echo ""
echo "App 签名:"
codesign --verify --deep --strict /tmp/manta-verify/MantaSFTP.app 2>&1 && echo "✓ 签名有效" || echo "⚠️ 签名问题"
echo ""
echo "Gatekeeper:"
spctl --assess --type execute --verbose /tmp/manta-verify/MantaSFTP.app 2>&1
hdiutil detach /tmp/manta-verify 2>/dev/null
echo ""

# ─── 完成 ────────────────────────────────────────────────

echo "╔══════════════════════════════════════════════════════╗"
echo "║  ✅  MantaSFTP $VERSION 公证 + DMG 完成                  ║"
echo "║                                                       ║"
echo "║  最终产物:                                             ║"
echo "║  DMG: $DMG_PATH"
echo "║  大小: $DMG_SIZE                                       ║"
echo "║  内容: MantaSFTP.app + Applications 快捷方式          ║"
echo "║  状态: Developer ID 签名 + Apple 公证 + 装订           ║"
echo "║                                                       ║"
echo "║  下一步:                                               ║"
echo "║  1. 上传 DMG 到 GitHub Release v$VERSION               ║"
echo "║  2. 用 Sparkle 签名更新 appcast.xml                    ║"
echo "║  3. 上传 appcast.xml 到 GitHub Release                 ║"
echo "╚══════════════════════════════════════════════════════╝"
