#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../VERSION
source "$ROOT_DIR/VERSION"

APP_PATH="$ROOT_DIR/build/极简右键.app"
OUTPUT_DIR="$ROOT_DIR/dist"
ARCH_LABEL="universal"
NOTARIZE=0

usage() {
    cat <<EOF
用法: $(basename "$0") [选项]

选项:
  --app <path>          已构建的 极简右键.app 路径（默认: ./build/极简右键.app）
  --output <dir>        打包产物输出目录（默认: ./dist）
  --arch-label <label>  产物架构后缀（默认: universal）
  --notarize            若存在 Apple 公证环境变量，同时对 DMG 执行公证与装订
  -h, --help            显示帮助信息
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --app)
            APP_PATH="${2:-}"
            shift 2
            ;;
        --output)
            OUTPUT_DIR="${2:-}"
            shift 2
            ;;
        --arch-label)
            ARCH_LABEL="${2:-}"
            shift 2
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

if [[ ! -d "$APP_PATH" ]]; then
    echo "错误: 未找到应用包 $APP_PATH，请先运行 ./scripts/build.sh" >&2
    exit 1
fi

mkdir -p "$OUTPUT_DIR"
BASE_NAME="MinimalRightClick-v${VERSION}-${ARCH_LABEL}"
ZIP_PATH="$OUTPUT_DIR/${BASE_NAME}.zip"
DMG_PATH="$OUTPUT_DIR/${BASE_NAME}.dmg"
SUMS_PATH="$OUTPUT_DIR/SHA256SUMS.txt"

rm -f "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH"

echo "[package] 打包 ZIP: $ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/minimal-right-click-dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

ditto "$APP_PATH" "$STAGE_DIR/极简右键.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "[package] 打包 DMG: $DMG_PATH"
ATTEMPT=1
MAX_ATTEMPTS=3
until hdiutil create \
    -volname "极简右键 v${VERSION}" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"; do
    if [[ "$ATTEMPT" -ge "$MAX_ATTEMPTS" ]]; then
        echo "错误: hdiutil 创建 DMG 失败（已重试 ${MAX_ATTEMPTS} 次）" >&2
        exit 1
    fi
    echo "[package] hdiutil 重试 (${ATTEMPT}/${MAX_ATTEMPTS})..."
    ATTEMPT=$((ATTEMPT + 1))
    sleep 2
done

if [[ "$NOTARIZE" -eq 1 ]]; then
    if [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
        if codesign -dv "$APP_PATH" 2>&1 | grep -q "Authority=Developer ID Application"; then
            echo "[package] 提交 DMG 公证..."
            xcrun notarytool submit "$DMG_PATH" \
                --apple-id "$APPLE_ID" \
                --team-id "$APPLE_TEAM_ID" \
                --password "$APPLE_APP_SPECIFIC_PASSWORD" \
                --wait
            xcrun stapler staple "$DMG_PATH"
            xcrun stapler validate "$DMG_PATH"
        else
            echo "[package] 应用未使用 Developer ID 签名，跳过 DMG 公证。"
        fi
    fi
fi

echo "[package] 生成 SHA256SUMS.txt..."
(
    cd "$OUTPUT_DIR"
    shasum -a 256 "$(basename "$ZIP_PATH")" "$(basename "$DMG_PATH")" > "$(basename "$SUMS_PATH")"
)

cat "$SUMS_PATH"
echo "[package] 打包完成: $OUTPUT_DIR"
