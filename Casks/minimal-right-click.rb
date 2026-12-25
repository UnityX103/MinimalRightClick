cask "minimal-right-click" do
  version "1.6.0"
  sha256 "17640b6af0ddba78bad8ba7ce924fc0d912f8eb351a6fe8d21b6392b21df67b8"

  url "https://github.com/UnityX103/MinimalRightClick/releases/download/v#{version}/MinimalRightClick-v#{version}-universal.zip"
  name "极简右键"
  name "MinimalRightClick"
  desc "极简原生 macOS 访达右键菜单扩展（新建 JSON、进入终端、拷贝路径、CrossOver 运行）"
  homepage "https://github.com/UnityX103/MinimalRightClick"

  depends_on macos: :ventura

  app "极简右键.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/极简右键.app"],
                   must_succeed: false
    system_command "/usr/bin/xattr",
                   args: ["-cr", "#{appdir}/极简右键.app"],
                   must_succeed: false
    system_command "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
                   args: ["-f", "-R", "-trusted", "#{appdir}/极简右键.app"],
                   must_succeed: false
    system_command "/usr/bin/pluginkit",
                   args: ["-a", "#{appdir}/极简右键.app/Contents/PlugIns/MinimalRightClickExtension.appex"],
                   must_succeed: false
    system_command "/usr/bin/pluginkit",
                   args: ["-e", "use", "-i", "com.xpy.MinimalRightClick.FinderSync"],
                   must_succeed: false
  end

  uninstall quit: "com.xpy.MinimalRightClick"

  caveats <<~EOS
    已安装「极简右键」并自动清理隔离属性、尝试启用访达扩展。
    如果右键菜单未立即生效，可运行独立初始化命令或手动在系统设置中勾选：
      curl -fsSL https://raw.githubusercontent.com/UnityX103/MinimalRightClick/main/scripts/init.sh | bash
    或打开：
      系统设置 → 通用 → 登录项与扩展 → 访达扩展 → 勾选「极简右键」
  EOS
end
