#!/usr/bin/env python3
"""Generate the quirc regression corpus: PNG images + a manifest.

Each image holds one QR code with a known payload. The manifest
(manifest.txt) lists "<filename> <TAB> <payload>" per line; check_corpus.py
runs the built qrtest over the images and verifies every expected payload
is decoded.

Images are committed to the repo so CI needs no Python or encoder. This
script only needs to be re-run when adding cases.

Requires: python 'qrcode' and 'pillow' (see tests/unit/gen_fixtures.py for
the venv setup).

Usage: python3 gen_corpus.py [output_dir]
"""

import os
import sys

import qrcode
from qrcode.constants import (
    ERROR_CORRECT_L, ERROR_CORRECT_M, ERROR_CORRECT_Q, ERROR_CORRECT_H,
)

# (name, payload, ecc, version_or_None, box_size, rotate_degrees, quiet)
CASES = [
    ("numeric_v1", "1234567890", ERROR_CORRECT_M, 1, 8, 0, 4),
    ("alpha_v1", "HELLO WORLD-123", ERROR_CORRECT_M, 1, 8, 0, 4),
    ("byte_v3", "https://github.com/dlbeer/quirc", ERROR_CORRECT_M, 3, 6, 0, 4),
    ("ecc_l", "error correction L", ERROR_CORRECT_L, None, 6, 0, 4),
    ("ecc_h", "error correction H", ERROR_CORRECT_H, None, 6, 0, 4),
    ("ecc_q", "error correction Q", ERROR_CORRECT_Q, None, 6, 0, 4),
    ("byte_v10", "A larger version ten code carrying a longer byte payload "
     "so the pipeline is exercised on bigger grids " + "0123456789" * 3,
     ERROR_CORRECT_M, 10, 5, 0, 4),
    # Mild rotations: robustness against non-axis-aligned codes. quirc is
    # documented to handle rotated/oblique codes, so these must still decode.
    ("rot_10deg", "rotated ten degrees", ERROR_CORRECT_M, None, 10, 10, 8),
    ("rot_25deg", "rotated twenty five", ERROR_CORRECT_Q, None, 10, 25, 8),
    ("rot_45deg", "rotated forty five", ERROR_CORRECT_H, None, 10, 45, 10),
    # Larger quiet zone / smaller modules.
    ("small_modules", "tight modules big quiet zone", ERROR_CORRECT_M, None,
     4, 0, 8),
]


def build(case, out_dir):
    name, payload, ecc, version, box, rotate, quiet = case
    qr = qrcode.QRCode(version=version, error_correction=ecc,
                       box_size=box, border=quiet)
    qr.add_data(payload)
    qr.make(fit=(version is None))
    img = qr.make_image(fill_color="black", back_color="white").convert("L")

    if rotate:
        # expand=True enlarges the canvas; fill the new corners white so
        # the code keeps a clean quiet zone.
        img = img.rotate(rotate, expand=True, fillcolor=255)

    path = os.path.join(out_dir, name + ".png")
    img.save(path)
    return name + ".png", payload


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(
        os.path.abspath(__file__)) or "."
    os.makedirs(os.path.join(out_dir, "images"), exist_ok=True)
    img_dir = os.path.join(out_dir, "images")

    manifest = []
    for case in CASES:
        fname, payload = build(case, img_dir)
        manifest.append((fname, payload))
        sys.stderr.write("wrote %s\n" % fname)

    with open(os.path.join(out_dir, "manifest.txt"), "w") as f:
        f.write("# quirc regression corpus manifest\n")
        f.write("# <image filename> <TAB> <expected decoded payload>\n")
        for fname, payload in manifest:
            assert "\t" not in payload and "\n" not in payload
            f.write("%s\t%s\n" % (fname, payload))

    sys.stderr.write("%d images + manifest written to %s\n"
                     % (len(manifest), out_dir))


if __name__ == "__main__":
    main()
