#!/usr/bin/env python3
"""Unified local ONNX vision engine for OmniParser v2 region detection and RapidOCR."""

import os
import cv2
import numpy as np


def default_socket_path() -> str:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir:
        return os.path.join(runtime_dir, "quickshell-vision.sock")
    return f"/tmp/quickshell-vision-{os.getuid()}.sock"


def default_model_path() -> str:
    state_home = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(state_home, "quickshell", "models", "omniparser_v2_icon_detect.onnx")


def _letterbox(img: np.ndarray, new_shape=(640, 640), color=(114, 114, 114)):
    h, w = img.shape[:2]
    r = min(new_shape[0] / h, new_shape[1] / w)
    new_unpad = (int(round(w * r)), int(round(h * r)))
    dw = (new_shape[1] - new_unpad[0]) / 2.0
    dh = (new_shape[0] - new_unpad[1]) / 2.0
    resized = cv2.resize(img, new_unpad, interpolation=cv2.INTER_LINEAR)
    top, bottom = int(round(dh - 0.1)), int(round(dh + 0.1))
    left, right = int(round(dw - 0.1)), int(round(dw + 0.1))
    padded = cv2.copyMakeBorder(resized, top, bottom, left, right, cv2.BORDER_CONSTANT, value=color)
    return padded, r, dw, dh


def _nms_boxes(boxes: np.ndarray, scores: np.ndarray, iou_thresh: float = 0.55):
    if len(boxes) == 0:
        return []
    x1, y1, x2, y2 = boxes[:, 0], boxes[:, 1], boxes[:, 2], boxes[:, 3]
    areas = np.maximum(0.0, x2 - x1) * np.maximum(0.0, y2 - y1)
    order = scores.argsort()[::-1]
    keep = []
    while order.size > 0:
        i = order[0]
        keep.append(int(i))
        xx1 = np.maximum(x1[i], x1[order[1:]])
        yy1 = np.maximum(y1[i], y1[order[1:]])
        xx2 = np.minimum(x2[i], x2[order[1:]])
        yy2 = np.minimum(y2[i], y2[order[1:]])
        inter = np.maximum(0.0, xx2 - xx1) * np.maximum(0.0, yy2 - yy1)
        union = areas[i] + areas[order[1:]] - inter + 1e-6
        iou = inter / union
        # Also suppress near-duplicate boxes where one almost completely covers a same-scale sibling
        min_area = np.minimum(areas[i], areas[order[1:]]) + 1e-6
        max_area = np.maximum(areas[i], areas[order[1:]]) + 1e-6
        containment = inter / min_area
        area_ratio = min_area / max_area
        duplicate = (iou > iou_thresh) | ((containment > 0.88) & (area_ratio > 0.78))
        inds = np.where(~duplicate)[0]
        order = order[inds + 1]
    return keep


def _sort_ocr_lines(results) -> str:
    if not results:
        return ""
    items = []
    for entry in results:
        poly, text = entry[0], str(entry[1]).strip()
        if not text:
            continue
        xs = [pt[0] for pt in poly]
        ys = [pt[1] for pt in poly]
        min_x, max_x = min(xs), max(xs)
        min_y, max_y = min(ys), max(ys)
        items.append({
            "text": text,
            "x": min_x,
            "cy": (min_y + max_y) / 2.0,
            "h": max(1.0, max_y - min_y),
        })
    if not items:
        return ""

    items.sort(key=lambda it: (it["cy"], it["x"]))
    lines = []
    current_line = [items[0]]
    for it in items[1:]:
        ref = current_line[-1]
        if abs(it["cy"] - ref["cy"]) <= 0.55 * min(it["h"], ref["h"]):
            current_line.append(it)
        else:
            current_line.sort(key=lambda e: e["x"])
            lines.append(" ".join(e["text"] for e in current_line))
            current_line = [it]
    current_line.sort(key=lambda e: e["x"])
    lines.append(" ".join(e["text"] for e in current_line))
    return "\n".join(lines)


