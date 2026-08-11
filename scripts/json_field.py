#!/usr/bin/env python3
import argparse
import json
import pathlib


parser = argparse.ArgumentParser(description="读取 JSON 顶层字段")
parser.add_argument("file")
parser.add_argument("field")
args = parser.parse_args()

data = json.loads(pathlib.Path(args.file).read_text(encoding="utf-8"))
value = data[args.field]
if isinstance(value, (dict, list)):
    print(json.dumps(value, ensure_ascii=False, separators=(",", ":")))
elif value is None:
    print("")
else:
    print(value)
