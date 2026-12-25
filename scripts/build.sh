#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../VERSION
source "$ROOT_DIR/VERSION"

ARCH="universal"
SIGN_ID="-"
OUTPUT_DIR="$ROOT_DIR/build"
INSTALL=0
NOTARIZE=0

usage() {
    cat <<EOF
用法: $(basename "$0") [选项]

选项:
  --arch <arm64|x86_64|universal>  编译架构（默认: universal）
  --sign <identity|->              代码签名身份，默认 "-"（ad-hoc 签名）
  --output <dir>                   构建输出目录（默认: ./build）
  --install                        安装到 /Applications/极简右键.app 并启用访达扩展
  --notarize                       检测到 Apple 公证环境变量时执行 notarytool 公证与 stapler 装订
  -h, --help                       显示帮助信息
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch)
            ARCH="${2:-}"
            shift 2
            ;;
        --sign)
            SIGN_ID="${2:-}"
            shift 2
            ;;
        --output)
            OUTPUT_DIR="${2:-}"
            shift 2
            ;;
        --install)
            INSTALL=1
            shift
            ;;
        --notarize)
            NOTARIZE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "错误: 未知参数 $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

case "$ARCH" in
    arm64|x86_64|universal) ;;
    *)
        echo "错误: --arch 仅支持 arm64、x86_64 或 universal（收到: $ARCH）" >&2
        exit 1
        ;;
esac

SDK="$(xcrun --show-sdk-path)"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/minimal-right-click-build.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

mkdir -p "$OUTPUT_DIR"
APP_BUNDLE="$OUTPUT_DIR/极简右键.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
EXT_BUNDLE="$APP_CONTENTS/PlugIns/MinimalRightClickExtension.appex"
EXT_CONTENTS="$EXT_BUNDLE/Contents"
EXT_MACOS="$EXT_CONTENTS/MacOS"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$EXT_MACOS"

render_plist() {
    local src="$1"
    local dst="$2"
    sed -e "s/__VERSION__/${VERSION}/g" -e "s/__BUILD__/${BUILD}/g" "$src" > "$dst"
}

render_plist "$ROOT_DIR/Resources/App-Info.plist" "$APP_CONTENTS/Info.plist"
render_plist "$ROOT_DIR/Resources/Extension-Info.plist" "$EXT_CONTENTS/Info.plist"

compile_host() {
    local target_arch="$1"
    local out_bin="$2"
    echo "[build] 编译宿主 App (${target_arch})..."
    swiftc -O \
        -sdk "$SDK" \
        -target "${target_arch}-apple-macosx13.0" \
        -framework Cocoa \
        "$ROOT_DIR/Sources/App/CoreLogic.swift" \
        "$ROOT_DIR/Sources/App/AppMain.swift" \
        -o "$out_bin"
}

compile_extension() {
    local target_arch="$1"
    local out_bin="$2"
    echo "[build] 编译访达扩展 (${target_arch})..."
    swiftc -O \
        -application-extension \
        -parse-as-library \
        -module-name MinimalRightClickExtension \
        -sdk "$SDK" \
        -target "${target_arch}-apple-macosx13.0" \
        -framework Cocoa \
        -framework FinderSync \
        -Xlinker -e -Xlinker _NSExtensionMain \
        "$ROOT_DIR/Sources/Extension/FinderSync.swift" \
        -o "$out_bin"
}

HOST_OUT="$APP_MACOS/MinimalRightClick"
EXT_OUT="$EXT_MACOS/MinimalRightClickExtension"

