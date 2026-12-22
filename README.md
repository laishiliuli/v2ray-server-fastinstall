# V2Ray 中文一键部署器

面向 Debian、Ubuntu、Rocky Linux、AlmaLinux、CentOS、Arch Linux 等使用 `systemd` 的 Linux 服务器。脚本提供全中文菜单，按数字选择，`y` 表示确认，`n` 表示拒绝，`x` 表示跳过或返回。

默认推荐部署 `VLESS + REALITY + TCP`：不需要域名，不需要自己申请 TLS 证书。另提供 `VMess + WebSocket` 兼容模式，但 VMess 已属于旧方案，不建议作为长期主节点。

## 它会自动完成什么

1. 检查 root、Linux、CPU 架构、systemd、DNS、GitHub、系统时间和依赖。
2. 从 `XTLS/Xray-core` 官方 GitHub Release 下载匹配架构的 Xray。
3. 下载官方 `.dgst`，逐字节验证 ZIP 的 SHA-256。
4. 自动生成 UUID、X25519 私钥/公钥和 Short ID。
5. 使用 Python 标准库生成合法 JSON，拒绝字符串拼接式 JSON。
6. 运行 `xray run -test`，通过后才切换 systemd。
7. 建立专用低权限用户 `xray-cn`，服务仅获得绑定低端口所需能力。
8. 检查 `ufw` 或 `firewalld`，给出云防火墙端口提示。
9. 输出可直接导入 v2rayN 的 `vless://` 或 `vmess://` 链接。
10. 新核心、新配置和新脚本全部写入独立版本目录；失败时自动追加回旧版本，不永久删除现场。

## 从 GitHub 一行启动

当前仓库的中文交互安装入口：

```bash
curl -fsSL https://raw.githubusercontent.com/laishiliuli/v2ray-server-fastinstall/main/bootstrap.sh | sudo bash
```

这条命令会：

- 下载最新仓库到 `/opt/v2ray-cn-installer/sources/<时间版本>/`；
- 检查压缩包路径越界、符号链接和 `install.sh` 语法；
- 登记新的管理脚本版本；
- 打开中文菜单。

完全无人值守部署默认 VLESS + REALITY：

```bash
curl -fsSL https://raw.githubusercontent.com/laishiliuli/v2ray-server-fastinstall/main/bootstrap.sh | sudo bash -s -- install --protocol vless-reality --yes
```

安全要求较高时，先在浏览器打开 `bootstrap.sh` 审查内容，再运行上面的命令。

## 从已克隆的仓库启动

```bash
git clone https://github.com/laishiliuli/v2ray-server-fastinstall.git
cd v2ray-server-fastinstall
sudo bash install.sh
```

## 中文主菜单

```text
1. 一键部署 VLESS + REALITY（推荐，无需域名）
2. 自定义部署 VLESS + REALITY
3. 部署 VMess + WebSocket（兼容模式）
4. 查看当前服务、配置和分享链接
5. 更新 Xray 核心（保留旧版本）
6. 一键诊断并给出中文解决方案
7. 可视化 SSH 连接与密钥配置向导
8. 回到某个历史配置（不删除新配置）
9. 从 GitHub 拉取并切换到最新脚本
x. 退出
```

## 命令模式

```bash
# 交互菜单
sudo bash install.sh

# 默认 VLESS + REALITY
sudo bash install.sh install --protocol vless-reality --yes

# 自定义端口、SNI 和公网地址
sudo bash install.sh install \
  --protocol vless-reality \
  --port 443 \
  --server-name www.apple.com \
  --target www.apple.com:443 \
  --address 203.0.113.10 \
  --remark My-Reality \
  --yes

# VMess + WebSocket 兼容模式
sudo bash install.sh install --protocol vmess-ws --port 8080 --ws-path /ray --yes

# 稳定 JSON 诊断输出
sudo bash install.sh doctor --json

# 状态、更新、SSH 引导和回滚
sudo bash install.sh status
sudo bash install.sh update --yes
sudo bash install.sh ssh-guide
sudo bash install.sh rollback
```

`doctor --json` 输出固定结构：

```json
{
  "ok": true,
  "app_root": "/opt/v2ray-cn",
  "checks": [
    {
      "id": "service",
      "status": "ok",
      "message": "服务状态：active",
      "solution": ""
    }
  ]
}
```

错误时退出码非零；JSON 中不会输出 UUID、私钥、分享链接或其他凭据。

## 在 v2rayN 中导入

1. 安装结束后复制脚本输出的整行 `vless://...` 或 `vmess://...`。
2. 打开 v2rayN，按 `Ctrl+V`。
3. 核对服务器 IP、端口、`reality`、SNI、公钥、Short ID 和 Flow。
4. 先测试真实延迟；不要一开始就启用 TUN。
5. 通过 SOCKS 或系统代理访问 `https://api.ipify.org`，结果应为服务器公网 IP。

## 云防火墙仍需人工确认

Linux 内的 `ufw` 或 `firewalld` 与云厂商防火墙是两层。脚本可以处理本机防火墙，但不能代替操作 Vultr、AWS、阿里云、腾讯云控制台。默认 VLESS 需要：

```text
协议：TCP
端口：443
来源：0.0.0.0/0 和 ::/0，或你自己的固定出口地址
```

SSH 的 TCP 22 也必须保留，否则会把自己锁在服务器外。

## 文件与回滚模型

```text
/opt/v2ray-cn/
├── configs/        每次部署生成一份新 JSON
├── releases/       每个 Xray 版本独立保存
├── shares/         每次部署的分享链接
├── manager/        本地运行时的脚本快照
├── state/          追加式当前版本记录
├── downloads/      官方核心下载与摘要校验现场
├── guides/         SSH 连接指南
├── logs/           每次运行和 TLS 探测日志
└── launcher/       稳定 systemd 启动入口
```

“更新”和“回滚”只在状态记录末尾追加目标版本；脚本不提供卸载或永久清理功能。

## 文档

- [SSH 可视化连接指南](docs/SSH可视化连接指南.md)
- [故障排查与错误编号](docs/故障排查.md)
- [设计、安全和版本化说明](docs/设计与安全.md)

## 开发与测试

```bash
bash tests/run.sh
```

测试包括 Bash/Python 语法、VLESS/VMess 配置、分享链接、X25519 字段、SHA-256 以及危险删除/覆盖命令扫描。GitHub Actions 还会运行 ShellCheck。

## 许可

[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) © laishiliuli

本项目自有脚本与文档采用 MITNC-1.0（source-available，非 OSI 认可的开源许可）；Anthropic, PBC 及其关联方不获任何授权。上游 Xray-core 与系统组件等第三方软件仍遵循各自许可。
