#!/usr/bin/env bash

if [[ -n "${V2RAY_CN_COMMON_LOADED:-}" ]]; then
  return 0
fi
V2RAY_CN_COMMON_LOADED=1

APP_ROOT="${V2RAY_CN_APP_ROOT:-/opt/v2ray-cn}"
STATE_DIR="$APP_ROOT/state"
RELEASES_DIR="$APP_ROOT/releases"
CONFIGS_DIR="$APP_ROOT/configs"
SHARES_DIR="$APP_ROOT/shares"
LOGS_DIR="$APP_ROOT/logs"
DOWNLOADS_DIR="$APP_ROOT/downloads"
GUIDES_DIR="$APP_ROOT/guides"
MANAGER_DIR="$APP_ROOT/manager"
LAUNCHER_DIR="$APP_ROOT/launcher"
SERVICE_NAME='v2ray-cn.service'
SERVICE_FILE="/etc/systemd/system/$SERVICE_NAME"
SERVICE_USER='xray-cn'
ACTIVE_RELEASE_LOG="$STATE_DIR/active-release.log"
ACTIVE_CONFIG_LOG="$STATE_DIR/active-config.log"
ACTIVE_SHARE_LOG="$STATE_DIR/active-share.log"
ACTIVE_MANAGER_LOG="$STATE_DIR/active-manager.log"
REPOSITORY_LOG="$STATE_DIR/repository.log"
LOG_FILE=''
CURRENT_STAGE='启动'
CURRENT_ERROR_CODE='E000'

timestamp_id() {
  printf '%s-%s-%s' "$(date '+%Y%m%d-%H%M%S')" "$$" "${RANDOM:-0}"
}

require_root() {
  if [[ "$(id -u)" -ne 0 ]]; then
    CURRENT_ERROR_CODE='E100'
    ui_error '需要 root 权限。'
    printf '%s\n' '解决方法：在命令前加 sudo，例如：sudo bash install.sh' >&2
    return 1
  fi
}

ensure_managed_dirs() {
  require_root
  mkdir -p \
    "$STATE_DIR" "$RELEASES_DIR" "$CONFIGS_DIR" "$SHARES_DIR" \
    "$LOGS_DIR" "$DOWNLOADS_DIR" "$GUIDES_DIR" "$MANAGER_DIR" "$LAUNCHER_DIR"
  chmod 0755 "$APP_ROOT" "$RELEASES_DIR" "$MANAGER_DIR" "$LAUNCHER_DIR"
  chmod 0750 "$STATE_DIR" "$CONFIGS_DIR" "$SHARES_DIR" "$LOGS_DIR" "$DOWNLOADS_DIR" "$GUIDES_DIR"
}

setup_logging() {
  ensure_managed_dirs
  LOG_FILE="$LOGS_DIR/run-$(timestamp_id).log"
  create_text_file_once "$LOG_FILE" 0640 ''
  exec > >(tee -a "$LOG_FILE") 2>&1
  ui_info "详细日志：$LOG_FILE"
}

create_text_file_once() {
  local path="$1"
  local mode="$2"
  local content="$3"
  if [[ -e "$path" ]]; then
    CURRENT_ERROR_CODE='E090'
    ui_error "拒绝覆盖已存在文件：$path"
    return 1
  fi
  (set -o noclobber; printf '%s' "$content" >"$path")
  chmod "$mode" "$path"
}

append_state() {
  local log_path="$1"
  local value="$2"
  (umask 077; printf '%s\t%s\n' "$(date --iso-8601=seconds)" "$value" >>"$log_path")
}

last_state_value() {
  local log_path="$1"
  if [[ ! -s "$log_path" ]]; then
    return 1
  fi
  tail -n 1 "$log_path" | cut -f 2-
}

previous_state_value() {
  local log_path="$1"
  if [[ ! -s "$log_path" ]]; then
    return 1
  fi
  tail -n 2 "$log_path" | head -n 1 | cut -f 2-
}

set_stage() {
  CURRENT_ERROR_CODE="$1"
  CURRENT_STAGE="$2"
  ui_step "$CURRENT_STAGE"
}

