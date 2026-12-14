"""Builds the demo stone catalog for the iOS app (stdlib only; run with `python -I`).

Source: the Flutter prototype's demo catalog
    <tezgah-app>/scripts/catalog/products_kuvars.json + scripts/catalog/clean/*.jpg
Output (in this repo):
    Resources/Catalog/catalog.json
    Resources/Catalog/Textures/<id>.jpg   (byte-for-byte copies, not re-encoded)

Usage:
    python -I tools/make_demo_catalog.py [--source <dir containing products_kuvars.json>]

Note: the demo textures belong to their manufacturers. Remove them before publishing the repo.
"""

import argparse
import json
import os
import shutil
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(REPO, "Resources", "Catalog")
TEX_DIR = os.path.join(OUT_DIR, "Textures")

# Candidate locations of the Flutter project's catalog folder.
CANDIDATES = [
    os.path.join(REPO, "..", "tezgah-app", "scripts", "catalog"),
    os.path.join(os.path.expanduser("~"), "Desktop", "tezgah-app", "tezgah-app", "scripts", "catalog"),
]

# Strong textures first (see the product guide: Calisco, Silestone, Coante stand out in demos).
BRAND_ORDER = ["Calisco", "Silestone", "Coante", "Belenco", "Çimstone"]
DEFAULT_TEXTURE_SIZE_CM = 60
JPEG_MAGIC = b"\xff\xd8\xff"


def find_source(arg):
    if arg:
        return os.path.abspath(arg)
    for c in CANDIDATES:
        if os.path.isfile(os.path.join(c, "products_kuvars.json")):
            return os.path.abspath(c)
    sys.exit("products_kuvars.json not found; pass --source <scripts/catalog dir>")


def brand_rank(brand):
    return BRAND_ORDER.index(brand) if brand in BRAND_ORDER else len(BRAND_ORDER)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", help="folder containing products_kuvars.json and clean/")
    args = ap.parse_args()
    src = find_source(args.source)
    # The JSON's texture_path is relative to the Flutter project root (scripts/catalog/clean/x.jpg).
    project_root = os.path.dirname(os.path.dirname(src))

    with open(os.path.join(src, "products_kuvars.json"), encoding="utf-8") as f:
        products = json.load(f)

    os.makedirs(TEX_DIR, exist_ok=True)
    # Remove stale textures from earlier runs.
    for name in os.listdir(TEX_DIR):
        if name.lower().endswith(".jpg"):
            os.remove(os.path.join(TEX_DIR, name))

    items = []
    seen = set()
    for p in sorted(products, key=lambda p: (brand_rank(p.get("brand", "")), p.get("name", ""))):
        if not p.get("active", True):
            continue
        rel = p.get("texture_path") or ""
        tex_src = os.path.join(project_root, *rel.split("/"))
        if not os.path.isfile(tex_src):
            tex_src = os.path.join(src, "clean", os.path.basename(rel))
        if not os.path.isfile(tex_src):
            print(f"SKIP {p.get('brand')} {p.get('name')}: texture missing ({rel})")
            continue
        item_id = os.path.splitext(os.path.basename(tex_src))[0].lower()
        if item_id in seen:
            print(f"SKIP duplicate id {item_id}")
            continue
        with open(tex_src, "rb") as f:
            if f.read(3) != JPEG_MAGIC:
                print(f"SKIP {item_id}: not a JPEG")
                continue
        seen.add(item_id)
        tex_name = item_id + ".jpg"
        shutil.copyfile(tex_src, os.path.join(TEX_DIR, tex_name))

        item = {
            "id": item_id,
            "brand": p.get("brand", ""),
            "name": p.get("name", ""),
        }
        code = p.get("code")
        if code:
            item["code"] = str(code)
        item["material"] = p.get("material") or "kuvars"
        item["texture"] = tex_name
        item["texture_size_cm"] = DEFAULT_TEXTURE_SIZE_CM
        # price_per_m2 omitted: BrandConfig default_price_per_m2 is used.
        items.append(item)

    out_path = os.path.join(OUT_DIR, "catalog.json")
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"items": items}, f, ensure_ascii=False, indent=2)
        f.write("\n")

    # Self-check: valid JSON, every texture present.
    with open(out_path, encoding="utf-8") as f:
        check = json.load(f)
    missing = [i["texture"] for i in check["items"] if not os.path.isfile(os.path.join(TEX_DIR, i["texture"]))]
    if missing:
        sys.exit(f"missing textures: {missing}")
    print(f"source: {src}")
    print(f"wrote {out_path}: {len(items)} items")
    for i in items:
        size = os.path.getsize(os.path.join(TEX_DIR, i["texture"]))
        print(f"  {i['id']:<24} {i['brand']} {i['name']} ({i.get('code', '-')})  {size // 1024} KB")


if __name__ == "__main__":
    main()
