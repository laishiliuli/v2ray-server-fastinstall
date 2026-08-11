#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=lib/ui.sh
source "$ROOT/lib/ui.sh"
# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"

validate_port 443
! validate_port 0
! validate_port 08
! validate_port 65536
validate_hostname 'www.apple.com'
! validate_hostname 'https://www.apple.com'
validate_ipv4 '203.0.113.10'
! validate_ipv4 '300.0.0.1'
validate_server_address 'server.example.com'
validate_reality_target 'www.apple.com:443'
! validate_reality_target 'www.apple.com'
! validate_reality_target 'www.apple.com:70000'
validate_repo_slug 'example/v2ray-cn'
! validate_repo_slug 'example only/v2ray-cn'

printf '%s\n' 'Shell 输入校验测试通过。'