error_suggestion() {
  local code="$1"
  case "$code" in
    E100) printf '%s\n' '请使用 root 登录，或在命令前加 sudo。' ;;
    E110) printf '%s\n' '仅支持使用 systemd 的 Linux；请确认 PID 1 是 systemd。' ;;
    E120) printf '%s\n' '缺少系统组件。重新运行脚本并同意安装依赖，或按屏幕列出的包名手动安装。' ;;
    E130) printf '%s\n' '检查服务器 DNS、默认路由、云厂商出站规则，并确认能访问 api.github.com。' ;;
    E140) printf '%s\n' 'GitHub 请求失败。稍后重试，或设置 HTTPS_PROXY 后重新运行。' ;;
    E150) printf '%s\n' '校验和不一致。不要继续使用该下载文件；检查代理缓存、镜像源或重新下载。' ;;
    E160) printf '%s\n' '当前 CPU 架构没有匹配的 Xray 官方包；请查看 uname -m 输出。' ;;
    E200) printf '%s\n' '端口已被占用。运行 ss -lntup 查看进程，或在自定义安装中更换端口。' ;;
    E210) printf '%s\n' '本机防火墙未放行或云防火墙未配置。同步检查 ufw/firewalld 和云控制台入站规则。' ;;
    E220) printf '%s\n' '域名解析异常。检查 /etc/resolv.conf、DNS 服务和域名 A/AAAA 记录。' ;;
    E230) printf '%s\n' '系统时间偏差会破坏 REALITY/TLS。启用 systemd-timesyncd、chrony 或云厂商时间同步。' ;;
    E300) printf '%s\n' 'Xray 拒绝配置。查看错误上方的字段名，并运行 xray run -test -config <配置文件>。' ;;
    E310) printf '%s\n' "服务启动失败。运行：journalctl -u $SERVICE_NAME -n 100 --no-pager" ;;
    E320) printf '%s\n' '伪装站点 TLS 握手不兼容。优先使用默认 www.apple.com，或换一个支持 TLS 1.3 的稳定站点。' ;;
    E400) printf '%s\n' 'SSH 设置失败。确认公钥以 ssh-ed25519 或 ssh-rsa 开头，并核对目标用户名。' ;;
    E500) printf '%s\n' 'GitHub 仓库格式应为 用户名/仓库名，并确认仓库和分支公开可访问。' ;;
    *) printf '%s\n' '查看本次日志中最早出现的错误；也可运行 install.sh doctor 获取完整诊断。' ;;
  esac
}

on_error() {
  local exit_code="$1"
  local line_no="$2"
  local command_text="$3"
  trap - ERR
  ui_error "阶段失败：$CURRENT_STAGE"
  ui_error "错误编号：$CURRENT_ERROR_CODE；退出码：$exit_code；脚本行：$line_no"
  ui_error "失败命令：$command_text"
  printf '%s\n' '可能的解决方案：' >&2
  error_suggestion "$CURRENT_ERROR_CODE" >&2
  if [[ -n "$LOG_FILE" ]]; then
    printf '完整日志：%s\n' "$LOG_FILE" >&2
  fi
  exit "$exit_code"
}

install_error_trap() {
  trap 'on_error "$?" "$LINENO" "$BASH_COMMAND"' ERR
}

validate_port() {
  local port="$1"
  [[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] && ((port <= 65535))
}

validate_hostname() {
  local value="$1"
  [[ "$value" =~ ^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$ ]]
}

validate_ipv4() {
  local value="$1"
  local first second third fourth
  IFS='.' read -r first second third fourth <<<"$value"
  for octet in "$first" "$second" "$third" "$fourth"; do
    [[ "$octet" =~ ^[0-9]{1,3}$ ]] || return 1
    ((10#$octet <= 255)) || return 1
  done
  [[ "$value" == "$first.$second.$third.$fourth" ]]
}

validate_server_address() {
  validate_ipv4 "$1" || validate_hostname "$1"
}

validate_reality_target() {
  local value="$1"
  local host="${value%:*}"
  local port="${value##*:}"
  [[ "$host" != "$value" ]] && validate_hostname "$host" && validate_port "$port"
}

validate_repo_slug() {
  local value="$1"
  [[ "$value" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]
}

register_manager_snapshot() {
  local source_root="$1"
  local current_manager=''
  current_manager="$(last_state_value "$ACTIVE_MANAGER_LOG" 2>/dev/null || true)"
  if [[ "$source_root" == /opt/v2ray-cn-installer/sources/* ]]; then
    if [[ "$current_manager" != "$source_root/install.sh" ]]; then
      append_state "$ACTIVE_MANAGER_LOG" "$source_root/install.sh"
    fi
    if [[ -n "${V2RAY_CN_REPO:-}" ]]; then
      append_state "$REPOSITORY_LOG" "${V2RAY_CN_REPO}|${V2RAY_CN_REF:-main}"
    fi
    ui_ok "已登记 GitHub 版本化源码：$source_root"
    return 0
  fi
  local snapshot
  local item
  snapshot="$MANAGER_DIR/source-$(timestamp_id)"
  mkdir "$snapshot"
  for item in bootstrap.sh install.sh VERSION lib scripts docs README.md LICENSE config.example.env; do
    if [[ -e "$source_root/$item" ]]; then
      cp -a -- "$source_root/$item" "$snapshot/"
    fi
  done
  append_state "$ACTIVE_MANAGER_LOG" "$snapshot/install.sh"
  if [[ -n "${V2RAY_CN_REPO:-}" ]]; then
    append_state "$REPOSITORY_LOG" "${V2RAY_CN_REPO}|${V2RAY_CN_REF:-main}"
  fi
  ui_ok "管理脚本已保存为版本化副本：$snapshot"
}
