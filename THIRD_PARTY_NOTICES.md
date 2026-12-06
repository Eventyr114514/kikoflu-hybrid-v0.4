# 第三方组件与许可证说明

KikoFlu Hybrid V0.4 是 [KikoFlu](https://github.com/pa-jesusf/KikoFlu) 的非官方修改版，按 **GNU General Public License v3.0** 分发。完整的项目许可证见仓库根目录的 [LICENSE](LICENSE)。

本说明用于列出主要第三方组件及其许可证归属。它不是法律意见；具体权利义务以各项目随附的许可证原文为准。

## 主要第三方项目

| 组件 | 用途 | 许可证 | 源码 / 许可证 |
|---|---|---|---|
| KikoFlu | 本项目的上游 Flutter 客户端 | GPL-3.0 | https://github.com/pa-jesusf/KikoFlu |
| Kikoeru (kikoeru-express) | 本地音声库服务端 | GPL-3.0 | https://github.com/Number178/kikoeru-express |
| FFmpeg / FFprobe | 音频转码与媒体探测 | 按其构建配置分发（通常为 LGPL，启用 `--enable-version3` 时为 LGPL-3.0-or-later） | https://ffmpeg.org/legal.html |
| libmpv / mpv | 媒体播放内核 | 按其构建配置分发（LGPL-2.1-or-later 或 GPL，取决于编译选项） | https://github.com/mpv-player/mpv |
| Flutter | 跨平台 UI 框架 | BSD-3-Clause | https://github.com/flutter/flutter |
| Dart / pub 依赖 | 客户端依赖库 | 各包自带许可证 | 见 Flutter 生成的 `NOTICES.Z` |

## 发布包内的许可证文件

- Flutter 及其 Dart 依赖的完整许可证清单通常位于发布包的 `data/flutter_assets/NOTICES.Z`。
- Kikoeru、FFmpeg、libmpv 等运行时组件来自各自的构建产物，重新分发时应保留其对应的许可证文本与源码获取方式。
- 本仓库源码不包含上述运行时的二进制文件，也不包含任何音声、封面、数据库或账号数据。

## GPL-3.0 源码获取

如果你从本仓库获取了修改版客户端，对应源码即为本仓库的源代码。若你重新分发本项目的二进制，请同时提供：

1. 本仓库的源码地址或完整源码；
2. GPL-3.0 许可证文本；
3. 上游 KikoFlu 的版权与许可证声明；
4. 其他第三方组件的许可证文本与源码链接。

## 版权归属

- KikoFlu 的原始版权归其作者与贡献者所有。
- Kikoeru、FFmpeg、mpv、Flutter 等项目的版权归各自作者与贡献者所有。
- 本改版中新增或修改的部分，按 GPL-3.0 与上游项目保持一致的方式分发。

如发现遗漏的第三方组件，请在本仓库的 Issues 中指出，维护者会补充。
