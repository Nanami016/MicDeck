# MicDeck

MicDeck 是面向 macOS 的非官方 DJI Mic Series Mobile Receiver 控制工具。提供原生菜单栏与独立的控制台，在同一 USB 控制会话中查看设备和管理参数，无需安装驱动或开启录音权限。

## 演示

https://github.com/user-attachments/assets/1ecb0c87-a18c-4e68-987f-0cc0b6c013ee

[单独播放或下载 MP4](https://github.com/user-attachments/assets/1ecb0c87-a18c-4e68-987f-0cc0b6c013ee) · 55.5 秒，无声。模拟模式展示一台接收器和一台发射器，TX 2 离线。

<details>
<summary>查看简短 GIF（双 TX 为模拟数据）</summary>

![MicDeck 控制台与原生菜单栏模拟演示](docs/media/micdeck-demo.gif)

</details>

## 功能

- RX：五档增益、单声道/立体声、监听增益、安全音轨、自动防爆音；查看物理降噪拨杆状态。
- TX：设备信息、估算电量、充电与输入电平；低切、断联自动关机、指示灯和三种独立音色预设。
- USB 自动重连、手动连接/断开、脱敏诊断复制与导出。
- 通过菜单栏打开控制台、退出程序，或跳转 macOS 登录项页面，由用户自行添加启动项。

## 兼容性

Apple Silicon，macOS 15 或更新版本。实机参数验收范围为 DJI Mic Mini 2 手机版 USB-C RX 与一只同型号、同固件 TX（02.03.17.00）；额外写入受设备能力与已验证组合限制。Mini 2S 专属自适应增益功能在 Mini 2 上显示不支持。单机实际使用听感反馈正常；未验证双 TX 实机、蓝牙直连、主动通话共存与实际重新登录自启，不应据此推断兼容性。详见 [测试与限制](docs/testing.md)。

## 安装与使用

1. 从 [GitHub Releases](https://github.com/Nanami016/MicDeck/releases) 下载同一版本的 `MicDeck-v1.0.0-arm64.dmg` 和 `SHA256SUMS`。需要对应源码时一并下载 `MicDeck-v1.0.0-source.tar.gz`。下列命令以 v1.0.0 为例，其他版本请替换文件名中的版本号。
2. 在终端进入下载目录，执行以下命令。只下载安装包时，第一条校验命令应输出该文件名和 `OK`。如校验失败，请停止安装。

   ```sh
   cd ~/Downloads
   grep '  MicDeck-v1\.0\.0-arm64\.dmg$' SHA256SUMS | shasum -a 256 -c -
   ```

   同时下载了 DMG、源码包和校验清单时，可直接运行 `shasum -a 256 -c SHA256SUMS` 核对两项。校验和用于检查文件完整性，发布者身份需另行核实。

3. 打开 DMG，把 MicDeck 拖到「应用程序」，推出磁盘映像，再从 Finder 打开 MicDeck。当前应用使用本机临时签名（ad hoc），未使用 Developer ID 签名，未经 Apple 公证。macOS 可能阻止启动。仅在确认来源可信且校验通过后，按系统提示在「系统设置 → 隐私与安全性」中选择「仍要打开」。若系统提示损坏或恶意软件，请停止安装，保留系统安全防护。
4. 插入手机版 USB-C 接收器，点击菜单栏声波图标，在 RX 和 TX 卡片间切换。需要完整窗口时，从「…」选择「打开控制台」。若设备未连接，请确认 USB 自动连接已开启或从该菜单手动连接。
5. 增益、声道、监听增益和音色需要先选值，再点击应用。其他已启用的设备开关会立即提交。等待设备确认后再继续，出现失败时以设备回读为准。关闭主窗口后菜单栏仍可用，从「…」选择「退出 MicDeck」可完全退出。

设备详情可能显示序列号和配对地址后缀。反馈问题时建议使用「导出脱敏诊断」，发送截图前遮住设备标识。

## 从源码构建

在 Apple Silicon Mac 上安装 Xcode Command Line Tools 和 Rust 1.96 或更新版本。首次构建需要获取 Cargo 锁定依赖。退出旧版 MicDeck，在解压后的源码目录或仓库根目录执行：

```sh
cargo test --locked
cargo run --locked -- --demo --smoke
sh package.sh
open dist/MicDeck.app
```

模拟运行 `cargo run --locked -- --demo` 使用示例数据，不访问 USB。退出正在运行的实例后，执行 `cargo run --locked -- --smoke` 可只读检查实机启动。该检查不会主动提交设置。

执行 `sh scripts/package-dmg.sh` 可在 `dist/` 生成 DMG 和单文件校验值。完整发布包的构建与人工核对步骤见[发布指南](docs/releasing.md)。

## 开发文档

- [架构与边界](docs/design.md)
- [测试与限制](docs/testing.md)

## 许可与致谢

GPL-3.0-or-later。USB、DUML、状态、控制器和测试改编自 [Lavdeck](https://github.com/piedol/lavdeck/tree/b7b22ff3a311cca5388a509eb937d67868011aab)，Copyright 2026 piedol；界面与协议参考 [Windows 接收器控制台](https://github.com/GM350234/mic-series-mobile-receiver-control/tree/1c59b5772188c3667ed4bc05664b2b96ce018575)（MIT）及 [DJIMicTray](https://github.com/qqqqqf-q/DJIMicTray/tree/474f3f59c6543c9c427dcab4ccc02d6508e27c16)（dji-mic-mo，BSD 2-Clause）。界面使用 Saira 字体（SIL OFL 1.1）。MicDeck 的基础样式与应用图标为独立绘制；控制台保留 MIT 上游的产品布局与交互逻辑。未使用游戏官方素材或第三方轮廓 SVG。

完整许可和第三方署名见 [LICENSE](LICENSE) 与 [第三方声明](notices/THIRD_PARTY_NOTICES.md)。分发二进制时须按 GPL 提供对应源码及构建文件，保留许可和署名。MicDeck 与 DJI 无官方关联。
