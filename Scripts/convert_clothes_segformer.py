#!/usr/bin/env python3
"""
convert_clothes_segformer.py
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Converts the off-the-shelf clothes-segmentation SegFormer
`mattmdjaga/segformer_b2_clothes` (ATR label set, 18 classes) into a Core ML
package that runs in the iOS Simulator and on device.

Why this instead of convert_deepfashion2_to_coreml.py?
──────────────────────────────────────────────────────
A model trained on DeepFashion2 isn't publicly available as a drop-in
checkpoint — it needs the dataset + GPU training.  This SegFormer is a single
download, purpose-built for clothing/human parsing, and works great for
"cut out the garment".  The iOS parser (DeepFashion2Model.swift) is adapted to
this model's class-index output.

Output contract (matches DeepFashion2Model.swift)
─────────────────────────────────────────────────
  Input  : "input_image" — RGB image, fixed 512×512
           Core ML scales the pixel range by 1/255; ImageNet mean/std
           normalisation is baked INTO the traced graph (exact, per-channel).
  Output : "outputMask"  — Float32 MultiArray, shape [512, 512]
           Each value is an ARGMAX class index (0 = background, 1–17 = parts).

ATR label set (mattmdjaga/segformer_b2_clothes)
───────────────────────────────────────────────
  0 Background   5 Skirt        10 Right-shoe   15 Right-arm
  1 Hat          6 Pants        11 Face         16 Bag
  2 Hair         7 Dress        12 Left-leg     17 Scarf
  3 Sunglasses   8 Belt         13 Right-leg
  4 Upper-clothes 9 Left-shoe   14 Left-arm

Usage
─────
  .venv/bin/python convert_clothes_segformer.py
  .venv/bin/python convert_clothes_segformer.py --validate
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np

INPUT_SIZE = 512
MODEL_ID = "mattmdjaga/segformer_b2_clothes"
OUTPUT_NAME = "DeepFashion2Seg.mlpackage"  # name the iOS bundle resource expects

IMAGENET_MEAN = [0.485, 0.456, 0.406]
IMAGENET_STD = [0.229, 0.224, 0.225]


def convert() -> str:
    import torch
    import coremltools as ct
    from transformers import SegformerForSemanticSegmentation

    print(f"[load] {MODEL_ID} …")
    hf_model = SegformerForSemanticSegmentation.from_pretrained(MODEL_ID)
    hf_model.eval()
    num_classes = hf_model.config.num_labels
    print(f"[load] num_labels = {num_classes}")

    class Wrapper(torch.nn.Module):
        """Accepts a [0,1] RGB tensor, bakes in normalisation, returns a
        [H, W] argmax class-index map at full INPUT_SIZE resolution."""

        def __init__(self, m: SegformerForSemanticSegmentation):
            super().__init__()
            self.m = m
            self.register_buffer("mean", torch.tensor(IMAGENET_MEAN).view(1, 3, 1, 1))
            self.register_buffer("std", torch.tensor(IMAGENET_STD).view(1, 3, 1, 1))

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            x = (x - self.mean) / self.std
            logits = self.m(pixel_values=x).logits          # [1, C, H/4, W/4]
            up = torch.nn.functional.interpolate(
                logits, size=(INPUT_SIZE, INPUT_SIZE),
                mode="bilinear", align_corners=False,
            )                                                # [1, C, H, W]
            idx = up.argmax(dim=1).to(torch.float32)         # [1, H, W]
            return idx[0]                                    # [H, W]

    wrapper = Wrapper(hf_model).eval()
    example = torch.rand(1, 3, INPUT_SIZE, INPUT_SIZE)
    with torch.no_grad():
        traced = torch.jit.trace(wrapper, example)

    print("[coremltools] converting …")
    cml = ct.convert(
        traced,
        inputs=[
            ct.ImageType(
                name="input_image",
                shape=(1, 3, INPUT_SIZE, INPUT_SIZE),
                scale=1.0 / 255.0,            # → [0,1]; mean/std handled in-graph
                bias=[0.0, 0.0, 0.0],
                color_layout=ct.colorlayout.RGB,
            )
        ],
        outputs=[ct.TensorType(name="outputMask", dtype=np.float32)],
        minimum_deployment_target=ct.target.iOS17,
        compute_units=ct.ComputeUnit.ALL,
    )

    cml.short_description = "Clothes segmentation (segformer_b2_clothes, ATR labels)"
    cml.author = "DressingRoom"
    cml.version = "1.0"
    cml.user_defined_metadata["label_set"] = "ATR"
    cml.user_defined_metadata["input_size"] = str(INPUT_SIZE)
    cml.user_defined_metadata["num_classes"] = str(num_classes)

    out = str(Path(__file__).resolve().parent / OUTPUT_NAME)
    cml.save(out)
    print(f"[save] {out}")
    return out


def validate(path: str) -> None:
    import coremltools as ct
    from PIL import Image as PILImage

    print(f"[validate] {path}")
    model = ct.models.MLModel(path)
    dummy = PILImage.fromarray(
        np.random.randint(0, 255, (INPUT_SIZE, INPUT_SIZE, 3), dtype=np.uint8)
    )
    out = model.predict({"input_image": dummy})
    for k, v in out.items():
        arr = np.array(v)
        uniq = np.unique(arr.astype(int))
        print(f"  {k}: shape={arr.shape} dtype={arr.dtype} "
              f"min={arr.min():.1f} max={arr.max():.1f} classes_present={uniq.tolist()}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--validate", action="store_true",
                    help="Run a forward pass on the exported model.")
    args = ap.parse_args()

    out = convert()
    if args.validate and Path(out).exists():
        validate(out)

    print("\nNext steps:")
    print(f"  1. {OUTPUT_NAME} is in Scripts/ — it gets added to the Xcode target.")
    print("  2. Clean build (Cmd+Shift+K) and run in the Simulator.")


if __name__ == "__main__":
    main()
