#!/usr/bin/env python3
import argparse
import json
import os
import pathlib
import re
import sys
import urllib.error
import urllib.request


def main() -> int:
    parser = argparse.ArgumentParser(description="读取 GitHub 最新 Release 的指定资源")
    parser.add_argument("--repo", required=True)
    parser.add_argument("--asset", required=True)
    parser.add_argument("--digest", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    request = urllib.request.Request(
        f"https://api.github.com/repos/{args.repo}/releases/latest",
        headers={"Accept": "application/vnd.github+json", "User-Agent": "v2ray-cn-installer"},
    )
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            release = json.load(response)
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        print(f"无法读取 GitHub Release：{exc}", file=sys.stderr)
        return 2

    version = release.get("tag_name", "")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]*", version):
        print(f"Release 版本名包含不支持的字符：{version!r}", file=sys.stderr)
        return 3

    assets = {item.get("name"): item.get("browser_download_url") for item in release.get("assets", [])}
    asset_url = assets.get(args.asset)
    digest_url = assets.get(args.digest)
    if not asset_url or not digest_url:
        print(
            f"Release {release.get('tag_name', '<unknown>')} 缺少 {args.asset} 或 {args.digest}",
            file=sys.stderr,
        )
        return 3

    output = pathlib.Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "repository": args.repo,
        "version": version,
        "asset_name": args.asset,
        "asset_url": asset_url,
        "digest_name": args.digest,
        "digest_url": digest_url,
        "published_at": release.get("published_at"),
    }
    try:
        descriptor = os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
    except FileExistsError:
        print(f"拒绝覆盖：{output}", file=sys.stderr)
        return 4
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
