#!/usr/bin/env bash

if [[ -n "${V2RAY_CN_XRAY_LOADED:-}" ]]; then
  return 0
fi
V2RAY_CN_XRAY_LOADED=1

CURRENT_XRAY_RELEASE=''
CURRENT_XRAY_BINARY=''
DEPLOYED_CONFIG=''
DEPLOYED_SHARE=''

download_latest_xray() {
  set_stage 'E140' '读取 Xray 官方最新版本'
  local operation_id
  local download_dir
  local metadata
  local asset_name
  local digest_name
  local version
  local asset_url
  local digest_url
  local release_dir
  operation_id="$(timestamp_id)"
  download_dir="$DOWNLOADS_DIR/$operation_id"
  metadata="$download_dir/release.json"
  mkdir "$download_dir"
  asset_name="Xray-linux-${XRAY_ARCH}.zip"
  digest_name="${asset_name}.dgst"

  python3 "$SCRIPT_ROOT/scripts/release_meta.py" \
    --repo 'XTLS/Xray-core' \
    --asset "$asset_name" \
    --digest "$digest_name" \
    --output "$metadata"

  version="$(python3 "$SCRIPT_ROOT/scripts/json_field.py" "$metadata" version)"
  asset_url="$(python3 "$SCRIPT_ROOT/scripts/json_field.py" "$metadata" asset_url)"
  digest_url="$(python3 "$SCRIPT_ROOT/scripts/json_field.py" "$metadata" digest_url)"
  release_dir="$RELEASES_DIR/xray-$version"

  if [[ -x "$release_dir/xray" ]]; then
    CURRENT_XRAY_RELEASE="$release_dir"
    CURRENT_XRAY_BINARY="$release_dir/xray"
    ui_ok "Xray $version 已存在，无需重复下载。"
    return 0
  fi
  if [[ -e "$release_dir" ]]; then
    release_dir="$RELEASES_DIR/xray-${version}-${operation_id}"
  fi

  set_stage 'E140' "下载 Xray $version 官方文件"
  curl -fL --retry 3 --connect-timeout 10 --max-time 300 \
    -o "$download_dir/$asset_name" "$asset_url"
  curl -fL --retry 3 --connect-timeout 10 --max-time 60 \
    -o "$download_dir/$digest_name" "$digest_url"

  set_stage 'E150' '核对 Xray 官方 SHA-256'
  python3 "$SCRIPT_ROOT/scripts/verify_sha256.py" \
    --file "$download_dir/$asset_name" \
    --digest "$download_dir/$digest_name" >/dev/null

  mkdir "$release_dir"
  unzip -q "$download_dir/$asset_name" -d "$release_dir"
  if [[ ! -x "$release_dir/xray" ]]; then
    chmod 0755 "$release_dir/xray"
  fi
  "$release_dir/xray" version
  chmod -R a-w "$release_dir"
  chmod 0755 "$release_dir" "$release_dir/xray"
  CURRENT_XRAY_RELEASE="$release_dir"
  CURRENT_XRAY_BINARY="$release_dir/xray"
  ui_ok "Xray 已安装到版本化目录：$release_dir"
}

ensure_service_user() {
  if id "$SERVICE_USER" >/dev/null 2>&1; then
    return 0
  fi
  local nologin_shell
  nologin_shell="$(command -v nologin || true)"
  nologin_shell="${nologin_shell:-/usr/sbin/nologin}"
  useradd --system --no-create-home --home-dir /nonexistent --shell "$nologin_shell" "$SERVICE_USER"
  ui_ok "已建立专用低权限用户：$SERVICE_USER"
}

ensure_service_read_permissions() {
  chown "root:$SERVICE_USER" "$STATE_DIR" "$CONFIGS_DIR"
  chmod 0750 "$STATE_DIR" "$CONFIGS_DIR"
}