class VisionEngine:
    def __init__(self, model_path: str | None = None, num_threads: int = 4):
        self.model_path = model_path or default_model_path()
        self.num_threads = max(1, min(num_threads, os.cpu_count() or 4))
        self._omni_session = None
        self._ocr_engine = None

    def ensure_detector(self):
        if self._omni_session is not None:
            return self._omni_session
        if not os.path.isfile(self.model_path):
            raise FileNotFoundError(f"OmniParser v2 ONNX model not found at {self.model_path}")
        import onnxruntime as ort
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = self.num_threads
        opts.inter_op_num_threads = 1
        self._omni_session = ort.InferenceSession(
            self.model_path,
            sess_options=opts,
            providers=["CPUExecutionProvider"],
        )
        return self._omni_session

    def ensure_ocr(self):
        if self._ocr_engine is not None:
            return self._ocr_engine
        from rapidocr_onnxruntime import RapidOCR
        self._ocr_engine = RapidOCR(
            det_use_cuda=False,
            cls_use_cuda=False,
            rec_use_cuda=False,
            use_cls=False,
            intra_op_num_threads=self.num_threads,
        )
        return self._ocr_engine

    def preload_all(self):
        self.ensure_detector()
        self.ensure_ocr()

    def detect_regions(
        self,
        image_path: str,
        min_width: int = 72,
        min_height: int = 48,
        min_area: int = 6400,
        max_width: int | None = None,
        max_height: int | None = None,
        conf_thresh: float = 0.30,
        iou_thresh: float = 0.55,
        scale: float = 1.0,
        hyprctl_format: bool = True,
    ):
        img_bgr = cv2.imread(image_path)
        if img_bgr is None:
            raise RuntimeError(f"Could not read image: {image_path}")

        session = self.ensure_detector()
        inp = session.get_inputs()[0]
        in_h, in_w = int(inp.shape[2]), int(inp.shape[3])
        padded, r, dw, dh = _letterbox(img_bgr, (in_h, in_w))
        rgb = cv2.cvtColor(padded, cv2.COLOR_BGR2RGB)
        blob = np.transpose(rgb.astype(np.float32) / 255.0, (2, 0, 1))[None, ...]

        out = session.run(None, {inp.name: blob})[0]
        if out.ndim == 3 and out.shape[1] < out.shape[2]:
            preds = out[0].T
        elif out.ndim == 3:
            preds = out[0]
        else:
            preds = out

        if preds.shape[1] == 5:
            cx, cy, bw, bh, conf = preds[:, 0], preds[:, 1], preds[:, 2], preds[:, 3], preds[:, 4]
        else:
            cx, cy, bw, bh = preds[:, 0], preds[:, 1], preds[:, 2], preds[:, 3]
            conf = preds[:, 4:].max(axis=1)

        mask = conf >= conf_thresh
        if not np.any(mask):
            return []

        cx, cy, bw, bh, conf = cx[mask], cy[mask], bw[mask], bh[mask], conf[mask]
        inv_scale = 1.0 / max(0.1, float(scale))
        orig_h, orig_w = img_bgr.shape[:2]
        logical_w = orig_w * inv_scale
        logical_h = orig_h * inv_scale

        x1 = np.clip((cx - bw / 2.0 - dw) / r * inv_scale, 0.0, logical_w)
        y1 = np.clip((cy - bh / 2.0 - dh) / r * inv_scale, 0.0, logical_h)
        x2 = np.clip((cx + bw / 2.0 - dw) / r * inv_scale, 0.0, logical_w)
        y2 = np.clip((cy + bh / 2.0 - dh) / r * inv_scale, 0.0, logical_h)

        w = x2 - x1
        h = y2 - y1
        area = w * h
        aspect = np.maximum(w / np.maximum(h, 1.0), h / np.maximum(w, 1.0))

        # Smart small-element & sliver filtering so tiny icons/toolbar noise don't clutter snapping
        valid = (w >= min_width) & (h >= min_height) & (area >= min_area) & (aspect <= 12.0)
        if max_width is not None:
            valid &= (w <= max_width)
        if max_height is not None:
            valid &= (h <= max_height)
        # Skip full-screen captures
        valid &= ~((w >= logical_w * 0.96) & (h >= logical_h * 0.96))

        if not np.any(valid):
            return []

        boxes = np.stack([x1[valid], y1[valid], x2[valid], y2[valid]], axis=1)
        scores = conf[valid]
        keep = _nms_boxes(boxes, scores, iou_thresh=iou_thresh)

        regions = []
        for idx in keep:
            bx1, by1, bx2, by2 = boxes[idx]
            rx = int(round(bx1))
            ry = int(round(by1))
            rw = int(round(bx2 - bx1))
            rh = int(round(by2 - by1))
            if rw < min_width or rh < min_height:
                continue
            regions.append({
                "x": rx,
                "y": ry,
                "width": rw,
                "height": rh,
                "score": round(float(scores[idx]), 3),
            })

        # Sort smallest-area first so hover hit-testing naturally picks the most specific element
        regions.sort(key=lambda reg: reg["width"] * reg["height"])

        if hyprctl_format:
            return [{"at": [reg["x"], reg["y"]], "size": [reg["width"], reg["height"]]} for reg in regions]
        return regions

    def recognize_text(self, image_path: str) -> str:
        img_bgr = cv2.imread(image_path)
        if img_bgr is None:
            raise RuntimeError(f"Could not read image: {image_path}")
        ocr = self.ensure_ocr()
        results, _ = ocr(img_bgr, use_cls=False)
        return _sort_ocr_lines(results)
