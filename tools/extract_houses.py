#!/usr/bin/env python3
# Extract house exteriors from CLT_Houses.png (32px-per-cell source).
# Source: 72x69 tiles. Houses live in rows 0-23. Bounds derived from
# per-tile alpha density (see commentary on each entry).

from pathlib import Path
from PIL import Image
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SRC = Path("/Volumes/ORICO/Downloads/Craftland/Craftland Town/32x32/CLT_Houses.png")
OUT_DIR = ROOT / "assets/entities/buildings"
TILE = 32

# Per-house bounds in tiles: (name, col_start, row_start, col_end, row_end) — end exclusive.
# Row 1 (a): rows 0-11. Each house 10 cols wide with 1-col gap between, last house ends at col 54.
# Row 2 (b): rows 11-24 (or 14-24 if no chimney). Right edge includes a +1 shadow column.
HOUSES = [
    ("house_a_1",  1,  0, 11, 11),
    ("house_a_2", 12,  0, 22, 11),
    ("house_a_3", 23,  0, 33, 11),
    ("house_a_4", 34,  0, 44, 11),
    ("house_a_5", 45,  0, 55, 11),

    ("house_b_1",  0, 11, 11, 24),   # chimney at row 11; +col 10 shadow
    ("house_b_2", 11, 11, 21, 24),   # chimney at row 11; +col 20 shadow
    ("house_b_3", 22, 11, 32, 24),   # peak at row 13;  +col 31 shadow
    ("house_b_4", 33, 11, 43, 24),   # peak at row 13;  +col 42 shadow
    ("house_b_5", 44, 11, 53, 24),   # chimney at row 11; +col 52 shadow
    ("house_b_6", 54, 14, 61, 24),   # NO chimney — start at row 14 to avoid side-panel intrusion
]

def trim_alpha(crop: Image.Image) -> Image.Image:
    """Trim fully-transparent rows/cols, snapping to 32px tile boundaries."""
    arr = np.array(crop)
    if arr.shape[2] < 4:
        return crop
    alpha = arr[:,:,3] > 0
    rows = np.where(alpha.any(axis=1))[0]
    cols = np.where(alpha.any(axis=0))[0]
    if len(rows) == 0 or len(cols) == 0:
        return crop
    t, b = rows[0], rows[-1]+1
    l, r = cols[0], cols[-1]+1
    t = (t // TILE) * TILE
    l = (l // TILE) * TILE
    b = ((b + TILE - 1) // TILE) * TILE
    r = ((r + TILE - 1) // TILE) * TILE
    return crop.crop((l, t, r, b))

def main():
    if not SRC.exists():
        raise SystemExit(f"source not found: {SRC}")
    img = Image.open(SRC)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    for name, c0, r0, c1, r1 in HOUSES:
        crop = img.crop((c0*TILE, r0*TILE, c1*TILE, r1*TILE))
        crop = trim_alpha(crop)
        out = OUT_DIR / f"{name}.png"
        crop.save(out)
        w, h = crop.size
        print(f"  wrote {out.relative_to(ROOT)}  {w}x{h}px ({w//TILE}x{h//TILE} tiles)")
    print(f"\nextracted {len(HOUSES)} houses to {OUT_DIR.relative_to(ROOT)}")

if __name__ == "__main__":
    main()
