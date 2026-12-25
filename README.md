# 极简右键（MinimalRightClick）

一款原生 Swift 编写的轻量级 macOS 访达（Finder）右键菜单扩展，零第三方依赖、后台无常驻托盘图标（`LSUIElement`），支持 Apple Silicon 与 Intel 双架构（Universal `arm64` + `x86_64`，macOS 13.0+）。

## 功能一览

- **新建 → JSON 文件**：在当前目录快速创建 `untitled.json`（重名自动递增 `untitled (2).json`），默认内容为 `{}`，创建后自动在访达高亮选中。
- **进入终端**：优先使用 iTerm2，若未安装则自动回退到 macOS 系统自带「终端」（Terminal.app）；选中文件或 `.app` 包时打开其父目录，选中普通文件夹时直接进入该目录。
- **拷贝路径**：支持多选文件/目录换行拼接复制；在目录空白处右键则复制当前目录路径。
- **在 CrossOver 运行**（按需显示）：仅当本机已安装 `/Applications/CrossOver.app` 且选中 `.exe` / `.bat` / `.cmd` / `.msi` / `.lnk` 时显示在菜单顶部；未安装 CrossOver 的用户右键完全不会出现该菜单项。宿主进程自动探测 `BottleDir`、`~/Library/Application Support/CrossOver/Bottles` 与 `~/Documents`，优先使用 `Steam` 容器，无 `Steam` 时自动选择第一个有效容器（含 `cxbottle.conf`）。

## 安装方式

### 方式一：一行命令安装（推荐，免“文件已损坏”弹窗）

```bash
curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/install.sh | bash
```

如需指定版本：

```bash
curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/install.sh | bash -s -- --version v1.6.0
```

脚本会自动查询 GitHub Release、校验 `SHA256SUMS.txt`、安装到 `/Applications/极简右键.app`、清除隔离属性并自动注册启用访达扩展。

### 方式二：Homebrew 一键安装（免“文件已损坏”弹窗）

Cask 源码地址：[Casks/minimal-right-click.rb](https://github.com/UnityX103/MinimalRightClick/blob/main/Casks/minimal-right-click.rb)

复制以下单行命令即可完成 Tap、信任与安装（兼容 Homebrew 7+ 的 `brew trust` 机制及旧版 Homebrew；`postflight` 会自动清除隔离属性、注册应用并启用访达扩展，无需已移除的 `--no-quarantine` 参数）：

```bash
brew tap UnityX103/minimal-right-click https://github.com/UnityX103/MinimalRightClick && (brew trust unityx103/minimal-right-click 2>/dev/null || true) && brew install --cask minimal-right-click
```

### 方式三：手动下载 DMG 安装

1. 前往 [Releases](https://github.com/UnityX103/MinimalRightClick/releases) 下载最新版 `MinimalRightClick-vX.Y.Z-universal.dmg`。
2. 打开 DMG，将 `极简右键.app` 拖入 `Applications` 文件夹。
3. 执行下方「独立初始化命令」，一键清理浏览器隔离属性（避免提示“已损坏”）并注册启用访达扩展。

## 独立初始化命令（清理隔离属性 + 注册并启用访达扩展）

无论是手动拖入 DMG 安装，还是系统升级/重装后右键菜单未显示，都可以随时单独运行初始化脚本（执行 `xattr` 清隔离、`lsregister` 注册、`pluginkit` 注册启用并检查状态）：

```bash
# 远程一行初始化
curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/init.sh | bash

# 如需初始化后自动打开「系统设置 → 扩展」页面核对勾选状态
curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/init.sh | bash -s -- --open-settings

# 在仓库目录本地运行
./scripts/init.sh
```

> 可选参数：`--open-settings`（自动打开系统扩展设置页）、`--restart-finder`（重启访达立即刷新菜单）、`--app <路径>`（自定义应用路径）。

## 手动检查访达扩展

如右键菜单仍未立即生效，请手动确认：

1. 打开 **系统设置 → 通用 → 登录项与扩展 → 访达扩展**（或终端运行 `open "x-apple.systempreferences:com.apple.ExtensionsPreferences"`）。
2. 勾选 **极简右键**。
3. 如仍未显示，可按住 `Option` 右键程序坞中的访达图标，点击 **重新开启**。

也可通过终端检查扩展注册状态：

```bash
pluginkit -m -v -i com.xpy.MinimalRightClick.FinderSync
```

## 本地构建与测试

版本与构建号统一维护在根目录 [`VERSION`](./VERSION) 文件中。

```bash
# 编译 Universal（arm64 + x86_64）版本
./scripts/build.sh --arch universal --sign -

# 运行自动化测试（语法检查、架构与签名校验、核心逻辑单元测试、端到端新建 JSON 实测）
./scripts/test.sh

# 打包 ZIP、DMG 与 SHA256SUMS.txt 到 dist/
./scripts/package.sh

# 本机编译并直接覆盖安装到 /Applications/极简右键.app（可传入本机签名证书）
./scripts/build.sh --arch universal --sign "<证书SHA-1或名称>" --install
```

## GitHub Actions 云端打包与发版

- **CI（`.github/workflows/ci.yml`）**：每次推送到 `main` 或发起 PR 时，在 `macos-15` Runner 自动编译 Universal 应用、运行 `./scripts/test.sh`、打包 ZIP/DMG 并上传构建产物。
- **Release（`.github/workflows/release.yml`）**：推送 `v*` 标签（如 `git tag -a v1.6.0 -m "发布 v1.6.0" && git push origin v1.6.0`）或手动触发 `workflow_dispatch` 时，自动校验标签与 `VERSION` 一致、构建测试并发布 GitHub Release。

### 未来接入 Apple Developer ID 签名与公证（可选）

当前无需任何付费证书即可完成完整云端发版。未来如需为 DMG 接入官方公证，只需在仓库 `Settings → Secrets and variables → Actions` 中配置以下 Secrets，`release.yml` 会自动切换为 Developer ID Hardened Runtime 签名并执行 `notarytool` 公证与 `stapler` 装订：

| Secret 名称 | 说明 |
| --- | --- |
| `APPLE_CERTIFICATE_BASE64` | Developer ID Application `.p12` 证书的 Base64 编码 |
| `APPLE_CERTIFICATE_PASSWORD` | `.p12` 导出密码 |
| `APPLE_SIGNING_IDENTITY` | 签名身份全称（如 `Developer ID Application: Name (TEAMID)`） |
| `APPLE_ID` | Apple ID 邮箱 |
| `APPLE_TEAM_ID` | Apple Developer Team ID |
| `APPLE_APP_SPECIFIC_PASSWORD` | App 专用密码 |

## 许可协议

本项目基于 [MIT License](./LICENSE) 开源。
