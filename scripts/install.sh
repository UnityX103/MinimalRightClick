#!/usr/bin/env bash
set -euo pipefail

REPO="UnityX103/MinimalRightClick"
APP_NAME="极简右键.app"
DEST_APP="/Applications/${APP_NAME}"
EXT_ID="com.xpy.MinimalRightClick.FinderSync"
TARGET_VERSION=""

usage() {
    cat <<EOF
极简右键一键安装脚本（免隔离属性，不会触发“文件已损坏”）

用法:
  curl -fsSL https://raw.githubusercontent.com/${REPO}/main/scripts/install.sh | bash
  curl -fsSL https://raw.githubusercontent.com/${REPO}/main/scripts/install.sh | bash -s -- --version v1.6.0

选项:
  --version <vX.Y.Z>  安装指定版本标签（默认自动获取最新 Release）
  -h, --help          显示帮助信息
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            TARGET_VERSION="${2:-}"
            shift 2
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

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "错误: 极简右键仅支持 macOS（13.0+）。" >&2
    exit 1
fi

resolve_latest_tag() {
    local effective_url
    effective_url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/${REPO}/releases/latest" || true)"
    if [[ "$effective_url" == */releases/tag/* ]]; then
        echo "${effective_url##*/releases/tag/}"
        return 0
    fi
    curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" \
        | sed -n 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' \
        | head -n 1
}

if [[ -z "$TARGET_VERSION" ]]; then
    echo "[1/5] 查询最新版本..."
    TARGET_VERSION="$(resolve_latest_tag)"
fi

if [[ -z "$TARGET_VERSION" ]]; then
    echo "错误: 无法获取最新 Release 版本号，请检查网络连接或使用 --version 手动指定。" >&2
    exit 1
fi

if [[ "$TARGET_VERSION" != v* ]]; then
    TARGET_VERSION="v${TARGET_VERSION}"
fi

ZIP_NAME="MinimalRightClick-${TARGET_VERSION}-universal.zip"
BASE_URL="https://github.com/${REPO}/releases/download/${TARGET_VERSION}"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/minimal-right-click-install.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "[2/5] 下载 ${ZIP_NAME} 与校验文件..."
curl -fL --progress-bar "${BASE_URL}/${ZIP_NAME}" -o "${TMP_DIR}/${ZIP_NAME}"
curl -fsSL "${BASE_URL}/SHA256SUMS.txt" -o "${TMP_DIR}/SHA256SUMS.txt"

echo "[3/5] 校验 SHA-256..."
EXPECTED_SHA="$(awk -v f="$ZIP_NAME" '$2 == f || $2 == "*" f { print $1; exit }' "${TMP_DIR}/SHA256SUMS.txt")"
if [[ -z "$EXPECTED_SHA" ]]; then
    echo "错误: SHA256SUMS.txt 中未找到 ${ZIP_NAME} 的校验记录。" >&2
    exit 1
fi
ACTUAL_SHA="$(shasum -a 256 "${TMP_DIR}/${ZIP_NAME}" | awk '{ print $1 }')"
if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
    echo "错误: SHA-256 校验失败！" >&2
    echo "  期望: $EXPECTED_SHA" >&2
    echo "  实际: $ACTUAL_SHA" >&2
    exit 1
fi
echo "  SHA-256 校验通过: $ACTUAL_SHA"

echo "[4/5] 解压并安装到 ${DEST_APP}..."
EXTRACT_DIR="${TMP_DIR}/extract"
mkdir -p "$EXTRACT_DIR"
ditto -x -k "${TMP_DIR}/${ZIP_NAME}" "$EXTRACT_DIR"

if [[ ! -d "${EXTRACT_DIR}/${APP_NAME}" ]]; then
    echo "错误: 解压后未找到 ${APP_NAME}" >&2
    exit 1
fi

pkill -x MinimalRightClick 2>/dev/null || true
pkill -x MinimalRightClickExtension 2>/dev/null || true
sleep 0.2

run_privileged() {
    if [[ -w "/Applications" ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

run_privileged rm -rf "$DEST_APP"
run_privileged ditto "${EXTRACT_DIR}/${APP_NAME}" "$DEST_APP"
run_privileged xattr -dr com.apple.quarantine "$DEST_APP" 2>/dev/null || true

echo "[5/5] 注册并启用访达扩展..."
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f -R -trusted "$DEST_APP"
fi
pluginkit -a "${DEST_APP}/Contents/PlugIns/MinimalRightClickExtension.appex" 2>/dev/null || true
pluginkit -e use -i "$EXT_ID" || true

cat <<EOF

========================================
「极简右键」${TARGET_VERSION} 安装完成！
========================================
安装位置: ${DEST_APP}

如果访达右键菜单未立即出现，请按以下步骤启用：
  1. 打开「系统设置 → 通用 → 登录项与扩展 → 访达扩展」
  2. 勾选「极简右键」
  3. 如有需要，可按 Option + 右键访达图标选择「重新开启」

查看当前扩展状态命令:
  pluginkit -m -v -i ${EXT_ID}
EOF
