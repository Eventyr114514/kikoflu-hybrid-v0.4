# scripts（FluH V0.5.1 维护脚本）

这些脚本是 Windows 便携包的辅助入口，不是客户端运行所必需。

```text
FluH V0.5.1\
├─ KikoFlu.exe
├─ 启动 FluH V0.5.1.bat
├─ launcher.ps1
├─ Kikoeru\
│  └─ kikoeru-express.exe
└─ scripts\windows\
   ├─ install.bat
   └─ start.bat
```

## install.bat

首次运行检查客户端和 Kikoeru 是否齐全、检查端口 `18891`、尝试添加入站防火墙规则，并打印本机局域网地址。不是管理员也能运行，只是防火墙那一步会提示失败。

## start.bat

按顺序查找 `..\..\Kikoeru`、`..\Kikoeru`、`.\Kikoeru`；找到且端口没有监听时先拉起 Kikoeru，再启动 `KikoFlu.exe`。找不到 Kikoeru 也照常启动客户端，只是变成纯在线模式。

## 为什么用 ASCII

批处理文件在中文 Windows 上按 ANSI 解析，正文带中文容易乱码或截断命令。所以两个 bat 的正文保持英文，说明放在本文件。

## 和客户端内逻辑的关系

客户端自己也有一份自适应逻辑，不依赖这两个脚本。脚本只是给想先确认环境的人一个入口。
