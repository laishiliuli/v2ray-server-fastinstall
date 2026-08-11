#!/usr/bin/env python3
import argparse
import base64
import json
import os
import pathlib
import urllib.parse


def write_exclusive(path: pathlib.Path, text: str, mode: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, mode)
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        handle.write(text)


def base_config(inbound: dict) -> dict:
    return {
        "log": {"loglevel": "warning"},
        "inbounds": [inbound],
        "outbounds": [
            {"tag": "direct", "protocol": "freedom"},
            {"tag": "block", "protocol": "blackhole"},
        ],
    }


def render_vless(args: argparse.Namespace) -> tuple[dict, str]:
    inbound = {
        "tag": "vless-reality-in",
        "listen": "0.0.0.0",
        "port": args.port,
        "protocol": "vless",
        "settings": {
            "clients": [{"id": args.uuid, "flow": "xtls-rprx-vision", "email": "default@v2ray-cn"}],
            "decryption": "none",
        },
        "streamSettings": {
            "network": "raw",
            "security": "reality",
            "realitySettings": {
                "show": False,
                "target": args.target,
                "xver": 0,
                "serverNames": [args.server_name],
                "privateKey": args.private_key,
                "shortIds": [args.short_id],
            },
        },
        "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"], "routeOnly": True},
    }
    query = urllib.parse.urlencode(
        {
            "encryption": "none",
            "flow": "xtls-rprx-vision",
            "security": "reality",
            "sni": args.server_name,
            "fp": "chrome",
            "pbk": args.public_key,
            "sid": args.short_id,
            "type": "tcp",
            "headerType": "none",
        }
    )
    share = f"vless://{args.uuid}@{args.address}:{args.port}?{query}#{urllib.parse.quote(args.remark)}"
    return base_config(inbound), share


def render_vmess(args: argparse.Namespace) -> tuple[dict, str]:
    inbound = {
        "tag": "vmess-ws-in",
        "listen": "0.0.0.0",
        "port": args.port,
        "protocol": "vmess",
        "settings": {"clients": [{"id": args.uuid, "alterId": 0, "email": "default@v2ray-cn"}]},
        "streamSettings": {
            "network": "ws",
            "security": "none",
            "wsSettings": {"path": args.ws_path},
        },
        "sniffing": {"enabled": True, "destOverride": ["http", "tls"], "routeOnly": True},
    }
    payload = {
        "v": "2",
        "ps": args.remark,
        "add": args.address,
        "port": str(args.port),
        "id": args.uuid,
        "aid": "0",
        "scy": "auto",
        "net": "ws",
        "type": "none",
        "host": "",
        "path": args.ws_path,
        "tls": "",
        "sni": "",
        "alpn": "",
        "fp": "",
    }
    encoded = base64.urlsafe_b64encode(
        json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    ).decode("ascii").rstrip("=")
    return base_config(inbound), f"vmess://{encoded}"


def main() -> None:
    parser = argparse.ArgumentParser(description="生成 Xray 配置和分享链接")
    parser.add_argument("--protocol", choices=["vless-reality", "vmess-ws"], required=True)
    parser.add_argument("--address", required=True)
    parser.add_argument("--port", required=True, type=int)
    parser.add_argument("--uuid", required=True)
    parser.add_argument("--remark", required=True)
    parser.add_argument("--config-output", required=True)
    parser.add_argument("--share-output", required=True)
    parser.add_argument("--private-key")
    parser.add_argument("--public-key")
    parser.add_argument("--short-id")
    parser.add_argument("--server-name")
    parser.add_argument("--target")
    parser.add_argument("--ws-path")
    args = parser.parse_args()

    if args.protocol == "vless-reality":
        required = [args.private_key, args.public_key, args.short_id, args.server_name, args.target]
        if not all(required):
            parser.error("VLESS REALITY 缺少密钥、Short ID、SNI 或 target")
        config, share = render_vless(args)
    else:
        if not args.ws_path or not args.ws_path.startswith("/"):
            parser.error("VMess WebSocket 路径必须以 / 开头")
        config, share = render_vmess(args)

    write_exclusive(
        pathlib.Path(args.config_output),
        json.dumps(config, ensure_ascii=False, indent=2) + "\n",
        0o640,
    )
    write_exclusive(pathlib.Path(args.share_output), share + "\n", 0o640)


if __name__ == "__main__":
    main()
