#!/usr/bin/env bash
set -euo pipefail

APP_PATH="/Applications/极简右键.app"
EXT_ID="com.xpy.MinimalRightClick.FinderSync"
OPEN_SETTINGS=0
RESTART_FINDER=0

usage() {
    cat <<EOF
极简右键独立初始化脚本（清理隔离属性、注册应用、启用并刷新访达扩展）

用法:
  curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/init.sh | bash
  curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/init.sh | bash -s -- --open-settings
  ./scripts/init.sh [--app /Applications/极简右键.app] [--open-settings] [--restart-finder]

选项:
  --app <path>       指定已安装的 极简右键.app 路径（默认: /Applications/极简右键.app）
  --open-settings    初始化后自动打开「系统设置 → 扩展」页面以便核对勾选状态
  --restart-finder   初始化后重启访达（Finder）以立即刷新右键菜单
  -h, --help         显示帮助信息
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --app)
            APP_PATH="${2:-}"
            shift 2
            ;;
        --open-settings)
            OPEN_SETTINGS=1
            shift
            ;;
        --restart-finder)
            RESTART_FINDER=1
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

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "错误: 本初始化脚本仅支持 macOS。" >&2
    exit 1
fi

EXT_PATH="${APP_PATH}/Contents/PlugIns/MinimalRightClickExtension.appex"
if [[ ! -d "$APP_PATH" || ! -d "$EXT_PATH" ]]; then
    echo "错误: 未找到已安装的 ${APP_PATH}" >&2
    echo "请先安装「极简右键」，例如：" >&2
    echo "  curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/install.sh | bash" >&2
    exit 1
fi

run_privileged() {
    if [[ -w "$APP_PATH" ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

echo "[1/4] 清理隔离属性（com.apple.quarantine）..."
run_privileged xattr -dr com.apple.quarantine "$APP_PATH" 2>/dev/null || true
run_privileged xattr -cr "$APP_PATH" 2>/dev/null || true

echo "[2/4] 注册应用到 LaunchServices..."
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f -R -trusted "$APP_PATH"
else
    echo "提示: 未找到 lsregister，跳过 LaunchServices 注册。"
fi

echo "[3/4] 注册、启用并刷新 FinderSync 访达扩展..."
pkill -x MinimalRightClickExtension 2>/dev/null || true
sleep 0.2
pluginkit -a "$EXT_PATH" 2>/dev/null || true
pluginkit -e use -i "$EXT_ID"

if [[ "$RESTART_FINDER" -eq 1 ]]; then
    echo "  正在重启访达（Finder）以刷新右键菜单..."
    killall Finder 2>/dev/null || true
fi

echo "[4/4] 检查当前扩展注册与启用状态..."
STATUS_OUT="$(pluginkit -m -v -i "$EXT_ID" 2>&1 || true)"
echo "$STATUS_OUT"

if [[ "$OPEN_SETTINGS" -eq 1 ]]; then
    echo "正在打开「系统设置 → 扩展」..."
    open "x-apple.systempreferences:com.apple.ExtensionsPreferences" || true
fi

cat <<EOF

========================================
「极简右键」初始化完成！
========================================
• 如上方状态以 "+" 开头，表示访达扩展已注册并启用。
• 如右键菜单仍未出现，可前往以下位置手动确认已勾选「极简右键」：
    系统设置 → 通用 → 登录项与扩展 → 访达扩展
• 也可执行以下命令快速打开扩展设置页：
    open "x-apple.systempreferences:com.apple.ExtensionsPreferences"
• 若需立即刷新访达菜单，可重新运行并附加 --restart-finder 参数，或按 Option + 右键程序坞访达图标选择「重新开启」。
EOF
