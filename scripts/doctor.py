#!/usr/bin/env python3
import argparse
import json
import os
import pathlib
import shutil
import socket
import subprocess
import sys
import urllib.error
import urllib.request


def command_result(command: list[str]) -> tuple[int, str]:
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=15)
        return result.returncode, (result.stdout or result.stderr).strip()
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 127, str(exc)


def add(checks: list[dict], check_id: str, ok: bool, message: str, solution: str = "") -> None:
    checks.append(
        {
            "id": check_id,
            "status": "ok" if ok else "error",
            "message": message,
            "solution": solution if not ok else "",
        }
    )


def last_value(path: pathlib.Path) -> str | None:
    if not path.exists():
        return None
    lines = [line for line in path.read_text(encoding="utf-8", errors="replace").splitlines() if line]
    if not lines:
        return None
    return lines[-1].split("\t", 1)[-1]


def main() -> int:
    parser = argparse.ArgumentParser(description="V2Ray 中文部署器诊断")
    parser.add_argument("--app-root", default="/opt/v2ray-cn")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    root = pathlib.Path(args.app_root)
    checks: list[dict] = []

    add(checks, "root", os.geteuid() == 0, f"当前 UID={os.geteuid()}", "安装和修复请使用 sudo。")
    add(checks, "systemd", pathlib.Path("/run/systemd/system").exists(), "systemd 运行状态", "请使用以 systemd 为 PID 1 的 Linux。")

    required = ["curl", "unzip", "openssl", "python3", "sha256sum", "systemctl", "ss", "ip"]
    missing = [name for name in required if shutil.which(name) is None]
    add(checks, "dependencies", not missing, "系统依赖完整" if not missing else f"缺少：{', '.join(missing)}", "重新运行安装器并同意安装依赖。")

    try:
        socket.getaddrinfo("api.github.com", 443)
        add(checks, "dns", True, "api.github.com DNS 正常")
    except OSError as exc:
        add(checks, "dns", False, f"DNS 失败：{exc}", "检查 /etc/resolv.conf 和云服务器 DNS。")

    try:
        request = urllib.request.Request("https://api.github.com/", headers={"User-Agent": "v2ray-cn-installer"})
        with urllib.request.urlopen(request, timeout=10) as response:
            network_ok = 200 <= response.status < 400
        add(checks, "github", network_ok, f"GitHub HTTP {response.status}", "检查出站 443、代理和 GitHub 可达性。")
    except (urllib.error.URLError, TimeoutError) as exc:
        add(checks, "github", False, f"GitHub 连接失败：{exc}", "检查默认路由、DNS、HTTPS_PROXY 和云出站规则。")

    release = last_value(root / "state" / "active-release.log")
    config = last_value(root / "state" / "active-config.log")
    add(checks, "active_release", bool(release and pathlib.Path(release, "xray").is_file()), f"当前核心：{release or '未配置'}", "运行更新核心或重新部署。")
    add(checks, "active_config", bool(config and pathlib.Path(config).is_file()), f"当前配置：{config or '未配置'}", "运行一键部署生成配置。")

    service_code, service_text = command_result(["systemctl", "is-active", "v2ray-cn.service"])
    add(checks, "service", service_code == 0, f"服务状态：{service_text or 'unknown'}", "运行 journalctl -u v2ray-cn.service -n 100 --no-pager。")

    if release and config and pathlib.Path(release, "xray").is_file() and pathlib.Path(config).is_file():
        test_code, test_text = command_result([str(pathlib.Path(release, "xray")), "run", "-test", "-config", config])
        add(checks, "config_test", test_code == 0, "Xray 配置检查通过" if test_code == 0 else f"配置错误：{test_text}", "检查配置字段，或从历史配置回滚。")

    ok = all(item["status"] == "ok" for item in checks)
    payload = {"ok": ok, "app_root": str(root), "checks": checks}
    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        print("V2Ray 中文部署器诊断")
        print("-" * 64)
        for item in checks:
            marker = "正常" if item["status"] == "ok" else "异常"
            print(f"[{marker}] {item['message']}")
            if item["solution"]:
                print(f"       建议：{item['solution']}")
        print("-" * 64)
        print("总体结果：" + ("可以继续使用" if ok else "存在需要处理的项目"))
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
