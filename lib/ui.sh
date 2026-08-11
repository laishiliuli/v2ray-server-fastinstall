#!/usr/bin/env bash

if [[ -n "${V2RAY_CN_UI_LOADED:-}" ]]; then
  return 0
fi
V2RAY_CN_UI_LOADED=1

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  C_RESET='\033[0m'
  C_BOLD='\033[1m'
  C_BLUE='\033[34m'
  C_GREEN='\033[32m'
  C_YELLOW='\033[33m'
  C_RED='\033[31m'
  C_CYAN='\033[36m'
else
  C_RESET=''
  C_BOLD=''
  C_BLUE=''
  C_GREEN=''
  C_YELLOW=''
  C_RED=''
  C_CYAN=''
fi

UI_ANSWER=''

ui_line() {
  printf '%b\n' "${C_BLUE}----------------------------------------------------------------${C_RESET}"
}

ui_title() {
  printf '\n%b\n' "${C_BOLD}${C_CYAN}$1${C_RESET}"
  ui_line
}

ui_info() {
  printf '%b\n' "${C_BLUE}[信息]${C_RESET} $*"
}

ui_ok() {
  printf '%b\n' "${C_GREEN}[完成]${C_RESET} $*"
}

ui_warn() {
  printf '%b\n' "${C_YELLOW}[提醒]${C_RESET} $*"
}

ui_error() {
  printf '%b\n' "${C_RED}[错误]${C_RESET} $*" >&2
}

ui_step() {
  printf '%b\n' "${C_CYAN}[步骤]${C_RESET} $*"
}

ui_key_help() {
  printf '%s\n' '输入数字选择；y=确认；n=拒绝；x=跳过或返回。'
}

read_tty() {
  local prompt="$1"
  if [[ -r /dev/tty ]]; then
    IFS= read -r -p "$prompt" UI_ANSWER </dev/tty
  else
    IFS= read -r -p "$prompt" UI_ANSWER
  fi
}

ask_menu() {
  local prompt="$1"
  local allowed="$2"
  while true; do
    read_tty "$prompt"
    UI_ANSWER="${UI_ANSWER,,}"
    if [[ " $allowed " == *" $UI_ANSWER "* ]]; then
      return 0
    fi
    ui_warn "输入无效，可选值：$allowed"
  done
}

ask_confirm() {
  local prompt="$1"
  local default_answer="${2:-n}"
  if [[ "${ASSUME_YES:-0}" == '1' ]]; then
    UI_ANSWER='y'
    ui_info "$prompt y（已启用自动确认）"
    return 0
  fi
  while true; do
    read_tty "$prompt [y/n/x，默认 ${default_answer}]："
    UI_ANSWER="${UI_ANSWER,,}"
    UI_ANSWER="${UI_ANSWER:-$default_answer}"
    case "$UI_ANSWER" in
      y) return 0 ;;
      n) return 1 ;;
      x) return 2 ;;
      *) ui_warn '只接受 y、n 或 x。' ;;
    esac
  done
}

ask_value() {
  local prompt="$1"
  local default_value="${2:-}"
  local allow_skip="${3:-1}"
  local hint=''
  if [[ -n "$default_value" ]]; then
    hint="，直接回车使用 ${default_value}"
  fi
  if [[ "$allow_skip" == '1' ]]; then
    hint="${hint}，输入 x 跳过"
  fi
  read_tty "$prompt${hint}："
  if [[ -z "$UI_ANSWER" ]]; then
    UI_ANSWER="$default_value"
  elif [[ "${UI_ANSWER,,}" == 'x' && "$allow_skip" == '1' ]]; then
    UI_ANSWER=''
  fi
}

pause_screen() {
  if [[ "${NON_INTERACTIVE:-0}" == '1' ]]; then
    return 0
  fi
  read_tty '按回车键继续...'
}

print_main_menu() {
  ui_title 'V2Ray 中文一键部署器'
  printf '%s\n' \
    '1. 一键部署 VLESS + REALITY（推荐，无需域名）' \
    '2. 自定义部署 VLESS + REALITY' \
    '3. 部署 VMess + WebSocket（兼容模式）' \
    '4. 查看当前服务、配置和分享链接' \
    '5. 更新 Xray 核心（保留旧版本）' \
    '6. 一键诊断并给出中文解决方案' \
    '7. 可视化 SSH 连接与密钥配置向导' \
    '8. 回到某个历史配置（不删除新配置）' \
    '9. 从 GitHub 拉取并切换到最新脚本' \
    'x. 退出'
  ui_line
  ui_key_help
}
