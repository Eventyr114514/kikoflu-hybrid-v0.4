# KikoFlu Hybrid V0.4 变更记录

- 项目名：KikoFlu Hybrid V0.4
- 应用内简称：FluH V0.4
- 版本：`0.4.0`
- 日期：2026-12-06
- 平台重点：Windows x64

## 新增

- 每部作品可以在本地播放和 asmr.one 在线播放之间切换，默认优先使用本地文件。
- 首页新增「仅本地」模式：只显示本地库，不访问 asmr.one。
- 新增 Kikoeru 本地音声库：添加目录后扫描建库，作品显示「本地」标识。
- 本地作品只列出电脑上真实存在的音频文件；本地没有的文件不会出现在列表里。
- 新增局域网共享：同一 Wi-Fi 下的手机 / 平板可以播放电脑上的本地库。
- 首次启动提供「本地音声库 / 局域网共享」入口，可直接开始配置。

## 本地库

- 支持多个本地音声目录。
- 读取目录但不复制、不改名原始文件。
- 本地库为空时给出明确提示，不会把空目录当成在线内容。
- 本地作品可直接播放，不需要先下载到客户端缓存。

## 局域网

- 局域网共享开关位于设置根层。
- 「关于局域网」页可查看本机地址、服务状态和登录账号。
- 默认账号为 `admin`，默认密码也是 `admin`，首次使用请修改密码。
- 手机 / 平板与电脑处于同一 Wi-Fi 时可连接本地库。

## Windows

- 使用独立配置目录，不覆盖旧版本设置。
- 发布包使用便携数据目录，本地库索引、缓存和大部分设置随程序目录保存；界面偏好可能落在 Windows 用户目录。
- 发布包不包含个人账号、个人路径、音声、封面或数据库。

## 构建

```powershell
flutter pub get
flutter build windows --release --dart-define=FLU_RELEASE=true
```

产物目录：`build\windows\x64\runner\Release\`。

## 发布说明

- Windows 便携包作为 Release 附件分发，不进入 Git 仓库。
- 源码仓库不包含 Kikoeru、FFmpeg、FFprobe、libmpv 等运行时二进制。
- 第三方组件与许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
