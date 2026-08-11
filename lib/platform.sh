#!/usr/bin/env bash

if [[ -n "${V2RAY_CN_PLATFORM_LOADED:-}" ]]; then
  return 0
fi
V2RAY_CN_PLATFORM_LOADED=1

OS_ID='unknown'
OS_NAME='unknown'
PACKAGE_MANAGER=''
XRAY_ARCH=''

detect_platform() {
  set_stage 'E110' '识别 Linux 系统与 CPU 架构'
  if [[ ! -r /etc/os-release ]] || ! command -v systemctl >/dev/null 2>&1; then
    ui_error '未检测到可用的 systemd Linux 环境。'
    return 1
  fi
  # shellcheck disable=SC1091
  source /etc/os-release
  OS_ID="${ID:-unknown}"
  OS_NAME="${PRETTY_NAME:-$OS_ID}"
  case "$(uname -m)" in
    x86_64|amd64) XRAY_ARCH='64' ;;
    aarch64|arm64) XRAY_ARCH='arm64-v8a' ;;
    armv7l|armv7) XRAY_ARCH='arm32-v7a' ;;
    s390x) XRAY_ARCH='s390x' ;;
    *)
      CURRENT_ERROR_CODE='E160'
      ui_error "不支持的 CPU 架构：$(uname -m)"
      return 1
      ;;
  esac
  if command -v apt-get >/dev/null 2>&1; then
    PACKAGE_MANAGER='apt'
  elif command -v dnf >/dev/null 2>&1; then
    PACKAGE_MANAGER='dnf'
  elif command -v yum >/dev/null 2>&1; then
    PACKAGE_MANAGER='yum'
  elif command -v pacman >/dev/null 2>&1; then
    PACKAGE_MANAGER='pacman'
  else
    CURRENT_ERROR_CODE='E120'
    ui_error '没有找到 apt、dnf、yum 或 pacman。'
    return 1
  fi
  ui_ok "系统：$OS_NAME；架构：$(uname -m)；Xray 包：$XRAY_ARCH"
}

missing_commands() {
  local command_name
  local missing=()
  for command_name in curl unzip openssl python3 sha256sum tar systemctl ss ip getent; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
      missing+=("$command_name")
    fi
  done
  printf '%s\n' "${missing[*]:-}"
}

install_dependencies() {
  local missing
  missing="$(missing_commands)"
  if [[ -z "$missing" ]]; then
    ui_ok '系统依赖完整。'
    return 0
  fi
  set_stage 'E120' '安装缺少的系统依赖'
  ui_warn "缺少命令：$missing"
  if ! ask_confirm '是否自动安装这些依赖？' 'y'; then
    ui_error '依赖不完整，无法继续自动部署。'
    return 1
  fi
  case "$PACKAGE_MANAGER" in
    apt)
      ui_info '将安装：curl unzip openssl python3 ca-certificates iproute2'
      apt-get update
      apt-get install -y --no-install-recommends curl unzip openssl python3 ca-certificates iproute2
      ;;
    dnf)
      ui_info '将安装：curl unzip openssl python3 ca-certificates iproute'
      dnf install -y curl unzip openssl python3 ca-certificates iproute
      ;;
    yum)
      ui_info '将安装：curl unzip openssl python3 ca-certificates iproute'
      yum install -y curl unzip openssl python3 ca-certificates iproute
      ;;
    pacman)
      ui_info '将安装：curl unzip openssl python ca-certificates iproute2'
      pacman -S --needed --noconfirm curl unzip openssl python ca-certificates iproute2
      ;;
  esac
  missing="$(missing_commands)"
  if [[ -n "$missing" ]]; then
    ui_error "安装后仍缺少：$missing"
    return 1
  fi
}

check_network() {
  set_stage 'E130' '检查 DNS、GitHub 和公网出口'
  getent ahosts api.github.com >/dev/null
  curl -fsSIL --connect-timeout 8 --max-time 20 https://api.github.com/ >/dev/null
  ui_ok 'DNS 与 GitHub 出站访问正常。'
}

detect_public_ip() {
  local ip=''
  ip="$(curl -4fsS --connect-timeout 5 --max-time 10 https://api.ipify.org 2>/dev/null || true)"
  if ! validate_ipv4 "$ip"; then
    ip="$(curl -4fsS --connect-timeout 5 --max-time 10 https://ifconfig.me/ip 2>/dev/null || true)"
  fi
  if ! validate_ipv4 "$ip"; then
    CURRENT_ERROR_CODE='E130'
    ui_error '无法自动识别公网 IPv4。'
    return 1
  fi
  printf '%s' "$ip"
}

port_is_available() {
  local port="$1"
  local listener
  listener="$(ss -H -lntp "sport = :$port" 2>/dev/null || true)"
  if [[ -z "$listener" ]]; then
    return 0
  fi
  if systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null && [[ "$listener" == *'xray'* ]]; then
    return 0
  fi
  ui_warn "端口 $port 当前监听信息：$listener"
  return 1
}

open_firewall_port() {
  local port="$1"
  set_stage 'E210' "放行服务器 TCP 端口 $port"
  if command -v ufw >/dev/null 2>&1 && ufw status | grep -q '^Status: active'; then
    ufw allow "$port/tcp"
    ui_ok "ufw 已放行 $port/tcp。"
  elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --permanent --add-port="$port/tcp"
    firewall-cmd --reload
    ui_ok "firewalld 已放行 $port/tcp。"
  else
    ui_warn '未检测到启用中的 ufw/firewalld，本机防火墙未自动修改。'
  fi
  ui_warn "还必须在 Vultr、AWS、阿里云等云控制台放行 TCP $port；云防火墙无法由本脚本代替操作。"
}

check_clock() {
  set_stage 'E230' '检查系统时间同步'
  if command -v timedatectl >/dev/null 2>&1; then
    local synced
    synced="$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)"
    if [[ "$synced" != 'yes' ]]; then
      ui_warn '系统尚未报告 NTP 同步。REALITY 对时间敏感，请尽快启用时间同步。'
    else
      ui_ok '系统时间已同步。'
    fi
  fi
}
