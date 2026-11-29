#!/usr/bin/env python3
"""Recognize text in a cropped screenshot using RapidOCR (ONNX), via resident daemon if running or on-demand."""

import argparse
import json
import os
import socket
import sys


def _socket_path() -> str:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir:
        return os.path.join(runtime_dir, "quickshell-vision.sock")
    return f"/tmp/quickshell-vision-{os.getuid()}.sock"


def _try_daemon(image_path: str):
    sock_path = _socket_path()
    if not os.path.exists(sock_path):
        return None
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(15.0)
            s.connect(sock_path)
            s.sendall((json.dumps({"cmd": "ocr", "image": image_path}) + "\n").encode("utf-8"))
            chunks = []
            while True:
                chunk = s.recv(65536)
                if not chunk:
                    break
                chunks.append(chunk)
                if b"\n" in chunk:
                    break
        resp = json.loads(b"".join(chunks).decode("utf-8").strip())
        if resp.get("ok"):
            return resp["text"]
        print(f"[ocr_image] Vision daemon returned error: {resp.get('error')}", file=sys.stderr)
        return None
    except Exception as exc:
        print(f"[ocr_image] Vision daemon unavailable ({exc}); running on-demand.", file=sys.stderr)
        return None


def main():
    parser = argparse.ArgumentParser(description="Recognize text in an image using RapidOCR ONNX.")
    parser.add_argument("-i", "--image", required=True, help="Path to input image")
    args = parser.parse_args()

    text = _try_daemon(args.image)
    if text is None:
        from vision_core import VisionEngine
        engine = VisionEngine()
        text = engine.recognize_text(args.image)

    sys.stdout.write(text)
    if text:
        sys.stdout.write("\n")


if __name__ == "__main__":
    main()
