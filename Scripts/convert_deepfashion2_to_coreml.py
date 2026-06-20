#!/usr/bin/env python3
"""
convert_deepfashion2_to_coreml.py
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Converts a DeepFashion2 semantic-segmentation model to a Core ML package
ready to drop into the DressingRoom Xcode project.

Supported source architectures
────────────────────────────────
  A) SegFormer (HuggingFace Transformers)   --arch segformer
  B) YOLOv8-seg (Ultralytics)               --arch yolov8

Output
───────
  DeepFashion2Seg.mlpackage
  → Add to DressingRoom.xcodeproj › DressingRoom target › Copy Bundle Resources

Requirements
─────────────
  pip install coremltools torch torchvision transformers pillow numpy
  # For YOLOv8 only:
  pip install ultralytics

Expected model interface in iOS (DressingRoom/Core/ML/DeepFashion2Model.swift)
───────────────────────────────────────────────────────────────────────────────
  Input  : "input_image"  — RGB image (VNCoreMLRequest auto-resizes to INPUT_SIZE)
  Output : "outputMask"   — Float32 MultiArray [numCategories, H, W]
                            OR CVPixelBuffer (per-pixel class index, 0 = background)

DeepFashion2 category order (0-indexed, background excluded)
─────────────────────────────────────────────────────────────
  0  short sleeve top        7  trousers
  1  long sleeve top         8  skirt
  2  short sleeve outwear    9  short sleeve dress
  3  long sleeve outwear    10  long sleeve dress
  4  vest                   11  vest dress
  5  sling                  12  sling dress
  6  shorts
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

# ---------------------------------------------------------------------------
# Shared constants
# ---------------------------------------------------------------------------

INPUT_SIZE = 512       # Spatial resolution (H = W)
OUTPUT_NAME = "DeepFashion2Seg.mlpackage"

CATEGORIES = [
    "short sleeve top", "long sleeve top", "short sleeve outwear",
    "long sleeve outwear", "vest", "sling", "shorts", "trousers", "skirt",
    "short sleeve dress", "long sleeve dress", "vest dress", "sling dress",
]

# ImageNet normalisation (mean/std used by most fashion backbones).
IMAGENET_MEAN = [0.485, 0.456, 0.406]
IMAGENET_STD  = [0.229, 0.224, 0.225]


# ══════════════════════════════════════════════════════════════════════════════
# Option A — SegFormer / HuggingFace
# ══════════════════════════════════════════════════════════════════════════════

def convert_segformer(model_id_or_path: str) -> str:
    """
    Converts any HuggingFace SegFormer (or compatible) model whose output
    matches (batch, num_classes, H/4, W/4) logits (standard SegFormer head).

    Typical usage
    ─────────────
    Fine-tune a SegFormer on DeepFashion2 segmentation masks, upload to
    HuggingFace, then:

        python convert_deepfashion2_to_coreml.py \\
            --arch segformer \\
            --model nvidia/segformer-b2-finetuned-ade-512-512

    (Replace with your DeepFashion2-specific checkpoint.)
    """
    import torch
    import coremltools as ct
    from transformers import SegformerForSemanticSegmentation

    print(f"[SegFormer] Loading '{model_id_or_path}' …")
    hf_model = SegformerForSemanticSegmentation.from_pretrained(model_id_or_path)
    hf_model.eval()

    # Wrap to (a) accept a plain tensor and (b) upsample to INPUT_SIZE.
    class SegFormerWrapper(torch.nn.Module):
        def __init__(self, m: SegformerForSemanticSegmentation):
            super().__init__()
            self.m = m

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            logits = self.m(pixel_values=x).logits        # [1, C, H/4, W/4]
            return torch.nn.functional.interpolate(
                logits,
                size=(INPUT_SIZE, INPUT_SIZE),
                mode="bilinear",
                align_corners=False,
            )                                              # [1, C, H, W]

    wrapper = SegFormerWrapper(hf_model).eval()
    example = torch.zeros(1, 3, INPUT_SIZE, INPUT_SIZE)
    traced  = torch.jit.trace(wrapper, example)

    return _export_to_coreml(traced, num_classes=hf_model.config.num_labels)


# ══════════════════════════════════════════════════════════════════════════════
# Option B — YOLOv8-seg (Ultralytics)
# ══════════════════════════════════════════════════════════════════════════════

def convert_yolov8(model_path: str) -> str:
    """
    Exports a YOLOv8-seg model (trained on DeepFashion2) to Core ML.
    Ultralytics handles the Core ML conversion internally.

    Typical usage
    ─────────────
        # 1. Train on DeepFashion2 (or download pre-trained weights):
        #    yolo segment train data=deepfashion2.yaml model=yolov8n-seg.pt epochs=100

        # 2. Convert:
        python convert_deepfashion2_to_coreml.py \\
            --arch yolov8 \\
            --model runs/segment/train/weights/best.pt

    Note: YOLOv8 produces an instance-segmentation model, not a semantic
    one.  The iOS app's parser (Path A / Path B) expects a semantic output.
    Consider exporting a custom post-processing layer that converts instance
    masks to a per-class probability map before using this path with DressingRoom.
    """
    try:
        from ultralytics import YOLO
    except ImportError:
        sys.exit("Install Ultralytics first:  pip install ultralytics")

    print(f"[YOLOv8] Exporting '{model_path}' to Core ML …")
    model = YOLO(model_path)
    # Ultralytics writes <stem>.mlpackage next to the weights file.
    model.export(format="coreml", imgsz=INPUT_SIZE, nms=True, half=False)
    out = Path(model_path).with_suffix(".mlpackage")
    print(f"[YOLOv8] Exported → {out}")
    print(f"Rename to '{OUTPUT_NAME}' then add to the Xcode project.")
    return str(out)


# ══════════════════════════════════════════════════════════════════════════════
# Core ML export (SegFormer path)
# ══════════════════════════════════════════════════════════════════════════════

def _export_to_coreml(traced_model, num_classes: int) -> str:
    import coremltools as ct

    # Per-channel normalisation: scale = 1/(255·σ), bias = -μ/σ
    scale = 1.0 / (255.0 * float(np.mean(IMAGENET_STD)))
    bias  = [-m / s for m, s in zip(IMAGENET_MEAN, IMAGENET_STD)]

    print(f"[coremltools] Converting (num_classes={num_classes}) …")
    cml = ct.convert(
        traced_model,
        inputs=[
            ct.ImageType(
                name="input_image",
                shape=ct.Shape(shape=(1, 3, INPUT_SIZE, INPUT_SIZE)),
                scale=scale,
                bias=bias,
                color_layout=ct.colorlayout.RGB,
            )
        ],
        outputs=[
            ct.TensorType(name="outputMask", dtype=np.float32)
        ],
        minimum_deployment_target=ct.target.iOS17,
        compute_units=ct.ComputeUnit.ALL,
    )

    # Embed metadata so the iOS app can verify at runtime.
    cml.short_description = "DeepFashion2 clothing segmentation"
    cml.author            = "DressingRoom"
    cml.version           = "1.0"
    cml.user_defined_metadata["df2_categories"] = ",".join(CATEGORIES)
    cml.user_defined_metadata["input_size"]     = str(INPUT_SIZE)
    cml.user_defined_metadata["num_classes"]    = str(num_classes)

    cml.save(OUTPUT_NAME)
    print(f"[coremltools] Saved → {OUTPUT_NAME}")
    return OUTPUT_NAME


# ══════════════════════════════════════════════════════════════════════════════
# Validation
# ══════════════════════════════════════════════════════════════════════════════

def validate(mlpackage_path: str) -> None:
    """
    Runs a forward pass on a random image to confirm shapes and value ranges.
    """
    import coremltools as ct
    from PIL import Image as PILImage

    print(f"[validate] Loading '{mlpackage_path}' …")
    model = ct.models.MLModel(mlpackage_path)

    dummy = PILImage.fromarray(
        np.random.randint(0, 255, (INPUT_SIZE, INPUT_SIZE, 3), dtype=np.uint8)
    )
    result = model.predict({"input_image": dummy})

    print("[validate] Output summary:")
    for key, value in result.items():
        arr = np.array(value)
        print(f"  {key:20s} shape={arr.shape}  dtype={arr.dtype}"
              f"  min={arr.min():.4f}  max={arr.max():.4f}")

    # Quick sanity: output should have 13 or 14 class channels.
    first_arr = np.array(next(iter(result.values())))
    if first_arr.ndim == 3:
        c = first_arr.shape[0]
        expected = len(CATEGORIES)
        if c not in (expected, expected + 1):
            print(f"  ⚠️  Expected {expected} or {expected+1} classes, got {c}.")
        else:
            print(f"  ✅  Class count looks correct ({c} channels).")
    print("[validate] Done.")


# ══════════════════════════════════════════════════════════════════════════════
# CLI
# ══════════════════════════════════════════════════════════════════════════════

def main() -> None:
    parser = argparse.ArgumentParser(
        description="Convert a DeepFashion2 segmentation model to Core ML.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=__doc__,
    )
    parser.add_argument(
        "--arch", choices=["segformer", "yolov8"], default="segformer",
        help="Source architecture (default: segformer)"
    )
    parser.add_argument(
        "--model", required=True,
        help="Path to .pt weights OR HuggingFace model ID"
    )
    parser.add_argument(
        "--validate", action="store_true",
        help="Run a forward pass on the exported model to verify shapes"
    )
    args = parser.parse_args()

    if args.arch == "segformer":
        out = convert_segformer(args.model)
    else:
        out = convert_yolov8(args.model)

    if args.validate and out and Path(out).exists():
        validate(out)

    print()
    print("Next steps:")
    print(f"  1. Drag {OUTPUT_NAME} into Xcode")
    print("  2. Add it to the DressingRoom target (Copy Bundle Resources)")
    print("  3. Build and run — DeepFashion2SegmentationService picks it up automatically")


if __name__ == "__main__":
    main()
