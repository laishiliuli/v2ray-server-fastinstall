#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
PYTHON_BIN="${PYTHON:-python3}"
cd "$ROOT"

printf '%s\n' '[1/5] Bash 语法检查'
while IFS= read -r shell_file; do
  bash -n "$shell_file"
done < <(find . -type f -name '*.sh' -print | sort)

printf '%s\n' '[2/5] Python 语法检查'
"$PYTHON_BIN" -m compileall -q scripts tests

printf '%s\n' '[3/5] 配置、分享链接与校验逻辑测试'
"$PYTHON_BIN" -m unittest -v tests.test_render_config

printf '%s\n' '[4/5] Shell 输入校验测试'
bash tests/test_shell_functions.sh

printf '%s\n' '[5/5] 危险删除与覆盖命令静态扫描'
"$PYTHON_BIN" tests/static_safety.py

printf '%s\n' '全部测试通过。'
