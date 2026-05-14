#!/usr/bin/env python3
# Crop named entities from the catalog into categorized subfolders under assets/entities/.
# Catalog coords are 48-grid; live PNGs are 32-grid (cell index * 32).
# Re-runnable: overwrites existing files so renames in catalog.json propagate.

import json, re
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "assets/craftland/catalog.json"
OUT_DIR = ROOT / "assets/entities"

SHEETS = {
    "terrain/CL_Crops_Mining.png": ROOT / "assets/craftland/CL_Crops_Mining.png",
    # MainLev intentionally excluded — its tiles live inside the tileset.
}

FRUIT_TREES = ["apple", "cherry", "pear", "plum"]
WILD_TREES  = ["oak_big", "oak_round", "oak_slim", "pine_round", "pine_slim"]

def category(name: str) -> str:
    """Return relative subfolder for an entity name (e.g. 'trees/apple', 'items', 'crops/carrot')."""
    # Fruit trees: <fam>_tree_* lives in trees/<fam>; <fam>/<fam>_seed/<fam>_basket/<fam>_trunk are items
    for fam in FRUIT_TREES:
        if name == fam or name in (f"{fam}_seed", f"{fam}_basket", f"{fam}_trunk"):
            return "items"
        if name.startswith(f"{fam}_tree"):
            return f"trees/{fam}"

    # Wild trees: <fam>_growing_* / _planted / _stump live in trees/<fam>; seeds & logs are items
    for fam in WILD_TREES:
        if name in (f"{fam}_seed", f"{fam}_log"):
            return "items"
        if name.startswith(fam):
            return f"trees/{fam}"

    # Crop seeds and harvested baskets are inventory items, not world entities
    if name.endswith("_seed") or name.endswith("_basket"):
        return "items"

    # Crop lifecycle stages all collapse to crops/<family>
    base = re.sub(r"_(planted|growing_\d+|mature|harvested|withered)$", "", name)
    return f"crops/{base}"

def main():
    catalog = json.loads(CATALOG.read_text())
    images = {k: Image.open(p) for k, p in SHEETS.items()}

    counts: dict[str, int] = {}
    for name, entry in sorted(catalog.items()):
        if entry["sheet"] not in images:
            continue
        col, row = entry["x"] // 48, entry["y"] // 48
        cw, ch = entry["w"] // 48, entry["h"] // 48
        px, py = col * 32, row * 32
        pw, ph = cw * 32, ch * 32
        crop = images[entry["sheet"]].crop((px, py, px + pw, py + ph))
        sub = category(name)
        dest = OUT_DIR / sub
        dest.mkdir(parents=True, exist_ok=True)
        crop.save(dest / f"{name}.png")
        counts[sub] = counts.get(sub, 0) + 1

    total = sum(counts.values())
    print(f"wrote {total} entities to {OUT_DIR.relative_to(ROOT)}/")
    for sub in sorted(counts):
        print(f"  {sub:30s} {counts[sub]}")

if __name__ == "__main__":
    main()
