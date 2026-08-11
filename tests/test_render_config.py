import base64
import hashlib
import json
import os
import pathlib
import subprocess
import sys
import time
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]
RUN_ROOT = ROOT / "build" / "test-runs" / f"{int(time.time() * 1000)}-{os.getpid()}"
RUN_ROOT.mkdir(parents=True, exist_ok=False)


class RenderConfigTests(unittest.TestCase):
    def run_python(self, script: str, *arguments: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(ROOT / "scripts" / script), *arguments],
            check=True,
            capture_output=True,
            text=True,
        )

    def test_vless_reality_config_and_share_link(self) -> None:
        config_path = RUN_ROOT / "vless.json"
        share_path = RUN_ROOT / "vless.txt"
        self.run_python(
            "render_config.py",
            "--protocol",
            "vless-reality",
            "--address",
            "203.0.113.10",
            "--port",
            "443",
            "--uuid",
            "068a6f5d-d321-429b-9aa3-73c0cd8efc41",
            "--remark",
            "测试节点",
            "--private-key",
            "private-example",
            "--public-key",
            "public-example",
            "--short-id",
            "0123456789abcdef",
            "--server-name",
            "www.apple.com",
            "--target",
            "www.apple.com:443",
            "--config-output",
            str(config_path),
            "--share-output",
            str(share_path),
        )
        config = json.loads(config_path.read_text(encoding="utf-8"))
        inbound = config["inbounds"][0]
        self.assertEqual(inbound["protocol"], "vless")
        self.assertEqual(inbound["streamSettings"]["network"], "raw")
        self.assertEqual(inbound["streamSettings"]["security"], "reality")
        reality = inbound["streamSettings"]["realitySettings"]
        self.assertEqual(reality["target"], "www.apple.com:443")
        self.assertEqual(reality["serverNames"], ["www.apple.com"])
        share = share_path.read_text(encoding="utf-8").strip()
        self.assertTrue(share.startswith("vless://068a6f5d-"))
        self.assertIn("security=reality", share)
        self.assertIn("pbk=public-example", share)
        self.assertIn("sid=0123456789abcdef", share)

    def test_vmess_share_link_is_valid_json(self) -> None:
        config_path = RUN_ROOT / "vmess.json"
        share_path = RUN_ROOT / "vmess.txt"
        self.run_python(
            "render_config.py",
            "--protocol",
            "vmess-ws",
            "--address",
            "203.0.113.20",
            "--port",
            "8080",
            "--uuid",
            "35a5df0d-d4de-4472-a98a-33fa7414ad56",
            "--remark",
            "VMess 测试",
            "--ws-path",
            "/ray",
            "--config-output",
            str(config_path),
            "--share-output",
            str(share_path),
        )
        config = json.loads(config_path.read_text(encoding="utf-8"))
        self.assertEqual(config["inbounds"][0]["protocol"], "vmess")
        self.assertEqual(config["inbounds"][0]["streamSettings"]["wsSettings"]["path"], "/ray")
        encoded = share_path.read_text(encoding="utf-8").strip().removeprefix("vmess://")
        encoded += "=" * (-len(encoded) % 4)
        payload = json.loads(base64.urlsafe_b64decode(encoded).decode("utf-8"))
        self.assertEqual(payload["add"], "203.0.113.20")
        self.assertEqual(payload["path"], "/ray")

    def test_x25519_parser_supports_new_xray_label(self) -> None:
        source = RUN_ROOT / "x25519.txt"
        output = RUN_ROOT / "x25519.json"
        source.write_text(
            "PrivateKey: private-value\n"
            "Password (PublicKey): public-value\n"
            "Hash32: hash-value\n",
            encoding="utf-8",
        )
        self.run_python("parse_x25519.py", "--input", str(source), "--output", str(output))
        parsed = json.loads(output.read_text(encoding="utf-8"))
        self.assertEqual(parsed["private_key"], "private-value")
        self.assertEqual(parsed["public_key"], "public-value")

    def test_digest_verification(self) -> None:
        payload = RUN_ROOT / "Xray-linux-64.zip"
        digest = RUN_ROOT / "Xray-linux-64.zip.dgst"
        payload.write_bytes(b"verified payload")
        expected = hashlib.sha256(payload.read_bytes()).hexdigest()
        digest.write_text(f"{expected}  {payload.name}\n", encoding="utf-8")
        result = self.run_python(
            "verify_sha256.py", "--file", str(payload), "--digest", str(digest)
        )
        self.assertEqual(result.stdout.strip(), expected)

    def test_official_xray_sidecar_digest_format(self) -> None:
        payload = RUN_ROOT / "Xray-linux-64-official.zip"
        digest = RUN_ROOT / "Xray-linux-64-official.zip.dgst"
        payload.write_bytes(b"official sidecar format")
        expected = hashlib.sha256(payload.read_bytes()).hexdigest()
        digest.write_text(
            "MD5= 00000000000000000000000000000000\n"
            f"SHA2-256= {expected}\n"
            "SHA2-512= " + "0" * 128 + "\n",
            encoding="utf-8",
        )
        result = self.run_python(
            "verify_sha256.py", "--file", str(payload), "--digest", str(digest)
        )
        self.assertEqual(result.stdout.strip(), expected)


if __name__ == "__main__":
    unittest.main()
