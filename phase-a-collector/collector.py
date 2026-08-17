"""
Phase A collector: connects to Coinbase Advanced Trade's WebSocket, authenticates
with a JWT built from a CDP API key (Ed25519), subscribes to the `level2` channel
for one or more products, and either prints messages to the console or logs them
to a JSON Lines file.

Usage:
    python collector.py --print                       # A.3: watch raw messages live
    python collector.py --out data/level2.jsonl        # A.5/A.6: log to disk
    python collector.py --out data/level2.jsonl --seconds 7200   # run for ~2 hours

Credential file (--key, default ../cdp_api_key.json relative to this script) is
the raw CDP key JSON as downloaded from portal.cdp.coinbase.com:
    {"name": "organizations/.../apiKeys/...", "privateKey": "<base64>"}
"""

import argparse
import base64
import json
import secrets
import time
from pathlib import Path

import jwt
import websocket
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

WS_URL = "wss://advanced-trade-ws.coinbase.com"
JWT_TTL_SECONDS = 120


def load_key(path: Path) -> tuple[str, Ed25519PrivateKey]:
    data = json.loads(path.read_text())
    key_name = data["name"]
    raw = base64.b64decode(data["privateKey"])
    # CDP exports Ed25519 keys as a 64-byte seed+pubkey blob; only the first
    # 32 bytes (the seed) are needed to reconstruct the private key.
    private_key = Ed25519PrivateKey.from_private_bytes(raw[:32])
    return key_name, private_key


def build_jwt(key_name: str, private_key: Ed25519PrivateKey) -> str:
    now = int(time.time())
    payload = {
        "sub": key_name,
        "iss": "cdp",
        "nbf": now,
        "exp": now + JWT_TTL_SECONDS,
    }
    headers = {"kid": key_name, "nonce": secrets.token_hex()}
    return jwt.encode(payload, private_key, algorithm="EdDSA", headers=headers)


def run(key_path: Path, product_ids: list[str], out_path: Path | None, print_messages: bool, seconds: float | None):
    key_name, private_key = load_key(key_path)
    token = build_jwt(key_name, private_key)

    subscribe_msg = {
        "type": "subscribe",
        "product_ids": product_ids,
        "channel": "level2",
        "jwt": token,
    }

    ws = websocket.create_connection(WS_URL)
    ws.send(json.dumps(subscribe_msg))

    out_file = None
    if out_path is not None:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_file = out_path.open("a", encoding="utf-8")

    count = 0
    start = time.monotonic()
    try:
        while True:
            if seconds is not None and (time.monotonic() - start) >= seconds:
                break
            raw = ws.recv()
            count += 1
            if print_messages:
                print(raw)
            if out_file is not None:
                out_file.write(raw + "\n")
                out_file.flush()
    except KeyboardInterrupt:
        pass
    finally:
        ws.close()
        if out_file is not None:
            out_file.close()
        print(f"\nStopped. Received {count} messages.")


def main():
    parser = argparse.ArgumentParser(description="Coinbase level2 WebSocket collector")
    parser.add_argument("--key", type=Path, default=Path(__file__).parent.parent / "cdp_api_key.json",
                         help="Path to CDP API key JSON file")
    parser.add_argument("--product", action="append", dest="products", default=None,
                         help="Product id to subscribe to (repeatable). Defaults to BTC-USD.")
    parser.add_argument("--out", type=Path, default=None, help="JSON Lines output file")
    parser.add_argument("--print", action="store_true", dest="print_messages", help="Print messages to console")
    parser.add_argument("--seconds", type=float, default=None, help="Stop after this many seconds (default: run until interrupted)")
    args = parser.parse_args()

    products = args.products or ["BTC-USD"]
    run(args.key, products, args.out, args.print_messages, args.seconds)


if __name__ == "__main__":
    main()
