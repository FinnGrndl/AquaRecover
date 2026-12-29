"""Writes the trained weights into the Dart and Swift sources."""
import base64
import struct
import sys
from pathlib import Path

import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[2]
TENSORS = [
    "mu", "sd", "e1.weight", "e1.bias", "e2.weight", "e2.bias",
    "p1.weight", "p1.bias", "p2.weight", "p2.bias", "p3.weight", "p3.bias",
]
SWIFT_MARK = (
    "\n/// Written by tool/water_model/export.py, the same bytes as\n"
    "/// water_colour_weights.dart.\n"
)


def encode(state):
    """Each tensor as a float32 scale followed by int16 values."""
    out = b""
    for name in TENSORS:
        values = state[name].numpy().astype(np.float64).ravel()
        scale = np.float32(max(np.abs(values).max(), 1e-9) / 32767)
        quantized = np.clip(np.round(values / float(scale)), -32767, 32767)
        out += struct.pack("<f", scale) + quantized.astype("<i2").tobytes()
    return base64.b64encode(out).decode()


def main(work):
    text = encode(torch.load(work / "model.pt", weights_only=True))
    lines = [text[i:i + 76] for i in range(0, len(text), 76)]
    (ROOT / "lib/core/processing/water_colour_weights.dart").write_text(
        "// Written by tool/water_model/export.py. Do not edit.\n\n"
        "/// Weights of `WaterColourModel`, trained on simulated dives.\n"
        "const waterColourWeights =\n"
        + "\n".join(f"    '{line}'" for line in lines) + ";\n")
    for runner in ("platform_overrides/ios", "platform_overrides/macos", "ios", "macos"):
        path = ROOT / runner / "Runner/WaterColourModel.swift"
        source = path.read_text().split(SWIFT_MARK)[0]
        path.write_text(
            source + SWIFT_MARK + 'private let waterColourWeights = """\n'
            + "\n".join(lines) + '\n"""\n')


if __name__ == "__main__":
    main(Path(sys.argv[1]))
