#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=lib/ui.sh
source "$ROOT/lib/ui.sh"
# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"

assert_invalid() {
  if "$@"; then
    printf '本应拒绝的输入却被接受：%s\n' "$*" >&2
    exit 1
  fi
}

validate_port 443
assert_invalid validate_port 0
assert_invalid validate_port 08
assert_invalid validate_port 65536
validate_hostname 'www.apple.com'
assert_invalid validate_hostname 'https://www.apple.com'
validate_ipv4 '203.0.113.10'
assert_invalid validate_ipv4 '300.0.0.1'
validate_server_address 'server.example.com'
validate_reality_target 'www.apple.com:443'
assert_invalid validate_reality_target 'www.apple.com'
assert_invalid validate_reality_target 'www.apple.com:70000'
validate_repo_slug 'example/v2ray-cn'
assert_invalid validate_repo_slug 'example only/v2ray-cn'

printf '%s\n' 'Shell 输入校验测试通过。'
