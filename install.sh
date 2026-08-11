#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/ui.sh
source "$SCRIPT_ROOT/lib/ui.sh"
# shellcheck source=lib/common.sh
source "$SCRIPT_ROOT/lib/common.sh"
# shellcheck source=lib/platform.sh
source "$SCRIPT_ROOT/lib/platform.sh"
# shellcheck source=lib/xray.sh
source "$SCRIPT_ROOT/lib/xray.sh"
# shellcheck source=lib/diagnostics.sh
source "$SCRIPT_ROOT/lib/diagnostics.sh"
# shellcheck source=lib/ssh_guide.sh
source "$SCRIPT_ROOT/lib/ssh_guide.sh"

ASSUME_YES=0
NON_INTERACTIVE=0
JSON_MODE=0
PROTOCOL='vless-reality'
PORT=''
SERVER_NAME='www.apple.com'
TARGET='www.apple.com:443'
REMARK='VLESS-REALITY'
ADDRESS=''
WS_PATH=''
COMMAND="${1:-menu}"
if (($#)); then
  shift
fi
if [[ "$COMMAND" == '--help' || "$COMMAND" == '-h' ]]; then
  COMMAND='help'
fi

require_option_value() {
  local option="$1"
  local value="${2:-}"
  if [[ -z "$value" || "$value" == --* ]]; then
    ui_error "参数 $option 缺少取值。"
    exit 2
  fi
}

while (($#)); do
  case "$1" in
    --yes|-y) ASSUME_YES=1; NON_INTERACTIVE=1; shift ;;
    --json) JSON_MODE=1; shift ;;
    --protocol) require_option_value "$1" "${2:-}"; PROTOCOL="$2"; shift 2 ;;
    --port) require_option_value "$1" "${2:-}"; PORT="$2"; shift 2 ;;
    --server-name) require_option_value "$1" "${2:-}"; SERVER_NAME="$2"; shift 2 ;;
    --target) require_option_value "$1" "${2:-}"; TARGET="$2"; shift 2 ;;
    --remark) require_option_value "$1" "${2:-}"; REMARK="$2"; shift 2 ;;
    --address) require_option_value "$1" "${2:-}"; ADDRESS="$2"; shift 2 ;;
    --ws-path) require_option_value "$1" "${2:-}"; WS_PATH="$2"; shift 2 ;;
    --repo) require_option_value "$1" "${2:-}"; V2RAY_CN_REPO="$2"; shift 2 ;;
    --ref) require_option_value "$1" "${2:-}"; V2RAY_CN_REF="$2"; shift 2 ;;
    --help|-h) COMMAND='help'; shift ;;
    *) ui_error "未知参数：$1"; exit 2 ;;
  esac
done

print_help() {
  cat <<'EOF'
V2Ray 中文一键部署器

交互使用：
  sudo bash install.sh

自动部署：
  sudo bash install.sh install --protocol vless-reality --yes
  sudo bash install.sh install --protocol vmess-ws --port 8080 --ws-path /ray --yes

常用命令：
  sudo bash install.sh status
  sudo bash install.sh update --yes
  sudo bash install.sh doctor
  sudo bash install.sh doctor --json
  sudo bash install.sh ssh-guide
  sudo bash install.sh rollback
  sudo bash install.sh update-manager

键盘规则：数字=选择，y=确认，n=拒绝，x=跳过或返回。

退出码：
  0 成功；1 一般失败；100 权限；101-106 GitHub 拉取；
  其他错误会在屏幕上显示 E100-E500 中文错误编号和解决建议。
EOF
}

initialize_mutating_command() {
  require_root
  ensure_managed_dirs
  setup_logging
  install_error_trap
  register_manager_snapshot "$SCRIPT_ROOT"
}

one_click_vless() {
  ui_title '一键部署 VLESS + REALITY'
  printf '%s\n' \
    '将自动完成：系统检查 -> 官方下载与校验 -> 密钥生成 -> 配置测试 -> systemd -> 防火墙提示。' \
    '默认端口：443/TCP' \
    '默认伪装站点：www.apple.com（已经过 REALITY 兼容性验证）' \
    '不需要域名，不需要自己申请证书。'
  if ask_confirm '确认开始一键部署吗？' 'y'; then
    deploy_vless_reality '443' 'www.apple.com' 'www.apple.com:443' 'VLESS-REALITY' "$ADDRESS"
  else
    ui_info '已取消部署。'
  fi
}

