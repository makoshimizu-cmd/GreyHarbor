import os, re, json

root = r"D:\GreyHarbor"
icon_dir = os.path.join(root, "assets", "art", "icons")
icons = set(os.path.splitext(f)[0] for f in os.listdir(icon_dir) if f.lower().endswith(".png"))

items = json.load(open(os.path.join(root, "data", "items.json"), encoding="utf-8"))
missing_items = [(k, v.get("icon", "")) for k, v in items.items() if v.get("icon") and v.get("icon") not in icons]
from collections import defaultdict
_icon_map = defaultdict(list)
for k, v in items.items():
    if v.get("icon"):
        _icon_map[v["icon"]].append(k)
duplicate_icons = [(icon, ids) for icon, ids in _icon_map.items() if len(ids) > 1]

loot = json.load(open(os.path.join(root, "data", "loot.json"), encoding="utf-8"))
missing_loot = [(k, v.get("icon", "")) for k, v in loot.items() if v.get("icon") and v.get("icon") not in icons]

refs = set()
for fn in os.listdir(os.path.join(root, "scripts")):
    if not fn.endswith(".gd"):
        continue
    txt = open(os.path.join(root, "scripts", fn), encoding="utf-8").read()
    refs.update(re.findall(r'"((?:ac_|ar_|res_|uq_|icon_)[A-Za-z0-9_]+)"', txt))
refs.discard("icon_max_width")
refs.discard("icon_rot")

print("icons", len(icons))
print("missing_items", missing_items)
print("duplicate_icons", duplicate_icons)
print("missing_loot", missing_loot)
missing_script_refs = sorted(refs - icons)
print("missing_script_refs", missing_script_refs)

# 商店货单校验：遍历 npcs.json 的 shop / unique_shop（旧 const SHOP 已删除，原检查恒为 0 件）
import sys
npcs_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, "data", "npcs.json")
npcs = json.load(open(npcs_path, encoding="utf-8"))
shop_checked = 0
missing_shop = []
for nid, n in npcs.items():
    if not isinstance(n, dict):
        continue
    for field in ("shop", "unique_shop"):
        for sid in n.get(field, []):
            shop_checked += 1
            if sid not in items:
                missing_shop.append((nid, field, sid))
print("shop_checked", shop_checked, "npcs", len(npcs), "npcs_file", npcs_path)
print("missing_shop_refs", missing_shop)

problems = missing_items or missing_loot or missing_script_refs or missing_shop
print("RESULT", "OK" if not problems else "FAIL")
sys.exit(0 if not problems else 1)

