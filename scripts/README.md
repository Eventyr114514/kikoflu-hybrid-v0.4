# scripts（V0.3 发布用）

这两个脚本是给 **别人安装** 时用的，目录结构按 `docs/V0.3-发布规划.md` 里的发布包形态：

```
FLU-V0.3\
├─ FLU.exe
├─ Kikoeru\
│  ├─ kikoeru-express.exe
│  └─ ensure_kikoeru.bat      ← 可选，没有就直接 start kikoeru-express.exe
└─ scripts\windows\
   ├─ install.bat
   └─ start.bat
```

## install.bat
首次运行做四件事：检查客户端/服务端是否齐、检查端口、尝试加防火墙入站规则、打印本机所有局域网地址。
不是管理员也能跑，只是加防火墙那步会提示失败。

## start.bat
按顺序找 `..\..\Kikoeru`、`..\Kikoeru`、`.\Kikoeru`，找到且端口没监听就先把服务拉起来，
再启动 `FLU.exe`。找不到 Kikoeru 也照常启动客户端（只是变成纯在线模式）。

## 为什么用 ASCII
批处理文件在中文 Windows 上按 ANSI 解析，带中文容易乱码或截断命令。
所以两个 bat 的正文全用英文，中文说明放在这个 README 里。

## 和客户端内逻辑的关系
客户端自己也有一份自适应逻辑，不依赖这两个脚本：

- 地址探测：`LocalSourceService._discoverCandidates()` —— 保存地址 → `127.0.0.1` → 枚举本机 IPv4 网卡
- 服务拉起：`LocalSourceService._resolveEnsureScript()` —— 用户配置 → 同级 `Kikoeru\` → 上一级 `Kikoeru\`

脚本只是给「不想先开客户端、想先确认环境」的人一个入口。
