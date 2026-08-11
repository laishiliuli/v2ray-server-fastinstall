#!/usr/bin/env bash

if [[ -n "${V2RAY_CN_SSH_GUIDE_LOADED:-}" ]]; then
  return 0
fi
V2RAY_CN_SSH_GUIDE_LOADED=1

ssh_connection_values() {
  SSH_PUBLIC_IP="$(detect_public_ip)"
  SSH_PORT='22'
  if command -v sshd >/dev/null 2>&1; then
    local detected_port
    detected_port="$(sshd -T 2>/dev/null | awk '$1 == "port" {print $2; exit}' || true)"
    SSH_PORT="${detected_port:-22}"
  fi
  SSH_USER="${SUDO_USER:-root}"
  if [[ "$SSH_USER" == 'root' && "${USER:-root}" != 'root' ]]; then
    SSH_USER="$USER"
  fi
  SSH_FINGERPRINT='未找到 ED25519 主机公钥'
  if [[ -r /etc/ssh/ssh_host_ed25519_key.pub ]]; then
    SSH_FINGERPRINT="$(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub 2>/dev/null || true)"
  fi
}

build_ssh_guide_text() {
  cat <<EOF
可视化 SSH 连接指南
================================================================

服务器连接字段

+----------------------+----------------------------------------+
| 字段                 | 应填写的值                             |
+----------------------+----------------------------------------+
| 会话类型             | SSH                                    |
| 主机 / Host          | $SSH_PUBLIC_IP                         |
| 端口 / Port          | $SSH_PORT                              |
| 用户名 / User        | $SSH_USER                              |
| 认证方式             | 密码，或 ED25519 私钥                  |
+----------------------+----------------------------------------+

服务器主机指纹
$SSH_FINGERPRINT

WindTerm（推荐，免费开源）
1. Windows 打开 https://github.com/kingToolbox/WindTerm/releases
2. 下载 WindTerm Windows x64 压缩包，解压后运行 WindTerm.exe。
3. 点击“会话” -> “新建会话” -> “SSH”。
4. 按上方表格填写 Host、Port、User。
5. 密码登录：选择 Password；密钥登录：认证里选择私钥文件。
6. 第一次连接时，核对弹窗指纹与上方指纹一致，再接受并保存。

Termius（界面最直观）
1. 打开 https://termius.com/download/windows
2. New Host -> Address 填 $SSH_PUBLIC_IP -> Port 填 $SSH_PORT。
3. Username 填 $SSH_USER，在 Password 或 Key 中选择一种认证方式。

MobaXterm（Windows 常用）
1. 打开 https://mobaxterm.mobatek.net/download.html
2. Session -> SSH -> Remote host 填 $SSH_PUBLIC_IP。
3. 勾选 Specify username，填写 $SSH_USER；端口填 $SSH_PORT。
4. Advanced SSH settings 可选择 Use private key。

Windows 本地生成 ED25519 密钥（PowerShell）
ssh-keygen -t ed25519 -a 64 -f \"\$env:USERPROFILE\\.ssh\\my_server_ed25519\"

生成后：
- 私钥 my_server_ed25519 只保存在本地，绝对不要发给别人。
- 公钥 my_server_ed25519.pub 可以通过本脚本菜单追加到服务器。
- 可先执行 ssh-keygen -lf 公钥文件 核对公钥指纹。

命令行复核连接
ssh -p $SSH_PORT $SSH_USER@$SSH_PUBLIC_IP
================================================================
EOF
}

write_ssh_guide() {
  require_root
  ensure_managed_dirs
  ssh_connection_values
  local guide_path
  local guide_text
  guide_path="$GUIDES_DIR/ssh-guide-$(timestamp_id).txt"
  guide_text="$(build_ssh_guide_text)"
  create_text_file_once "$guide_path" 0640 "$guide_text
"
  printf '%s\n' "$guide_text"
  ui_ok "指南已保存：$guide_path"
}

append_authorized_key() {
  require_root
  local target_user="$1"
  local public_key="$2"
  local passwd_line
  local home_dir
  local ssh_dir
  local authorized_keys
  local key_check
  local target_group
  passwd_line="$(getent passwd "$target_user" || true)"
  if [[ -z "$passwd_line" ]]; then
    CURRENT_ERROR_CODE='E400'
    ui_error "用户不存在：$target_user"
    return 1
  fi
  home_dir="$(printf '%s' "$passwd_line" | cut -d: -f6)"
  ssh_dir="$home_dir/.ssh"
  authorized_keys="$ssh_dir/authorized_keys"
  target_group="$(id -gn "$target_user")"
  if [[ ! -d "$home_dir" ]]; then
    CURRENT_ERROR_CODE='E400'
    ui_error "用户主目录不存在或不是目录：$home_dir"
    return 1
  fi
  if [[ -L "$ssh_dir" || -L "$authorized_keys" ]]; then
    CURRENT_ERROR_CODE='E400'
    ui_error '检测到 .ssh 或 authorized_keys 是符号链接，为避免写入错误位置已停止。'
    return 1
  fi
  if ! command -v ssh-keygen >/dev/null 2>&1; then
    CURRENT_ERROR_CODE='E120'
    ui_error '服务器缺少 ssh-keygen，无法校验公钥。请先安装 openssh-client。'
    return 1
  fi
  if [[ "$public_key" != ssh-ed25519\ * && "$public_key" != ssh-rsa\ * && "$public_key" != ecdsa-*\ * ]]; then
    CURRENT_ERROR_CODE='E400'
    ui_error '公钥格式不正确，应以 ssh-ed25519、ssh-rsa 或 ecdsa- 开头。'
    return 1
  fi
  mkdir -p "$ssh_dir"
  chmod 0700 "$ssh_dir"
  if [[ ! -e "$authorized_keys" ]]; then
    create_text_file_once "$authorized_keys" 0600 ''
  fi
  key_check="$STATE_DIR/ssh-key-check-$(timestamp_id).pub"
  create_text_file_once "$key_check" 0600 "$public_key
"
  ssh-keygen -lf "$key_check"
  if grep -Fqx "$public_key" "$authorized_keys"; then
    ui_ok '该公钥已经存在，无需重复追加。'
  else
    if [[ -s "$authorized_keys" ]]; then
      printf '\n%s\n' "$public_key" >>"$authorized_keys"
    else
      printf '%s\n' "$public_key" >>"$authorized_keys"
    fi
    ui_ok "公钥已追加到：$authorized_keys"
  fi
  chown "$target_user:$target_group" "$ssh_dir" "$authorized_keys"
  chmod 0600 "$authorized_keys"
}

ssh_guide_menu() {
  write_ssh_guide
  printf '%s\n' \
    '1. 只查看并保存连接指南' \
    '2. 追加一个本地电脑生成的 SSH 公钥' \
    'x. 跳过并返回'
  ask_menu '请选择 [1/2/x]：' '1 2 x'
  case "$UI_ANSWER" in
    1|x) return 0 ;;
    2)
      ask_value '要允许登录的 Linux 用户名' "${SUDO_USER:-root}" 0
      local target_user="$UI_ANSWER"
      ask_value '粘贴一整行 SSH 公钥' '' 0
      append_authorized_key "$target_user" "$UI_ANSWER"
      ;;
  esac
}
