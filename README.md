<p align="center">
  <img src="assets/icons/app_icon_opaque.png" alt="KikoFlu Hybrid V0.4" width="120" height="120">
</p>

# KikoFlu Hybrid V0.4

**FluH V0.4 · Windows 本地音声库客户端**

**asmr.one 在线 · Kikoeru 本地建库 · 局域网共享**

基于 [@pa-jesusf](https://github.com/pa-jesusf) 的 [KikoFlu](https://github.com/pa-jesusf/KikoFlu) 二次开发。  
非官方改版，不代表上游项目。
本人知识储备有限，99%都是用deepseek帮忙做的，随缘更新

![status](https://img.shields.io/badge/status-V0.4-2ea44f)
![platform](https://img.shields.io/badge/platform-Windows%20x64-0078d4)
![license](https://img.shields.io/badge/license-GPL--3.0-blue)

---

## 它是什么

**KikoFlu Hybrid V0.4**（简称 **FluH V0.4**）是一个 Windows 音声客户端：既能连接 **asmr.one（常说的 one 站）** 浏览和播放作品，也能把电脑上的音声文件夹建成自己的本地库。名字里的“Hybrid”指在线与本地两种用法可以在同一个客户端里并存。

原版 KikoFlu 已经支持 asmr.one 和自建 Kikoeru 服务器。本改版保留这些能力，并补上了原版没有的一套本地使用方式：

- 不用先折腾服务器，Windows 便携包内置 Kikoeru，添加目录就能建库；
- 每部作品可以自己选“播放本地文件”还是“播放 asmr.one 的在线音频”；
- 可以只看本地库，不访问 asmr.one；
- 可以把本地库开放给同一 Wi-Fi 下的手机 / 平板。

## 三个主要功能

### 1. asmr.one 在线浏览与播放

连接 **asmr.one（one 站）** 后，可以浏览作品、查看详情并播放。在线播放直接使用 asmr.one 的音频，不需要先准备本地文件。

这部分是原版已有的能力，本改版保留并整合进了本地库的使用流程。

### 2. Kikoeru 本地建库

在设置里添加电脑上的音声文件夹，Kikoeru 会扫描并建立本地库。

用户能得到的实际效果：

- 本地已有的作品会出现在库里，并带有「本地」标识；
- 打开作品后，只列出电脑上真实存在的音频文件；
- 列表里出现的本地文件都能直接播放；
- 本地没有的音频不会出现在本地列表里，避免选了本地却看到并不存在的文件；
- 支持添加多个目录，不复制、不改名原始文件。

### 3. 局域网共享

在设置里打开「局域网共享」，同一 Wi-Fi 下的手机 / 平板就可以连接这台电脑的本地库。

实际效果：

- 手机 / 平板可以浏览电脑上的本地作品并播放；
- 不需要把音频文件拷贝到手机；
- 设置页会显示本机地址、服务是否正常、登录账号；
- 默认账号是 `admin`，默认密码也是 `admin`，首次使用请修改密码；
- 需要电脑和手机在同一网络，并允许程序通过防火墙。

## 相对原版，新增了什么

> 本改版没有重写播放器、字幕、下载、搜索和翻译。下面只列原版没有、或者本改版做成不同使用方式的部分。

| 功能 | 原版 KikoFlu | KikoFlu Hybrid V0.4 |
|---|---|---|
| asmr.one 在线浏览 / 播放 | 支持 | 保留 |
| 连接自建 Kikoeru | 支持，需要自己准备服务器并填写地址 | Windows 便携包内置 Kikoeru，添加目录即可建库 |
| 每部作品选择本地 / 在线播放 | 没有逐作品的本地 / 在线切换 | 新增，默认优先播放本地文件 |
| 只看本地库 | 没有「仅本地」模式 | 首页新增「仅本地」，开启后不访问 asmr.one |
| 局域网共享 | 需要自行部署和配置 Kikoeru 服务 | 设置页直接开关，并显示地址、服务状态和登录账号 |
| 首次启动 | 需要手动登录或填写服务器地址 | 首次启动提供「本地音声库 / 局域网共享」入口 |
| Windows 版本 | 通用客户端 | 独立标题、独立配置目录、带 Kikoeru 的便携包 |

### 本改版最直接的四个变化

#### 每部作品都能选“本地”还是“在线”

打开作品详情页，可以切换本地播放和 asmr.one 在线播放。

- 选本地：播放电脑上的文件，适合已经下载或整理好的作品；
- 选在线：播放 asmr.one 的音频，适合本地没有的作品；
- 默认选本地，但不会因为本地没有文件就偷偷改成在线；
- 本地列表里只出现电脑上真实存在的文件。

#### 「仅本地」就是一个开关

首页打开「仅本地」后：

- 只显示本地库里的作品；
- 不访问 asmr.one；
- 适合没网、网络不稳定，或者只想听自己库里的内容时使用。

#### 本地库不用先搭服务器

Windows 便携包已经带好 Kikoeru。

使用顺序只有三步：

1. 打开「设置 → 本地音声库」；
2. 添加你的音声文件夹；
3. 等扫描完成，回首页刷新。

不需要额外安装 Node.js，也不需要手工启动一个服务端。

#### 局域网共享不用改配置文件

在「设置 → 局域网共享」打开开关，手机 / 平板连接页面上显示的地址即可。

适合这些场景：

- 躺在床上用手机听电脑里的音声；
- 平板当播放器，电脑只负责存文件；
- 不想把几十 GB 的音频复制到移动设备。

## 原版已经有的功能

这些能力来自 KikoFlu，本改版没有重做，简单列一下方便了解：

- asmr.one 在线浏览、搜索、播放；
- 连接自建 Kikoeru 服务器；
- 整部作品下载、选择性下载、离线播放；
- 字幕加载、编辑、调轴、翻译；
- 悬浮字幕、后台播放、倍速、循环、随机播放；
- 多账户、标签、评分、推荐、主题与界面定制；
- Android、iOS、Windows、macOS、Linux 多平台工程。

## 下载与安装

> 仓库目前先放源码和展示页。Windows 便携包会作为 **Release 附件**上传；`kikoeru-express.exe`、FFmpeg、FFprobe 等单文件超过 GitHub 普通文件限制，因此不会放进 Git 仓库。

发布后可在仓库的 [Releases](../../releases) 页面下载。

### 便携版使用步骤

1. 下载 Release 中的 Windows 便携包。
2. 解压到普通目录，例如 `D:\FluH V0.4`，不要放在 `Program Files` 等需要管理员权限的位置。
3. 双击包内的启动脚本。
4. 首次启动后进入「设置 → 本地音声库」，添加你自己的音声目录。
5. 等待 Kikoeru 完成索引，回到首页刷新。

发布包不包含任何音声、作品封面文件、个人账号或数据库。首次启动是干净的默认状态；服务端默认账号为 `admin`，默认密码也是 `admin`，请首次使用时修改密码。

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
- 本地库索引、封面缓存和播放记录优先保存在程序目录的 `data\`；界面偏好可能保存在 Windows 用户目录（`%APPDATA%\com.meteor\KikoFlu`）。
- 发布包使用默认配置，不包含维护者的个人路径、个人账号或媒体文件；服务端默认账号为 `admin`，默认密码也是 `admin`，请首次使用时修改密码。
- 使用 asmr.one 在线功能时，请求会发送到 asmr.one；是否使用在线功能由你决定。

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
- 本地库需要先完成目录扫描；扫描未完成时，库里可能没有作品。
- 局域网共享需要电脑和手机在同一网络，并允许程序通过防火墙。
- asmr.one 是否可用取决于对应站点；本项目不提供、不托管任何音声内容。

## 致谢

- [@pa-jesusf](https://github.com/pa-jesusf) 与 [KikoFlu](https://github.com/pa-jesusf/KikoFlu) 的原作者、贡献者
- [Kikoeru](https://github.com/Number178/kikoeru-express) 项目
- Flutter、FFmpeg、mpv 及所有依赖项目的维护者

## 免责声明

本项目是一个客户端工具，仅用于管理用户自行合法持有的音频文件。仓库和发布包不包含音声、作品封面文件、个人账号或数据库。使用者应自行确认所在地区法律、站点条款以及内容版权；因使用本项目产生的任何内容与法律责任由使用者自行承担。

---

<div align="center">

**KikoFlu Hybrid V0.4** · 本地库、asmr.one、局域网，三种用法都在一个客户端里。

</div>
