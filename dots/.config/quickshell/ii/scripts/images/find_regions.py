#!/usr/bin/env python3
"""Detect UI/content regions using OmniParser v2 (ONNX), via resident daemon if running or on-demand."""

import argparse
import json
import os
import socket
import sys

DEFAULT_IMAGE_PATH = "/tmp/quickshell/media/screenshot/image"


def _socket_path() -> str:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir:
        return os.path.join(runtime_dir, "quickshell-vision.sock")
    return f"/tmp/quickshell-vision-{os.getuid()}.sock"


def _try_daemon(payload: dict):
    sock_path = _socket_path()
    if not os.path.exists(sock_path):
        return None
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(5.0)
            s.connect(sock_path)
            s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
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
            return resp["regions"]
        print(f"[find_regions] Vision daemon returned error: {resp.get('error')}", file=sys.stderr)
        return None
    except Exception as exc:
        print(f"[find_regions] Vision daemon unavailable ({exc}); running on-demand.", file=sys.stderr)
        return None


def main():
    parser = argparse.ArgumentParser(description="Find UI/content regions using OmniParser v2 ONNX.")
    parser.add_argument("-i", "--image", default=DEFAULT_IMAGE_PATH, help="Path to input image")
    parser.add_argument("--min-width", type=int, default=72, help="Minimum logical width of detected region")
    parser.add_argument("--min-height", type=int, default=48, help="Minimum logical height of detected region")
    parser.add_argument("--min-area", type=int, default=6400, help="Minimum logical area of detected region")
    parser.add_argument("--max-width", type=int, help="Maximum logical width of detected region")
    parser.add_argument("--max-height", type=int, help="Maximum logical height of detected region")
    parser.add_argument("--conf", type=float, default=0.30, help="Confidence threshold (0..1)")
    parser.add_argument("--scale", type=float, default=1.0, help="Monitor scale factor (physical / logical)")
    parser.add_argument("--single", action="store_true", help="Only output the largest detected region")
    parser.add_argument("--hyprctl", action="store_true", help='Output {"at": [x, y], "size": [w, h]} format')
    args = parser.parse_args()

    payload = {
        "cmd": "detect",
        "image": args.image,
        "min_width": args.min_width,
        "min_height": args.min_height,
        "min_area": args.min_area,
        "max_width": args.max_width,
        "max_height": args.max_height,
        "conf": args.conf,
        "scale": args.scale,
        "hyprctl": args.hyprctl,
    }

    regions = _try_daemon(payload)
    if regions is None:
        from vision_core import VisionEngine
        engine = VisionEngine()
        regions = engine.detect_regions(
            image_path=args.image,
            min_width=args.min_width,
            min_height=args.min_height,
            min_area=args.min_area,
            max_width=args.max_width,
            max_height=args.max_height,
            conf_thresh=args.conf,
            scale=args.scale,
            hyprctl_format=args.hyprctl,
        )

    if args.single and regions:
        if args.hyprctl:
            regions = [max(regions, key=lambda r: r["size"][0] * r["size"][1])]
        else:
            regions = [max(regions, key=lambda r: r["width"] * r["height"])]

    print(json.dumps(regions))


if __name__ == "__main__":
    main()