if [[ "$ARCH" == "universal" ]]; then
    compile_host "arm64" "$WORK_DIR/MinimalRightClick-arm64"
    compile_host "x86_64" "$WORK_DIR/MinimalRightClick-x86_64"
    lipo -create "$WORK_DIR/MinimalRightClick-arm64" "$WORK_DIR/MinimalRightClick-x86_64" -output "$HOST_OUT"

    compile_extension "arm64" "$WORK_DIR/MinimalRightClickExtension-arm64"
    compile_extension "x86_64" "$WORK_DIR/MinimalRightClickExtension-x86_64"
    lipo -create "$WORK_DIR/MinimalRightClickExtension-arm64" "$WORK_DIR/MinimalRightClickExtension-x86_64" -output "$EXT_OUT"
else
    compile_host "$ARCH" "$HOST_OUT"
    compile_extension "$ARCH" "$EXT_OUT"
fi

chmod +x "$HOST_OUT" "$EXT_OUT"

SIGN_EXTRA_ARGS=()
if [[ "$SIGN_ID" == "-" ]]; then
    SIGN_EXTRA_ARGS=(--timestamp=none)
elif [[ "$NOTARIZE" -eq 1 || "$SIGN_ID" == Developer\ ID* ]]; then
    SIGN_EXTRA_ARGS=(--options runtime --timestamp)
else
    SIGN_EXTRA_ARGS=(--timestamp=none)
fi

echo "[build] 代码签名（身份: ${SIGN_ID}）..."
codesign --force --sign "$SIGN_ID" \
    --entitlements "$ROOT_DIR/Resources/Extension.entitlements" \
    "${SIGN_EXTRA_ARGS[@]}" \
    "$EXT_BUNDLE"

codesign --force --sign "$SIGN_ID" \
    "${SIGN_EXTRA_ARGS[@]}" \
    "$APP_BUNDLE"

if [[ "$NOTARIZE" -eq 1 ]]; then
    if [[ "$SIGN_ID" == "-" ]]; then
        echo "[notarize] 当前为 ad-hoc 签名，跳过 Apple 公证。"
    elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
        echo "[notarize] 正在提交 Apple 公证..."
        NOTARY_ZIP="$WORK_DIR/notarize.zip"
        ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$NOTARY_ZIP"
        xcrun notarytool submit "$NOTARY_ZIP" \
            --apple-id "$APPLE_ID" \
            --team-id "$APPLE_TEAM_ID" \
            --password "$APPLE_APP_SPECIFIC_PASSWORD" \
            --wait
        echo "[notarize] 正在装订公证票据..."
        xcrun stapler staple "$APP_BUNDLE"
        xcrun stapler validate "$APP_BUNDLE"
    else
        echo "[notarize] 未检测到完整的 Apple 公证环境变量（APPLE_ID / APPLE_TEAM_ID / APPLE_APP_SPECIFIC_PASSWORD），跳过公证。"
    fi
fi

echo "[verify] 校验签名与架构..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
lipo -info "$HOST_OUT"
lipo -info "$EXT_OUT"

echo "[build] 构建完成: $APP_BUNDLE (v${VERSION}, build ${BUILD})"

if [[ "$INSTALL" -eq 1 ]]; then
    DEST_APP="/Applications/极简右键.app"
    echo "[install] 安装到 $DEST_APP..."
    pkill -x MinimalRightClick 2>/dev/null || true
    pkill -x MinimalRightClickExtension 2>/dev/null || true
    sleep 0.2

    rm -rf "$DEST_APP"
    ditto "$APP_BUNDLE" "$DEST_APP"
    xattr -dr com.apple.quarantine "$DEST_APP" 2>/dev/null || true

    LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    if [[ -x "$LSREGISTER" ]]; then
        "$LSREGISTER" -f -R -trusted "$DEST_APP"
    fi
    pluginkit -a "$DEST_APP/Contents/PlugIns/MinimalRightClickExtension.appex" 2>/dev/null || true
    pluginkit -e use -i com.xpy.MinimalRightClick.FinderSync

    codesign --verify --deep --strict "$DEST_APP"
    echo "[install] 当前扩展状态:"
    pluginkit -m -v -i com.xpy.MinimalRightClick.FinderSync || true
fi