custom_vless() {
  ui_title '自定义 VLESS + REALITY'
  ask_value '监听端口' '443' 0
  local custom_port="$UI_ANSWER"
  ask_value '伪装域名 SNI' 'www.apple.com' 0
  local custom_sni="$UI_ANSWER"
  ask_value 'REALITY target（域名:端口）' "${custom_sni}:443" 0
  local custom_target="$UI_ANSWER"
  ask_value '节点备注' 'VLESS-REALITY' 0
  local custom_remark="$UI_ANSWER"
  printf '即将部署：%s:%s，SNI=%s，target=%s\n' "${ADDRESS:-自动识别公网 IP}" "$custom_port" "$custom_sni" "$custom_target"
  if ask_confirm '参数是否正确？' 'y'; then
    deploy_vless_reality "$custom_port" "$custom_sni" "$custom_target" "$custom_remark" "$ADDRESS"
  fi
}

interactive_vmess() {
  ui_title 'VMess + WebSocket 兼容模式'
  ui_warn '这是旧协议兼容方案，不包含 TLS。推荐优先使用菜单 1 的 VLESS + REALITY。'
  if ! ask_confirm '确认仍要部署 VMess 兼容节点吗？' 'n'; then
    ui_info '已跳过 VMess。'
    return 0
  fi
  ask_value '监听端口' '8080' 0
  local vmess_port="$UI_ANSWER"
  ask_value 'WebSocket 路径' '/ray' 0
  local vmess_path="$UI_ANSWER"
  ask_value '节点备注' 'VMess-WebSocket' 0
  local vmess_remark="$UI_ANSWER"
  deploy_vmess_ws "$vmess_port" "$vmess_path" "$vmess_remark" "$ADDRESS"
}

update_manager() {
  require_root
  local repository_line
  local repo
  local ref
  repository_line="$(last_state_value "$REPOSITORY_LOG" 2>/dev/null || true)"
  if [[ -z "$repository_line" ]]; then
    CURRENT_ERROR_CODE='E500'
    ui_error '尚未保存 GitHub 仓库地址。请先用 bootstrap.sh --repo 用户名/仓库名 运行一次。'
    return 1
  fi
  repo="${repository_line%%|*}"
  ref="${repository_line#*|}"
  if ! validate_repo_slug "$repo"; then
    CURRENT_ERROR_CODE='E500'
    ui_error "已保存的 GitHub 仓库格式不正确：$repo"
    return 1
  fi
  exec bash "$SCRIPT_ROOT/bootstrap.sh" --repo "$repo" --ref "$ref" --manager-only
}

menu_loop() {
  while true; do
    print_main_menu
    ask_menu '请选择 [1-9/x]：' '1 2 3 4 5 6 7 8 9 x'
    case "$UI_ANSWER" in
      1) one_click_vless; pause_screen ;;
      2) custom_vless; pause_screen ;;
      3) interactive_vmess; pause_screen ;;
      4) show_current_status; pause_screen ;;
      5)
        if ask_confirm '确认检查并切换到官方最新 Xray 吗？' 'y'; then update_xray_core; fi
        pause_screen
        ;;
      6) run_doctor 0 || true; pause_screen ;;
      7) ssh_guide_menu; pause_screen ;;
      8) rollback_config; pause_screen ;;
      9) update_manager ;;
      x) ui_info '已退出，没有删除任何文件。'; return 0 ;;
    esac
  done
}

case "$COMMAND" in
  help) print_help ;;
  version) cat "$SCRIPT_ROOT/VERSION" ;;
  doctor) run_doctor "$JSON_MODE" ;;
  manager-register)
    initialize_mutating_command
    ensure_manager_wrapper
    ui_ok 'GitHub 最新脚本已登记。以后可直接运行：sudo v2ray-cn'
    ;;
  menu)
    initialize_mutating_command
    menu_loop
    ;;
  install)
    initialize_mutating_command
    case "$PROTOCOL" in
      vless-reality)
        PORT="${PORT:-443}"
        if [[ "$ASSUME_YES" != '1' ]] && ! ask_confirm "确认部署 VLESS + REALITY 到 TCP $PORT 吗？" 'y'; then
          exit 0
        fi
        deploy_vless_reality "$PORT" "$SERVER_NAME" "$TARGET" "$REMARK" "$ADDRESS"
        ;;
      vmess-ws)
        PORT="${PORT:-8080}"
        WS_PATH="${WS_PATH:-/ray}"
        deploy_vmess_ws "$PORT" "$WS_PATH" "${REMARK:-VMess-WebSocket}" "$ADDRESS"
        ;;
      *) ui_error "不支持的协议：$PROTOCOL"; exit 2 ;;
    esac
    ;;
  status) show_current_status ;;
  update)
    initialize_mutating_command
    update_xray_core
    ;;
  ssh-guide)
    initialize_mutating_command
    ssh_guide_menu
    ;;
  rollback)
    initialize_mutating_command
    rollback_config
    ;;
  update-manager)
    initialize_mutating_command
    update_manager
    ;;
  *) ui_error "未知命令：$COMMAND"; print_help; exit 2 ;;
esac
