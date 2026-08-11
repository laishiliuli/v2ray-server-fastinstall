import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
SCAN_PATHS = [ROOT / "bootstrap.sh", ROOT / "install.sh", ROOT / "lib", ROOT / "scripts"]
PATTERNS = {
    "永久删除命令": re.compile(r"(^|[;&|]\s*)\b(rm|rmdir|unlink|shred)\b", re.MULTILINE),
    "Git 强制清理": re.compile(r"\bgit\s+(clean|reset\s+--hard|checkout\s+--|restore\b)"),
    "find 删除": re.compile(r"\bfind\b[^\n]*\s-delete\b"),
    "sed 原地覆盖": re.compile(r"\bsed\s+[^\n]*-[A-Za-z]*i[A-Za-z]*\b"),
    "Python 永久删除": re.compile(r"\b(os\.remove|os\.unlink|shutil\.rmtree|Path\.unlink)\s*\("),
    "Shell 截断重定向": re.compile(r"(?m)^\s*:\s*>\s*"),
    "Python 非独占快捷写入": re.compile(r"\.(write_text|write_bytes)\s*\("),
}

failures: list[str] = []
for scan_path in SCAN_PATHS:
    files = [scan_path] if scan_path.is_file() else sorted(scan_path.rglob("*"))
    for path in files:
        if not path.is_file() or path.suffix not in {".sh", ".py"}:
            continue
        text = path.read_text(encoding="utf-8")
        for label, pattern in PATTERNS.items():
            for match in pattern.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                failures.append(f"{path.relative_to(ROOT)}:{line}: {label}: {match.group(0)!r}")

if failures:
    print("发现不允许的永久删除或覆盖命令：", file=sys.stderr)
    print("\n".join(failures), file=sys.stderr)
    raise SystemExit(1)

xray_source = (ROOT / "lib" / "xray.sh").read_text(encoding="utf-8")
required_permission_rules = [
    'chown "root:$SERVICE_USER" "$STATE_DIR" "$CONFIGS_DIR"',
    'chown "root:$SERVICE_USER" "$ACTIVE_RELEASE_LOG" "$ACTIVE_CONFIG_LOG"',
    'chown "root:$SERVICE_USER" "$config_path"',
]
for rule in required_permission_rules:
    if rule not in xray_source:
        print(f"缺少服务只读权限规则：{rule}", file=sys.stderr)
        raise SystemExit(1)
if 'chown "$SERVICE_USER:$SERVICE_USER"' in xray_source:
    print("服务用户不应拥有配置或活动指针。", file=sys.stderr)
    raise SystemExit(1)
print("静态安全扫描通过：未发现永久删除、Git 强制清理或原地覆盖命令。")
