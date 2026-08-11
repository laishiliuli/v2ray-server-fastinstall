#!/usr/bin/env bash
set -Eeuo pipefail

REPO_SLUG="${V2RAY_CN_REPO:-laishiliuli/v2ray-server-fastinstall}"
REPO_REF="${V2RAY_CN_REF:-main}"
MANAGER_ONLY=0
FORWARD_ARGS=()

while (($#)); do
  case "$1" in
    --repo)
      REPO_SLUG="${2:-}"
      shift 2
      ;;
    --ref)
      REPO_REF="${2:-}"
      shift 2
      ;;
    --manager-only)
      MANAGER_ONLY=1
      shift
      ;;
    --help|-h)
      cat <<'EOF'
V2Ray 中文部署器 GitHub 拉取入口

用法：
  sudo bash bootstrap.sh
  sudo bash bootstrap.sh install --protocol vless-reality --yes
  sudo bash bootstrap.sh --repo 用户名/仓库名 --ref main
  sudo bash bootstrap.sh --repo 用户名/仓库名 --ref main --manager-only

默认仓库：laishiliuli/v2ray-server-fastinstall
bootstrap.sh 会把 GitHub 源码下载到新的版本目录，绝不覆盖旧源码。
EOF
      exit 0
      ;;
    *)
      FORWARD_ARGS+=("$1")
      shift
      ;;
  esac
done

fail() {
  printf '[错误] %s\n' "$1" >&2
  printf '建议：%s\n' "$2" >&2
  exit "${3:-1}"
}

if [[ "$(id -u)" -ne 0 ]]; then
  fail '自动拉取需要 root 权限。' '使用 sudo 重新执行。' 100
fi
if [[ ! "$REPO_SLUG" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  fail '仓库格式不正确。' '使用 --repo 用户名/仓库名，例如 --repo alice/v2ray-cn。' 101
fi
if [[ ! "$REPO_REF" =~ ^[A-Za-z0-9._-]+$ ]]; then
  fail '分支名包含不支持的字符。' '建议使用 main 或 master。' 102
fi
for command_name in curl python3 bash; do
  command -v "$command_name" >/dev/null 2>&1 || fail "缺少命令：$command_name" '先用系统包管理器安装 curl、python3 和 bash。' 103
done

STAMP="$(date '+%Y%m%d-%H%M%S')-$$-${RANDOM:-0}"
SOURCE_ROOT="/opt/v2ray-cn-installer/sources/$STAMP"
ARCHIVE="$SOURCE_ROOT/repository.tar.gz"
EXTRACT_DIR="$SOURCE_ROOT/extracted"
URL="https://api.github.com/repos/$REPO_SLUG/tarball/$REPO_REF"
mkdir -p '/opt/v2ray-cn-installer/sources'
mkdir "$SOURCE_ROOT"
mkdir "$EXTRACT_DIR"

printf '[步骤] 从 GitHub 拉取 %s 的 %s 分支\n' "$REPO_SLUG" "$REPO_REF"
curl -fL --retry 3 --connect-timeout 10 --max-time 300 \
  -H 'Accept: application/vnd.github+json' \
  -H 'User-Agent: v2ray-cn-installer' \
  -o "$ARCHIVE" "$URL" || fail 'GitHub 源码下载失败。' '检查仓库是否公开、分支是否存在、服务器能否访问 api.github.com。' 104

python3 - "$ARCHIVE" "$EXTRACT_DIR" <<'PY'
import pathlib
import sys
import tarfile

archive = pathlib.Path(sys.argv[1])
destination = pathlib.Path(sys.argv[2]).resolve()
with tarfile.open(archive, "r:gz") as bundle:
    targets = set()
    for member in bundle.getmembers():
        target = (destination / member.name).resolve()
        if destination != target and destination not in target.parents:
            raise SystemExit(f"压缩包路径越界：{member.name}")
        if member.issym() or member.islnk():
            raise SystemExit(f"压缩包包含链接，已拒绝：{member.name}")
        if not member.isdir() and not member.isfile():
            raise SystemExit(f"压缩包包含特殊文件，已拒绝：{member.name}")
        if target in targets:
            raise SystemExit(f"压缩包包含重复路径，已拒绝：{member.name}")
        targets.add(target)
    bundle.extractall(destination)
PY

INSTALLER="$(find "$EXTRACT_DIR" -mindepth 2 -maxdepth 2 -type f -name install.sh -print -quit)"
if [[ -z "$INSTALLER" || ! -r "$INSTALLER" ]]; then
  fail '仓库中没有找到 install.sh。' '确认上传的是完整项目根目录。' 105
fi
bash -n "$INSTALLER" || fail 'install.sh Bash 语法检查失败。' '在 GitHub Actions 中查看 CI 错误，修复后再拉取。' 106
SOURCE_DIR="$(cd -- "$(dirname -- "$INSTALLER")" && pwd -P)"
printf '[完成] 源码已保存为独立版本：%s\n' "$SOURCE_DIR"

export V2RAY_CN_REPO="$REPO_SLUG"
export V2RAY_CN_REF="$REPO_REF"
if [[ "$MANAGER_ONLY" == '1' ]]; then
  exec bash "$INSTALLER" manager-register --yes
fi
if ((${#FORWARD_ARGS[@]} == 0)); then
  exec bash "$INSTALLER" menu
fi
exec bash "$INSTALLER" "${FORWARD_ARGS[@]}"
