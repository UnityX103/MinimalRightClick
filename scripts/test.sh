#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../VERSION
source "$ROOT_DIR/VERSION"

APP_PATH="$ROOT_DIR/build/极简右键.app"
EXPECTED_ARCH="universal"

usage() {
    cat <<EOF
用法: $(basename "$0") [选项]

选项:
  --app <path>                       待验证的 极简右键.app 路径（默认: ./build/极简右键.app）
  --expected-arch <universal|arm64|x86_64>  期望架构（默认: universal）
  -h, --help                         显示帮助信息
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --app)
            APP_PATH="${2:-}"
            shift 2
            ;;
        --expected-arch)
            EXPECTED_ARCH="${2:-}"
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

echo "[test] 1/6 检查 Shell 脚本语法..."
for script in "$ROOT_DIR"/scripts/*.sh; do
    bash -n "$script"
done

echo "[test] 2/6 检查 Homebrew Cask 语法..."
ruby -c "$ROOT_DIR/Casks/minimal-right-click.rb"

echo "[test] 3/6 检查 plist / entitlements 格式..."
plutil -lint \
    "$ROOT_DIR/Resources/App-Info.plist" \
    "$ROOT_DIR/Resources/Extension-Info.plist" \
    "$ROOT_DIR/Resources/Extension.entitlements"

if [[ ! -d "$APP_PATH" ]]; then
    echo "错误: 未找到应用包 $APP_PATH，请先运行 ./scripts/build.sh" >&2
    exit 1
fi
APP_PATH="$(cd "$(dirname "$APP_PATH")" && pwd)/$(basename "$APP_PATH")"

plutil -lint \
    "$APP_PATH/Contents/Info.plist" \
    "$APP_PATH/Contents/PlugIns/MinimalRightClickExtension.appex/Contents/Info.plist"

BUILT_VER="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist")"
BUILT_BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP_PATH/Contents/Info.plist")"
if [[ "$BUILT_VER" != "$VERSION" || "$BUILT_BUILD" != "$BUILD" ]]; then
    echo "错误: 版本不一致，期望 ${VERSION} (${BUILD})，实际 ${BUILT_VER} (${BUILT_BUILD})" >&2
    exit 1
fi

echo "[test] 4/6 校验二进制架构与代码签名..."
HOST_BIN="$APP_PATH/Contents/MacOS/MinimalRightClick"
EXT_BIN="$APP_PATH/Contents/PlugIns/MinimalRightClickExtension.appex/Contents/MacOS/MinimalRightClickExtension"

check_arch() {
    local bin="$1"
    local info
    info="$(lipo -info "$bin")"
    echo "  $info"
    case "$EXPECTED_ARCH" in
        universal)
            echo "$info" | grep -q "arm64"
            echo "$info" | grep -q "x86_64"
            ;;
        arm64|x86_64)
            echo "$info" | grep -q "$EXPECTED_ARCH"
            ;;
    esac
}

check_arch "$HOST_BIN"
check_arch "$EXT_BIN"
codesign --verify --deep --strict "$APP_PATH"

echo "[test] 5/6 编译并运行 Swift 核心逻辑单元测试（终端回退 / 路径解析 / 重名递增 / CrossOver 容器探测）..."
TEST_WORK="$(mktemp -d "${TMPDIR:-/tmp}/minimal-right-click-test.XXXXXX")"
trap 'rm -rf "$TEST_WORK"' EXIT

SDK="$(xcrun --show-sdk-path)"
HOST_ARCH="$(uname -m)"
swiftc -O \
    -sdk "$SDK" \
    -target "${HOST_ARCH}-apple-macosx13.0" \
    "$ROOT_DIR/Sources/App/CoreLogic.swift" \
    "$ROOT_DIR/Tests/CoreLogicTests.swift" \
    -o "$TEST_WORK/CoreLogicTests"
"$TEST_WORK/CoreLogicTests"

echo "[test] 6/6 端到端实测自定义 URL 新建 JSON 文件与重名递增..."
E2E_DIR="$TEST_WORK/e2e"
mkdir -p "$E2E_DIR"
ENCODED_DIR="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$E2E_DIR")"
LAUNCH_URL="xpy-minimal-right-click://new-file?type=json&dir=${ENCODED_DIR}&silent=1"

wait_for_file() {
    local target="$1"
    local tries=0
    while [[ ! -f "$target" && "$tries" -lt 50 ]]; do
        sleep 0.1
        tries=$((tries + 1))
    done
    if [[ ! -f "$target" ]]; then
        echo "错误: 端到端测试未在超时内生成文件: $target" >&2
        exit 1
    fi
}

if [[ "${CI:-}" == "true" ]]; then
    LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    [[ -x "$LSREGISTER" ]] && "$LSREGISTER" -f "$APP_PATH" || true
fi

wait_for_app_exit() {
    local tries=0
    while pgrep -x MinimalRightClick >/dev/null 2>&1 && [[ "$tries" -lt 30 ]]; do
        sleep 0.1
        tries=$((tries + 1))
    done
}

wait_for_app_exit
open -g -a "$APP_PATH" "$LAUNCH_URL"
wait_for_file "$E2E_DIR/untitled.json"
wait_for_app_exit
sleep 0.2

open -g -a "$APP_PATH" "$LAUNCH_URL"
wait_for_file "$E2E_DIR/untitled (2).json"
wait_for_app_exit

EXPECTED_FILE="$TEST_WORK/expected.json"
printf '{\n}\n' > "$EXPECTED_FILE"
if ! cmp -s "$EXPECTED_FILE" "$E2E_DIR/untitled.json" || ! cmp -s "$EXPECTED_FILE" "$E2E_DIR/untitled (2).json"; then
    echo "错误: 新建 JSON 文件内容不符合预期" >&2
    exit 1
fi

echo "  PASS: 生成 untitled.json 与 untitled (2).json 且内容校验通过"
echo "[test] 全部测试通过！"
