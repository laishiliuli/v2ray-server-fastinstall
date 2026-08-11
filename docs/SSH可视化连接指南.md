# SSH 可视化连接指南

部署脚本运行在 Linux 服务器上，无法替你在本地 Windows 自动点击安装软件，但它会通过菜单 `7` 自动读取服务器 IP、SSH 端口、登录用户和主机指纹，并生成可以照抄的可视化字段表。

## 整体流程

```mermaid
flowchart LR
    A[Windows 安装 WindTerm] --> B[新建 SSH 会话]
    B --> C[填写服务器 IP 端口和用户名]
    C --> D{认证方式}
    D -->|密码| E[输入服务器密码]
    D -->|推荐| F[选择本地 ED25519 私钥]
    E --> G[核对服务器主机指纹]
    F --> G
    G --> H[打开可视化终端]
```

## WindTerm 字段图

```text
┌──────────────────── 新建 SSH 会话 ────────────────────┐
│ 名称 Name       Vultr-V2Ray                           │
│ 主机 Host       服务器公网 IP                         │
│ 端口 Port       22（以脚本输出为准）                  │
│ 用户 User       root 或脚本输出的用户                 │
│ 认证             Password / Public Key                │
│ 私钥文件         C:\Users\你的用户名\.ssh\...        │
│                                                        │
│                 [测试连接]          [连接]             │
└────────────────────────────────────────────────────────┘
```

1. 从 [WindTerm Releases](https://github.com/kingToolbox/WindTerm/releases) 下载 Windows x64 版本。
2. 解压后运行 `WindTerm.exe`。
3. “会话” -> “新建会话” -> “SSH”。
4. 按脚本菜单 `7` 输出的字段填写。
5. 第一次连接弹出主机指纹时，必须和脚本输出的 `SHA256:...` 一致。

## 本地生成 ED25519 密钥

Windows PowerShell：

```powershell
ssh-keygen -t ed25519 -a 64 -f "$env:USERPROFILE\.ssh\my_server_ed25519"
ssh-keygen -lf "$env:USERPROFILE\.ssh\my_server_ed25519.pub"
```

会得到：

- `my_server_ed25519`：私钥，只保存在本地；
- `my_server_ed25519.pub`：公钥，可以粘贴到服务器菜单 `7 -> 2`；
- 公钥指纹：用于确认粘贴的是预期密钥。

脚本会先用 `ssh-keygen -lf` 校验公钥，再以追加方式写入 `authorized_keys`。已存在的公钥不会重复追加。

## Termius

1. 安装 [Termius for Windows](https://termius.com/download/windows)。
2. `New Host` -> `Address` 填服务器 IP。
3. `Port` 填 SSH 端口，`Username` 填登录用户。
4. 在 `Password` 或 `Key` 中配置一种认证方式。

## MobaXterm

1. 安装 [MobaXterm](https://mobaxterm.mobatek.net/download.html)。
2. `Session` -> `SSH` -> `Remote host` 填服务器 IP。
3. 勾选 `Specify username`。
4. `Advanced SSH settings` -> `Use private key` 选择私钥。

## 常见错误

| 现象 | 原因 | 处理方式 |
|---|---|---|
| `Connection timed out` | TCP 22 未到服务器 | 检查云防火墙和 Linux 防火墙 |
| `Connection refused` | SSH 服务未监听该端口 | 服务器控制台运行 `ss -lntp` 和 `systemctl status sshd` |
| `Permission denied` | 用户名、密码或密钥不匹配 | 核对用户、公钥指纹和 `authorized_keys` 权限 |
| 主机指纹变化 | 服务器重装或可能被劫持 | 不要盲目接受，先从云控制台核对指纹 |
