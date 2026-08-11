#!/usr/bin/env python3
import argparse
import hashlib
import pathlib
import re
import sys


parser = argparse.ArgumentParser(description="验证 Xray 官方 SHA-256 摘要")
parser.add_argument("--file", required=True)
parser.add_argument("--digest", required=True)
args = parser.parse_args()

target = pathlib.Path(args.file)
digest_text = pathlib.Path(args.digest).read_text(encoding="utf-8", errors="replace")
patterns = [
    re.compile(rf"(?im)^\s*([0-9a-f]{{64}})\s+\*?{re.escape(target.name)}\s*$"),
    re.compile(r"(?im)^\s*SHA(?:2-)?256\s*=\s*([0-9a-f]{64})\s*$"),
]
match = None
for pattern in patterns:
    match = pattern.search(digest_text)
    if match:
        break
if not match:
    print(f"摘要文件中没有找到 {target.name} 的 SHA-256", file=sys.stderr)
    raise SystemExit(2)

expected = match.group(1).lower()
hasher = hashlib.sha256()
with target.open("rb") as handle:
    for block in iter(lambda: handle.read(1024 * 1024), b""):
        hasher.update(block)
actual = hasher.hexdigest()

if actual != expected:
    print(f"SHA-256 不一致：期望 {expected}，实际 {actual}", file=sys.stderr)
    raise SystemExit(3)
print(actual)
