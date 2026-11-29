#!/usr/bin/env python3
"""Optional resident daemon keeping OmniParser v2 + RapidOCR ONNX models warm over a Unix socket."""

import json
import os
import signal
import socket
import sys
import threading

from vision_core import VisionEngine, default_socket_path


def _rss_mb() -> float:
    try:
        with open("/proc/self/status", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("VmRSS:"):
                    return int(line.split()[1]) / 1024.0
    except OSError:
        pass
    return 0.0


def main():
    sock_path = default_socket_path()
    engine = VisionEngine()
    lock = threading.Lock()
    stop_event = threading.Event()

    try:
        engine.preload_all()
    except Exception as exc:
        print(f"[vision-daemon] Failed to preload models: {exc}", file=sys.stderr, flush=True)
        sys.exit(1)

    if os.path.exists(sock_path):
        try:
            os.unlink(sock_path)
        except OSError as exc:
            print(f"[vision-daemon] Failed to remove stale socket {sock_path}: {exc}", file=sys.stderr, flush=True)
            sys.exit(1)

    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(sock_path)
    os.chmod(sock_path, 0o600)
    server.listen(16)
    server.settimeout(0.5)

    def handle_signal(signum, _frame):
        print(f"[vision-daemon] Received signal {signum}, shutting down.", file=sys.stderr, flush=True)
        stop_event.set()

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    print(
        f"[vision-daemon] Ready on {sock_path} (OmniParser v2 + RapidOCR loaded, RSS={_rss_mb():.1f} MB)",
        file=sys.stderr,
        flush=True,
    )

    def handle_client(conn: socket.socket):
        try:
            data = b""
            while b"\n" not in data:
                chunk = conn.recv(65536)
                if not chunk:
                    break
                data += chunk
            raw = data.decode("utf-8", errors="replace").strip()
            if not raw:
                return
            req = json.loads(raw)
            cmd = req.get("cmd")
            if cmd == "ping":
                resp = {"ok": True, "rss_mb": round(_rss_mb(), 1)}
            elif cmd == "detect":
                with lock:
                    regions = engine.detect_regions(
                        image_path=req["image"],
                        min_width=int(req.get("min_width", 72)),
                        min_height=int(req.get("min_height", 48)),
                        min_area=int(req.get("min_area", 6400)),
                        max_width=req.get("max_width"),
                        max_height=req.get("max_height"),
                        conf_thresh=float(req.get("conf", 0.30)),
                        scale=float(req.get("scale", 1.0)),
                        hyprctl_format=bool(req.get("hyprctl", True)),
                    )
                resp = {"ok": True, "regions": regions}
            elif cmd == "ocr":
                with lock:
                    text = engine.recognize_text(req["image"])
                resp = {"ok": True, "text": text}
            else:
                resp = {"ok": False, "error": f"Unknown command: {cmd}"}
        except Exception as exc:
            print(f"[vision-daemon] Request error: {exc}", file=sys.stderr, flush=True)
            resp = {"ok": False, "error": str(exc)}
        try:
            conn.sendall((json.dumps(resp, ensure_ascii=False) + "\n").encode("utf-8"))
        except OSError as exc:
            print(f"[vision-daemon] Failed sending response: {exc}", file=sys.stderr, flush=True)
        finally:
            conn.close()

    try:
        while not stop_event.is_set():
            try:
                conn, _ = server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=handle_client, args=(conn,), daemon=True).start()
    finally:
        server.close()
        if os.path.exists(sock_path):
            try:
                os.unlink(sock_path)
            except OSError:
                pass


if __name__ == "__main__":
    main()
