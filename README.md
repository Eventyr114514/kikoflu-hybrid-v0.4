<div align="center">
  <img src="assets/icons/app_icon_opaque.png" alt="FLU V0.4" width="120" height="120">

  # kikoflu—自用改版V0.4

  **FLU V0.4 · Windows 本地音声库客户端**

  基于 [KikoFlu](https://github.com/pa-jesusf/KikoFlu) 的非官方自用改版，重点修好「本地源」和「在线源」的边界。

  ![status](https://img.shields.io/badge/status-V0.4-2ea44f)
  ![platform](https://img.shields.io/badge/platform-Windows%20x64-0078d4)
  ![license](https://img.shields.io/badge/license-GPL--3.0-blue)

</div>

---

## 这个改版是什么

FLU 是在 KikoFlu 基础上维护的个人自用版本，保留原项目的跨平台客户端能力，并针对 **Windows 本地音声库** 做了更明确的播放源处理。

V0.4 的重点不是增加花哨功能，而是让下面这件事不再出错：

> **选了「本地源」，就只认本地文件；本地没有的文件，不要假装存在，也不要偷偷跑去读在线文件树或 DL 缓存。**

当前主要面向 Windows x64。Android、iOS、macOS、Linux 的源码结构仍在，但没有作为本版本的发布重点做完整回归。

## V0.4 改版重点

### 1. 本地源与在线源分开

- 作品详情页提供「本地源 / 在线源」切换，默认选中本地源。
- 选择本地源时，文件树直接读取本机 Kikoeru，不再读取在线站点文件树。
- 本地源模式下跳过 `DL` 下载缓存，避免缓存里的旧文件冒充本地文件。
- 本地源只展示本地实际存在的音频；本地没有的 WAV 不会出现在文件树里，也不会被播放。
- 在线站点不可达时，可以继续使用本地库，不需要先登录在线站点。

### 2. 「仅本地」模式

首页顶部可以切换到「仅本地」。开启后完全不请求在线站点，只显示本地 Kikoeru 已索引的作品。

### 3. 更适合本地库的启动流程

- 首次启动提供「本地音声库 / 局域网共享」两个入口，可以先配置，也可以稍后在设置里改。
- 「本地音声库」只读取你指定的目录，不复制、不改名原始文件。
- 「局域网共享」用于同一 Wi-Fi 下的手机 / 平板连接这台电脑的本地库。

### 4. Windows 发布版细节

- 窗口标题：`FLU V0.4`
- 版本号：`0.4.0+400`
- 发布构建使用独立的偏好前缀 `flu.v04.`，不会覆盖旧版本配置。
- 发布包使用便携数据目录，设置、索引和缓存都跟着程序目录走。

## 下载与安装

> 仓库目前先放源码和展示页。Windows 便携包会作为 **Release 附件** 上传；`kikoeru-express.exe`、FFmpeg、FFprobe 等单文件超过 GitHub 普通文件限制，因此不会放进 Git 仓库。

发布后可在仓库的 [Releases](../../releases) 页面下载。

### 便携版使用步骤

1. 下载 `FLU V0.4_预发布.zip`。
2. 解压到普通目录，例如 `D:\FLU V0.4`，不要放在 `Program Files` 等需要管理员权限的位置。
3. 双击 `启动 FLU V0.4.bat`。
4. 首次启动后进入「设置 → 本地音声库」，添加你自己的音声目录。
5. 等待 Kikoeru 完成索引，回到首页刷新。

发布包不包含任何音声、封面或数据库。首次启动是干净的默认状态；服务端默认账号为 `admin`，请首次使用时修改密码。

## 本地源怎么工作

| 场景 | 行为 |
|---|---|
| 选择「本地源」 | 文件树直接读本机 Kikoeru；只显示本地存在的文件 |
| 本地没有该音频 | 不显示、不播放；不会回落到在线文件树 |
| 选择「在线源」 | 使用在线站点提供的文件树和流媒体 |
| 在线站点不可达 | 可继续使用本地库；首页会提示当前是离线/仅本地状态 |
| 本地源 + 已有 DL 缓存 | 跳过 DL 缓存，避免缓存文件被误当成「本地文件」 |

本地源依赖本机 Kikoeru 的索引结果。请先在设置里添加目录并完成扫描，否则本地库会是空的。

## 从源码构建

### 环境

- Flutter `3.44.1+`
- Dart `3.12.1+`
- Visual Studio 2022，安装「使用 C++ 的桌面开发」工作负载
- Windows 10/11 x64

### Windows 发布构建

```powershell
flutter pub get
flutter build windows --release --dart-define=FLU_RELEASE=true
```

产物在：

```text
build\windows\x64\runner\Release\
```

`FLU_RELEASE=true` 会让客户端使用 V0.4 的独立偏好前缀 `flu.v04.`，并生成发布版窗口标题。普通调试构建可以不加这个参数。

> 源码仓库不包含 `kikoeru-express.exe`、FFmpeg、FFprobe、libmpv 等运行时二进制。要得到完整便携包，请从 Release 包中取这些文件，或自行准备对应依赖。

## 目录结构

```text
lib/                 Flutter 客户端源码
assets/              图标、静态资源与本地化资源
windows/             Windows runner 与 CMake 配置
android/ ios/ macos/ linux/
                     其他平台工程（本版本未做完整回归）
test/                测试
scripts/ tool/       构建与维护脚本
third_party/         第三方源码/说明
LICENSE              GPL-3.0
THIRD_PARTY_NOTICES.md
                     第三方组件与许可证说明
RELEASE_NOTES_V0.4.md
                     V0.4 变更记录
```

## 隐私与数据

- 客户端不上传你的本地目录、文件名或播放记录。
- 本地库索引、封面缓存、播放进度和设置保存在程序自己的数据目录中。
- 发布包使用默认配置，不包含维护者的个人路径、个人账号或媒体文件；服务端默认账号为 `admin`，请首次使用时修改密码。
- 在线源功能是否会向对应站点发送请求，取决于你是否使用在线源以及站点自身的隐私策略。

## 第三方组件与许可证

本项目沿用上游 KikoFlu 的 **GPL-3.0** 许可证，详见 [LICENSE](LICENSE)。

发布包和源码涉及的第三方组件包括但不限于：

- [KikoFlu](https://github.com/pa-jesusf/KikoFlu)：本项目的上游，GPL-3.0
- [Kikoeru](https://github.com/Number178/kikoeru-express)：本地音声库服务端，GPL-3.0
- FFmpeg / FFprobe：按其构建配置分发
- libmpv / mpv：按其构建配置分发
- Flutter 及 Dart 依赖：BSD-3-Clause 等，完整清单见 Flutter 的 `NOTICES.Z`

更完整的说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。如果你重新分发本项目的二进制，请同时保留 GPL-3.0 许可证、对应源码获取方式以及第三方许可证文本。

## 已知限制

- 本版本主要验证 Windows x64；其他平台未做完整发布测试。
- 本地源依赖 Kikoeru 索引；目录未扫描完成时，本地库可能为空。
- 局域网共享需要电脑和手机在同一网络，并允许程序通过防火墙。
- 在线源是否可用取决于对应站点；本项目不提供、不托管任何音声内容。

## 致谢

- [KikoFlu](https://github.com/pa-jesusf/KikoFlu) 原作者与贡献者
- [Kikoeru](https://github.com/Number178/kikoeru-express) 项目
- Flutter、FFmpeg、mpv 及所有依赖项目的维护者

## 免责声明

本项目是一个客户端工具，仅用于管理用户自行合法持有的音频文件。仓库和发布包不包含音声、封面、个人账号或数据库。使用者应自行确认所在地区法律、站点条款以及内容版权；因使用本项目产生的任何内容与法律责任由使用者自行承担。

---

<div align="center">

**FLU V0.4** · 先把本地库跑稳，再谈其他。

</div>
