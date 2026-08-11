#!/usr/bin/env bash

if [[ -n "${V2RAY_CN_DIAGNOSTICS_LOADED:-}" ]]; then
  return 0
fi
V2RAY_CN_DIAGNOSTICS_LOADED=1

run_doctor() {
  local json_mode="${1:-0}"
  local result=0
  if [[ "$json_mode" == '1' ]]; then
    python3 "$SCRIPT_ROOT/scripts/doctor.py" --app-root "$APP_ROOT" --json || result=$?
  else
    python3 "$SCRIPT_ROOT/scripts/doctor.py" --app-root "$APP_ROOT" || result=$?
    if [[ "$result" -ne 0 ]]; then
      printf '\n%s\n' '最近 50 行服务日志：'
      journalctl -u "$SERVICE_NAME" -n 50 --no-pager 2>/dev/null || true
      printf '\n%s\n' '常用人工检查命令：'
      printf '%s\n' \
        "systemctl status $SERVICE_NAME --no-pager" \
        "journalctl -u $SERVICE_NAME -n 100 --no-pager" \
        'ss -lntup' \
        'timedatectl status' \
        'curl -I https://api.github.com'
    fi
  fi
  return "$result"
}
