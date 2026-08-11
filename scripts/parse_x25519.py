#!/usr/bin/env python3
import argparse
import json
import os
import pathlib
import re
import sys


parser = argparse.ArgumentParser(description="解析 Xray x25519 输出")
parser.add_argument("--input", required=True)
parser.add_argument("--output", required=True)
args = parser.parse_args()

text = pathlib.Path(args.input).read_text(encoding="utf-8", errors="replace")
private_match = re.search(r"(?m)^PrivateKey:\s*(\S+)\s*$", text)
public_match = re.search(
    r"(?m)^(?:Password \(PublicKey\)|PublicKey):\s*(\S+)\s*$", text
)
hash_match = re.search(r"(?m)^Hash32:\s*(\S+)\s*$", text)
if not private_match or not public_match:
    print("无法从 x25519 输出中识别私钥和公钥。", file=sys.stderr)
    raise SystemExit(2)

output = pathlib.Path(args.output)
flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL
descriptor = os.open(output, flags, 0o600)
with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
    json.dump(
        {
            "private_key": private_match.group(1),
            "public_key": public_match.group(1),
            "hash32": hash_match.group(1) if hash_match else None,
        },
        handle,
        ensure_ascii=False,
        indent=2,
    )
    handle.write("\n")