ensure_launcher() {
  local launcher="$LAUNCHER_DIR/run-xray.sh"
  local content
  content="#!/usr/bin/env bash
set -Eeuo pipefail
release=\"\$(tail -n 1 '$ACTIVE_RELEASE_LOG' | cut -f 2-)\"
config=\"\$(tail -n 1 '$ACTIVE_CONFIG_LOG' | cut -f 2-)\"
if [[ ! -x \"\$release/xray\" ]]; then
  echo \"当前 Xray 不存在或不可执行：\$release/xray\" >&2
  exit 71
fi
if [[ ! -r \"\$config\" ]]; then
  echo \"当前配置不存在或不可读：\$config\" >&2
  exit 72
fi
exec \"\$release/xray\" run -config \"\$config\"
"
  if [[ ! -e "$launcher" ]]; then
    create_text_file_once "$launcher" 0755 "$content"
  fi
}

ensure_manager_wrapper() {
  local wrapper='/usr/local/sbin/v2ray-cn'
  local content
  content="#!/usr/bin/env bash
set -Eeuo pipefail
manager=\"\$(tail -n 1 '$ACTIVE_MANAGER_LOG' | cut -f 2-)\"
if [[ ! -r \"\$manager\" ]]; then
  echo \"当前管理脚本不可读：\$manager\" >&2
  exit 73
fi
exec bash \"\$manager\" \"\$@\"
"
  if [[ ! -e "$wrapper" ]]; then
    create_text_file_once "$wrapper" 0755 "$content"
  fi
}

ensure_systemd_service() {
  set_stage 'E310' '建立受限权限的 systemd 服务'
  ensure_service_user
  ensure_service_read_permissions
  ensure_launcher
  ensure_manager_wrapper
  local service_content
  service_content="[Unit]
Description=V2Ray CN Managed Xray Service
Documentation=https://github.com/XTLS/Xray-core
After=network-online.target nss-lookup.target
Wants=network-online.target

[Service]
Type=simple
User=$SERVICE_USER
Group=$SERVICE_USER
UMask=0027
ExecStart=$LAUNCHER_DIR/run-xray.sh
Restart=on-failure
RestartSec=3s
LimitNOFILE=1048576
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
LockPersonality=true
RestrictRealtime=true
RestrictSUIDSGID=true
SystemCallArchitectures=native

[Install]
WantedBy=multi-user.target
"
  if [[ ! -e "$SERVICE_FILE" ]]; then
    create_text_file_once "$SERVICE_FILE" 0644 "$service_content"
    systemctl daemon-reload
  elif ! grep -Fq "ExecStart=$LAUNCHER_DIR/run-xray.sh" "$SERVICE_FILE"; then
    ui_error "发现同名但不兼容的服务文件：$SERVICE_FILE"
    ui_error '为避免覆盖未知配置，脚本已停止。请先人工核对该文件。'
    return 1
  fi
  if ! systemctl is-enabled --quiet "$SERVICE_NAME" 2>/dev/null; then
    systemctl enable "$SERVICE_NAME"
  fi
}

activate_deployment() {
  local release_path="$1"
  local config_path="$2"
  local share_path="$3"
  local old_release=''
  local old_config=''
  local old_share=''
  old_release="$(last_state_value "$ACTIVE_RELEASE_LOG" 2>/dev/null || true)"
  old_config="$(last_state_value "$ACTIVE_CONFIG_LOG" 2>/dev/null || true)"
  old_share="$(last_state_value "$ACTIVE_SHARE_LOG" 2>/dev/null || true)"

  append_state "$ACTIVE_RELEASE_LOG" "$release_path"
  append_state "$ACTIVE_CONFIG_LOG" "$config_path"
  append_state "$ACTIVE_SHARE_LOG" "$share_path"
  chown "root:$SERVICE_USER" "$ACTIVE_RELEASE_LOG" "$ACTIVE_CONFIG_LOG"
  chown root:root "$ACTIVE_SHARE_LOG"
  chmod 0640 "$ACTIVE_RELEASE_LOG" "$ACTIVE_CONFIG_LOG"
  chmod 0600 "$ACTIVE_SHARE_LOG"

  set_stage 'E310' '启动并验证 Xray 服务'
  if systemctl restart "$SERVICE_NAME" && sleep 2 && systemctl is-active --quiet "$SERVICE_NAME"; then
    ui_ok "$SERVICE_NAME 已启动并设置为开机运行。"
    return 0
  fi

  ui_error '新配置启动失败，正在追加回原版本。失败配置会保留用于排查。'
  if [[ -n "$old_release" && -n "$old_config" ]]; then
    append_state "$ACTIVE_RELEASE_LOG" "$old_release"
    append_state "$ACTIVE_CONFIG_LOG" "$old_config"
    if [[ -n "$old_share" ]]; then
      append_state "$ACTIVE_SHARE_LOG" "$old_share"
    fi
    systemctl restart "$SERVICE_NAME" || true
  fi
  journalctl -u "$SERVICE_NAME" -n 50 --no-pager || true
  return 1
}

prepare_deployment() {
  require_root
  ensure_managed_dirs
  detect_platform
  install_dependencies
  check_network
  check_clock
  download_latest_xray
}

deploy_vless_reality() {
  local port="$1"
  local server_name="$2"
  local target="$3"
  local remark="$4"
  local address="${5:-}"
  local deployment_id
  local key_raw
  local key_json
  local private_key
  local public_key
  local short_id
  local uuid
  local config_path
  local share_path
  local tls_probe

  prepare_deployment
  if ! validate_port "$port"; then
    CURRENT_ERROR_CODE='E200'
    ui_error "端口无效：$port"
    return 1
  fi
  if ! port_is_available "$port"; then
    CURRENT_ERROR_CODE='E200'
    ui_error "端口 $port 已被其他服务占用。"
    return 1
  fi
  if ! validate_hostname "$server_name"; then
    CURRENT_ERROR_CODE='E320'
    ui_error "SNI 不是有效域名：$server_name"
    return 1
  fi
  if ! validate_reality_target "$target"; then
    CURRENT_ERROR_CODE='E320'
    ui_error "REALITY target 必须是有效的 域名:端口：$target"
    return 1
  fi
  address="${address:-$(detect_public_ip)}"
  if ! validate_server_address "$address"; then
    CURRENT_ERROR_CODE='E130'
    ui_error "服务器地址不是有效 IPv4 或域名：$address"
    return 1
  fi
  deployment_id="$(timestamp_id)-vless-reality"
  key_raw="$STATE_DIR/keys-$deployment_id.txt"
  key_json="$STATE_DIR/keys-$deployment_id.json"
  config_path="$CONFIGS_DIR/config-$deployment_id.json"
  share_path="$SHARES_DIR/share-$deployment_id.txt"
  tls_probe="$LOGS_DIR/tls-probe-$deployment_id.log"

  set_stage 'E320' "验证 REALITY 伪装站点 $server_name"
  "$CURRENT_XRAY_BINARY" tls ping "$server_name" >"$tls_probe" 2>&1
  if ! grep -q 'Handshake succeeded' "$tls_probe"; then
    ui_error "伪装站点 TLS 握手失败，详情：$tls_probe"
    return 1
  fi

  set_stage 'E300' '生成 UUID、X25519 密钥和 Short ID'
  (umask 077; set -o noclobber; "$CURRENT_XRAY_BINARY" x25519 >"$key_raw")
  python3 "$SCRIPT_ROOT/scripts/parse_x25519.py" --input "$key_raw" --output "$key_json"
  private_key="$(python3 "$SCRIPT_ROOT/scripts/json_field.py" "$key_json" private_key)"
  public_key="$(python3 "$SCRIPT_ROOT/scripts/json_field.py" "$key_json" public_key)"
  uuid="$("$CURRENT_XRAY_BINARY" uuid | tail -n 1 | tr -d '\r')"
  short_id="$(openssl rand -hex 8)"

  python3 "$SCRIPT_ROOT/scripts/render_config.py" \
    --protocol vless-reality \
    --address "$address" \
    --port "$port" \
    --uuid "$uuid" \
    --remark "$remark" \
    --private-key "$private_key" \
    --public-key "$public_key" \
    --short-id "$short_id" \
    --server-name "$server_name" \
    --target "$target" \
    --config-output "$config_path" \
    --share-output "$share_path"
  chmod 0600 "$key_raw" "$key_json" "$share_path"
  chmod 0640 "$config_path"

  set_stage 'E300' '让 Xray 复检生成的 VLESS 配置'
  "$CURRENT_XRAY_BINARY" run -test -config "$config_path"
  ensure_systemd_service
  chown "root:$SERVICE_USER" "$config_path"
  activate_deployment "$CURRENT_XRAY_RELEASE" "$config_path" "$share_path"
  open_firewall_port "$port"
  DEPLOYED_CONFIG="$config_path"
  DEPLOYED_SHARE="$share_path"
  print_deployment_result 'VLESS + REALITY' "$address" "$port" "$share_path"
}

deploy_vmess_ws() {
  local port="$1"
  local ws_path="$2"
  local remark="$3"
  local address="${4:-}"
  local deployment_id
  local uuid
  local config_path
  local share_path

  prepare_deployment
  if ! validate_port "$port" || ! port_is_available "$port"; then
    CURRENT_ERROR_CODE='E200'
    ui_error "端口 $port 无效或已被占用。"
    return 1
  fi
  if [[ ! "$ws_path" =~ ^/[A-Za-z0-9._~/-]+$ ]]; then
    CURRENT_ERROR_CODE='E300'
    ui_error 'WebSocket 路径必须以 / 开头，且只能使用普通 URL 字符。'
    return 1
  fi
  address="${address:-$(detect_public_ip)}"
  if ! validate_server_address "$address"; then
    CURRENT_ERROR_CODE='E130'
    ui_error "服务器地址不是有效 IPv4 或域名：$address"
    return 1
  fi
  deployment_id="$(timestamp_id)-vmess-ws"
  uuid="$("$CURRENT_XRAY_BINARY" uuid | tail -n 1 | tr -d '\r')"
  config_path="$CONFIGS_DIR/config-$deployment_id.json"
  share_path="$SHARES_DIR/share-$deployment_id.txt"

  python3 "$SCRIPT_ROOT/scripts/render_config.py" \
    --protocol vmess-ws \
    --address "$address" \
    --port "$port" \
    --uuid "$uuid" \
    --remark "$remark" \
    --ws-path "$ws_path" \
    --config-output "$config_path" \
    --share-output "$share_path"
  chmod 0640 "$config_path"
  chmod 0600 "$share_path"
  set_stage 'E300' '让 Xray 复检生成的 VMess 配置'
  "$CURRENT_XRAY_BINARY" run -test -config "$config_path"
  ensure_systemd_service
  chown "root:$SERVICE_USER" "$config_path"
  activate_deployment "$CURRENT_XRAY_RELEASE" "$config_path" "$share_path"
  open_firewall_port "$port"
  DEPLOYED_CONFIG="$config_path"
  DEPLOYED_SHARE="$share_path"
  print_deployment_result 'VMess + WebSocket（无 TLS 兼容模式）' "$address" "$port" "$share_path"
  ui_warn 'VMess 已被 Xray 标记为旧方案，且此兼容模式没有 TLS。长期使用请部署 VLESS + REALITY。'
}

print_deployment_result() {
  local protocol="$1"
  local address="$2"
  local port="$3"
  local share_path="$4"
  ui_title '部署完成'
  printf '协议：%s\n服务器：%s\n端口：%s\n配置文件：%s\n分享链接文件：%s\n\n' \
    "$protocol" "$address" "$port" "$DEPLOYED_CONFIG" "$share_path"
  printf '%s\n' '复制下面整行到 v2rayN：'
  ui_line
  cat "$share_path"
  ui_line
  printf '%s\n' \
    'Windows：打开 v2rayN，按 Ctrl+V 导入；先不要开启 TUN。' \
    "云防火墙：确认 TCP $port 已放行。" \
    '验证：在客户端通过节点访问 https://api.ipify.org，结果应为本服务器公网 IP。'
}

show_current_status() {
  require_root
  ui_title '当前 V2Ray 状态'
  printf '服务：%s\n' "$(systemctl is-active "$SERVICE_NAME" 2>/dev/null || true)"
  printf '开机启动：%s\n' "$(systemctl is-enabled "$SERVICE_NAME" 2>/dev/null || true)"
  printf 'Xray 版本目录：%s\n' "$(last_state_value "$ACTIVE_RELEASE_LOG" 2>/dev/null || printf '未部署')"
  printf '当前配置：%s\n' "$(last_state_value "$ACTIVE_CONFIG_LOG" 2>/dev/null || printf '未部署')"
  local share
  share="$(last_state_value "$ACTIVE_SHARE_LOG" 2>/dev/null || true)"
  if [[ -n "$share" && -r "$share" ]]; then
    printf '分享链接文件：%s\n' "$share"
    ui_line
    cat "$share"
    ui_line
  else
    ui_warn '还没有可用的分享链接。'
  fi
  printf '%s\n' '最近服务日志：'
  journalctl -u "$SERVICE_NAME" -n 20 --no-pager 2>/dev/null || true
}

update_xray_core() {
  prepare_deployment
  local old_release
  local config
  local share
  old_release="$(last_state_value "$ACTIVE_RELEASE_LOG" 2>/dev/null || true)"
  config="$(last_state_value "$ACTIVE_CONFIG_LOG" 2>/dev/null || true)"
  share="$(last_state_value "$ACTIVE_SHARE_LOG" 2>/dev/null || true)"
  if [[ -z "$config" ]]; then
    ui_error '尚未部署配置，请先选择菜单 1、2 或 3。'
    return 1
  fi
  if [[ "$old_release" == "$CURRENT_XRAY_RELEASE" ]]; then
    ui_ok '当前已经是官方最新 Xray，无需切换。'
    return 0
  fi
  "$CURRENT_XRAY_BINARY" run -test -config "$config"
  activate_deployment "$CURRENT_XRAY_RELEASE" "$config" "$share"
  ui_ok "Xray 已切换到：$CURRENT_XRAY_RELEASE；旧版本仍保留。"
}

rollback_config() {
  require_root
  local configs=()
  local line
  local selected
  local index=1
  local release
  local config_name
  local share_candidate
  mapfile -t configs < <(cut -f 2- "$ACTIVE_CONFIG_LOG" 2>/dev/null | awk '!seen[$0]++')
  if ((${#configs[@]} < 2)); then
    ui_warn '历史配置不足，暂时无法回滚。'
    return 0
  fi
  ui_title '选择历史配置'
  for line in "${configs[@]}"; do
    printf '%d. %s\n' "$index" "$line"
    ((index += 1))
  done
  printf '%s\n' 'x. 跳过并返回'
  ask_value '输入配置编号' '' 1
  selected="$UI_ANSWER"
  if [[ -z "$selected" ]]; then
    ui_info '已跳过。'
    return 0
  fi
  if [[ ! "$selected" =~ ^[0-9]+$ ]] || ((selected < 1 || selected > ${#configs[@]})); then
    ui_error '配置编号无效。'
    return 1
  fi
  line="${configs[selected - 1]}"
  release="$(last_state_value "$ACTIVE_RELEASE_LOG")"
  "$release/xray" run -test -config "$line"
  append_state "$ACTIVE_CONFIG_LOG" "$line"
  config_name="$(basename -- "$line")"
  share_candidate="$SHARES_DIR/share-${config_name#config-}"
  share_candidate="${share_candidate%.json}.txt"
  if [[ -r "$share_candidate" ]]; then
    append_state "$ACTIVE_SHARE_LOG" "$share_candidate"
  else
    ui_warn "没有找到该配置对应的分享链接：$share_candidate"
  fi
  chown "root:$SERVICE_USER" "$ACTIVE_CONFIG_LOG"
  chmod 0640 "$ACTIVE_CONFIG_LOG"
  if [[ -e "$ACTIVE_SHARE_LOG" ]]; then
    chown root:root "$ACTIVE_SHARE_LOG"
    chmod 0600 "$ACTIVE_SHARE_LOG"
  fi
  systemctl restart "$SERVICE_NAME"
  sleep 2
  systemctl is-active --quiet "$SERVICE_NAME"
  ui_ok "已切换到历史配置：$line；其他配置均未删除。"
}
