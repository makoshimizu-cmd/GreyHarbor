import csv
import html
import json
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
OUT = ROOT / "item_stats.html"
CLASS_NAMES_CN = {"pistol": "手枪", "smg": "冲锋枪", "rifle": "步枪", "shotgun": "霰弹枪", "sniper": "狙击枪", "melee": "近战"}

TYPE_LABELS = {
    "weapon": "枪械",
    "melee": "近战",
    "armor": "护甲",
    "buff": "配件/饰品",
    "med": "医疗",
    "stim": "药剂",
    "explosive": "投掷物",
    "consumable": "消耗品",
    "junk": "杂物",
    "ammo": "弹药",
}
RARITY_LABELS = {
    "common": "普通",
    "uncommon": "优秀",
    "rare": "稀有",
    "epic": "史诗",
    "legendary": "传说",
}
TYPE_ORDER = {"weapon": 0, "melee": 1, "armor": 2, "buff": 3, "med": 4, "stim": 5, "consumable": 6, "explosive": 7, "junk": 8, "ammo": 9}
RARITY_RANK = {"common": 0, "uncommon": 1, "rare": 2, "epic": 3, "legendary": 4}
WEAPON_CLASS = {"pistol": "手枪", "smg": "冲锋枪", "rifle": "步枪", "shotgun": "霰弹枪", "sniper": "狙击枪", "melee": "近战"}
EFFECT_LABELS = {
    "dmg": "伤害", "dmg_melee": "近战伤害", "melee_dmg": "近战伤害",
    "spread": "散布", "reload": "换弹", "recoil": "后坐",
    "mag": "弹匣", "armor": "护甲", "range": "射程", "pierce": "穿透",
    "speed": "移速", "heal": "治疗", "rpm": "射速", "melee_speed": "近战攻速",
    "explosive_dmg": "爆炸物伤害", "explosive_resist": "爆炸减伤",
    "ranged_resist": "远程减伤", "melee_resist": "近战减伤", "noise": "噪音",
    "crit": "暴击率", "ads_spread": "ADS散布", "damage_reduce": "受到伤害",
    "pierce_chance": "穿透概率",
    "armor_pct": "护甲强化", "carry": "负重上限", "noise_mul": "噪音",
    "mags": "备用弹匣", "vision": "视野", "stam": "体力上限", "armor_save": "护甲消耗",
}
# 与 scripts/Game.gd 的 effect_summary 保持一致：这些键是“个/点”，不是百分比。
FLAT_EFFECT_KEYS = {"armor", "pierce", "carry", "mags"}
# 这些键存“负值 = 提升”，显示时取反（-0.15 → +15%）。
INVERT_EFFECT_KEYS = {"reload", "damage_reduce", "armor_save"}
FALLBACK_WEIGHT = {"weapon": 9.0, "melee": 3.0, "armor": 8.0, "med": 1.2, "stim": 0.6, "consumable": 0.5, "explosive": 2.2, "ammo": 2.5, "buff": 0.4, "junk": 0.8}

# —— 代码里的固定获取途径（不在 data/*.json 里，改这些逻辑时请同步本表）——
# Game.wipe_save()：新档/重置进度时的初始物资与装备。
START_KIT = ["w_m1911", "w_machete", "ar_vest", "dot_sight", "ammo_box", "gold_watch", "medkit", "stim"]
# LootNode.setup(special=true) 的默认内容：随机事件「军需空投」使用。
AIRDROP_FIXED = ["w_svd", "ar_plate_armor", "high_scope"]
# Raid._boss_loot()：非专属、稀有及以上的物品都可能从 Boss 军需箱掉出，
# 但 BOSS_LOOT_EXCLUDE 里的枪械被排除（Raid.gd 同名常量）。
BOSS_RARITIES = {"rare", "epic", "legendary"}
BOSS_LOOT_EXCLUDE = {"w_mg", "w_enhanced_pistol", "w_heavy_pistol", "w_em_mg", "w_laser", "w_antimateriel_pistol"}


def esc(value):
    return html.escape(str(value), quote=True)


def effect_summary(item):
    text = str(item.get("effect_text", "") or "").strip()
    if text:
        return text
    effect = item.get("effect")
    if not isinstance(effect, dict) or not effect:
        return "—"
    parts = []
    for raw_key, raw_value in effect.items():
        key = str(raw_key)
        base = key
        cls = ""
        for ck, cname in WEAPON_CLASS.items():
            suffix = "_" + ck
            if key.endswith(suffix):
                base = key[: -len(suffix)]
                cls = cname
                break
        label = cls + EFFECT_LABELS.get(base, base)
        if base == "dmg":
            # dmg 词条只作用于枪械；带职业前缀时读作“手枪伤害”等。
            label = (cls + "伤害") if cls else "枪械伤害"
        try:
            value = float(raw_value)
        except (TypeError, ValueError):
            value = 0.0
        pct = int(round(value * 100))
        if base == "noise_mul":
            # 直接乘数语义：0.85 → -15%
            pct = int(round((value - 1.0) * 100))
        if base in INVERT_EFFECT_KEYS:
            pct = -pct
        if base in FLAT_EFFECT_KEYS:
            parts.append(f"{label} {int(round(value)):+d}")
        else:
            parts.append(f"{label} {pct:+d}%")
    return " / ".join(parts) if parts else "—"


def weight_of(item):
    if str(item.get("type", "")) == "buff":
        mask = item.get("mask")
        cells = 0
        if isinstance(mask, list) and mask:
            cells = sum(str(row).count("#") for row in mask)
        else:
            shape = item.get("shape", [1, 1])
            cells = max(1, int(shape[0])) * max(1, int(shape[1]))
        return max(0.2, float(cells) * 0.2)
    if "weight" in item:
        try:
            return float(item["weight"])
        except (TypeError, ValueError):
            pass
    return FALLBACK_WEIGHT.get(str(item.get("type", "")), 1.0)


def mask_text(item):
    mask = item.get("mask")
    if isinstance(mask, list) and mask:
        return "<br>".join(esc(row) for row in mask)
    shape = item.get("shape")
    if isinstance(shape, list) and len(shape) == 2:
        return f"{int(shape[0])}×{int(shape[1])}"
    return "—"


def stat_summary(item):
    typ = str(item.get("type", ""))
    weapon = item.get("weapon")
    melee = item.get("melee")
    if typ == "weapon" and isinstance(weapon, dict):
        cls = WEAPON_CLASS.get(str(item.get("class", weapon.get("class", ""))), "枪械")
        return (
            f"{cls}<br>伤害 {int(weapon.get('dmg', 0))} · 射速 {int(weapon.get('rpm', 0))}"
            f" · 弹匣 {int(weapon.get('mag', 0))}<br>"
            f"射程 {int(weapon.get('range', 0))} · 穿透 {int(weapon.get('pierce', 1))}"
            f" · 暴击 {int(round(float(weapon.get('crit', 0)) * 100))}%"
        )
    if typ == "melee" and isinstance(melee, dict):
        return (
            f"伤害 {int(melee.get('dmg', 0))} · 范围 {int(melee.get('range', 0))}<br>"
            f"弧 {int(melee.get('arc', 0))}° · 冷却 {float(melee.get('cd', 0.5)):.2f}s · 攻速 {1.0 / max(0.08, float(melee.get('cd', 0.5))):.2f}/s"
        )
    if typ == "armor":
        parts = [f"护甲 {int(item.get('armor', 0))}"]
        sm = float(item.get("speed_mul", 1.0) or 1.0)
        if abs(sm - 1.0) > 0.0001:
            parts.append(f"移速 {int(round((sm - 1.0) * 100)):+d}%")
        hb = float(item.get("heal_bonus", 0.0) or 0.0)
        if hb:
            parts.append(f"治疗 {int(round(hb * 100)):+d}%")
        return " · ".join(parts)
    if typ in ("med", "stim", "consumable", "explosive"):
        return esc(item.get("use_text", "—"))
    if typ == "buff":
        return "配件槽生效" if item.get("effect") else "—"
    return "—"


def source_tags(item_id, item, shop_sources, loot_sources, quest_sources):
    tags = []
    for name in shop_sources.get(item_id, []):
        tags.append(f'<span class="tag shop">商店·{esc(name)}</span>')
    for name in quest_sources.get(item_id, []):
        tags.append(f'<span class="tag quest">任务·{esc(name)}</span>')
    for name in loot_sources.get(item_id, []):
        tags.append(f'<span class="tag loot">掉落·{esc(name)}</span>')
    # 代码里的固定获取途径（不写在 data/*.json 里，容易被漏标）：
    # 只在这件物品没有其它来源时补上，避免给所有稀有物品都挂“Boss箱”造成噪音。
    if not tags:
        if item_id in START_KIT:
            tags.append('<span class="tag start">初始物资</span>')
        if item_id in AIRDROP_FIXED:
            tags.append('<span class="tag air">军需空投</span>')
        if (
            not item_id.startswith("uq_")
            and item_id not in BOSS_LOOT_EXCLUDE
            and str(item.get("rarity", "common")) in BOSS_RARITIES
        ):
            tags.append('<span class="tag boss">Boss军需箱</span>')
    return " ".join(tags) if tags else '<span class="muted">—</span>'


def norm_mask(value):
    """归一化占格：去掉每行尾部空点，便于比较 items.json 与存档精确占格。"""
    if isinstance(value, list):
        value = "/".join(str(r) for r in value)
    return "/".join(part.rstrip(".") for part in str(value).split("/")).strip("/")


def mask_cell_html(item, save_mask):
    body = mask_text(item)
    if not save_mask:
        return body
    same = norm_mask(item.get("mask") or []) == norm_mask(save_mask)
    cls = "ok" if same else "bad"
    body += '<div class="save-mask ' + cls + '">存档 ' + esc(save_mask) + '</div>'
    if not same:
        body += '<div class="save-mask bad">与 items.json 不符</div>'
    return body


def main():
    items = json.loads((DATA / "items.json").read_text(encoding="utf-8"))
    npcs = json.loads((DATA / "npcs.json").read_text(encoding="utf-8"))
    loot = json.loads((DATA / "loot.json").read_text(encoding="utf-8"))

    # V8 表格里来自存档的精确占格，用于在页面中与 items.json 的 mask 对账。
    save_masks = {}
    with (DATA / "item_mapping_v8.csv").open(encoding="utf-8-sig", newline="") as fh:
        for row in csv.DictReader(fh):
            if str(row.get("shape_source", "")).strip() != "精确(存档)":
                continue
            occ = str(row.get("grid_occupancy", "")).strip()
            if " " in occ:
                save_masks[str(row.get("item_id", ""))] = occ.split(" ", 1)[1]

    shop_sources = defaultdict(list)
    quest_sources = defaultdict(list)
    for npc_id, npc in npcs.items():
        name = str(npc.get("name", npc_id))
        for item_id in npc.get("shop", []) or []:
            if name not in shop_sources[str(item_id)]:
                shop_sources[str(item_id)].append(name)
        for item_id in npc.get("unique_shop", []) or []:
            if name not in shop_sources[str(item_id)]:
                shop_sources[str(item_id)].append(name)
        for quest in npc.get("quests", []) or []:
            item_id = str(quest.get("reward_item", ""))
            if item_id and name not in quest_sources[item_id]:
                quest_sources[item_id].append(name)

    loot_sources = defaultdict(list)
    for loot_id, table in loot.items():
        name = str(table.get("name", loot_id))
        for item_id in table.get("items", []) or []:
            if name not in loot_sources[str(item_id)]:
                loot_sources[str(item_id)].append(name)

    type_counts = Counter(str(v.get("type", "")) for v in items.values())
    rarity_counts = Counter(str(v.get("rarity", "common")) for v in items.values())
    total_value = sum(int(v.get("value", 0) or 0) for v in items.values())
    total_weight = sum(weight_of(v) for v in items.values())
    avg_weight = total_weight / max(1, len(items))

    ordered = sorted(
        items.items(),
        key=lambda kv: (TYPE_ORDER.get(str(kv[1].get("type", "")), 99), RARITY_RANK.get(str(kv[1].get("rarity", "common")), 99), -int(kv[1].get("value", 0) or 0), kv[0]),
    )

    rows = []
    for item_id, item in ordered:
        typ = str(item.get("type", ""))
        rarity = str(item.get("rarity", "common"))
        icon = str(item.get("icon", ""))
        icon_path = f"assets/art/icons/{icon}.png" if icon else ""
        type_label = TYPE_LABELS.get(typ, typ)
        rarity_label = RARITY_LABELS.get(rarity, rarity)
        effect_text = effect_summary(item)
        effect = item.get("effect")
        effect_json = json.dumps(effect, ensure_ascii=False, separators=(",", ":")) if effect else ""
        effect_detail = f'<details><summary>effect JSON</summary><pre>{esc(effect_json)}</pre></details>' if effect else ""
        search = " ".join(str(item.get(k, "")) for k in ("name", "en", "desc", "type", "rarity", "id")) + " " + item_id
        icon_html = f'<img src="{esc(icon_path)}" alt="" loading="lazy" onerror="this.style.display=\'none\'">' if icon_path else '<span class="muted">?</span>'
        rows.append(
            f'<tr class="item-row" data-id="{esc(item_id)}" data-name="{esc(item.get("name", item_id))}" '
            f'data-type="{esc(typ)}" data-rarity="{esc(rarity)}" data-search="{esc(search)}">'
            f'<td class="icon-cell"><div class="icon-box">{icon_html}</div></td>'
            f'<td class="mono">{esc(item_id)}</td>'
            f'<td><b>{esc(item.get("name", item_id))}</b><br><span class="en">{esc(item.get("en", ""))}</span></td>'
            f'<td><span class="badge type-{esc(typ)}">{esc(type_label)}</span></td>'
            f'<td><span class="badge rarity-{esc(rarity)}">{esc(rarity_label)}</span></td>'
            f'<td class="num">{int(item.get("value", 0) or 0)}</td>'
            f'<td class="num">{weight_of(item):.2f}</td>'
            f'<td class="mask-cell">{mask_cell_html(item, save_masks.get(item_id, ""))}</td>'
            f'<td class="stat-cell">{stat_summary(item)}</td>'
            f'<td class="effect-cell"><div>{esc(effect_text)}</div>{effect_detail}</td>'
            f'<td class="source-cell">{source_tags(item_id, item, shop_sources, loot_sources, quest_sources)}</td>'
            f'<td class="change-cell"><textarea class="change" data-id="{esc(item_id)}" data-name="{esc(item.get("name", item_id))}" '
            f'data-current-effect="{esc(effect_text)}" rows="2" placeholder="填写希望修改后的效果，例如：伤害 +10%、穿透 +1、换弹变慢"></textarea>'
            f'<div class="row-state">未填写</div></td>'
            f'</tr>'
        )

    mismatch_count = sum(
        1 for k, v in items.items()
        if k in save_masks and norm_mask(v.get("mask") or []) != norm_mask(save_masks[k])
    )
    matched_count = sum(1 for k in items if k in save_masks)
    generated = datetime.now().strftime("%Y-%m-%d %H:%M")
    cards = [
        ("物品总数", len(items), "件"),
        ("枪械", type_counts.get("weapon", 0), "把"),
        ("近战", type_counts.get("melee", 0), "把"),
        ("护甲", type_counts.get("armor", 0), "件"),
        ("配件/饰品", type_counts.get("buff", 0), "件"),
        ("总价值", six_value(total_value), "废料"),
        ("平均重量", six_value(avg_weight, 1), "kg"),
    ]
    cards_html = "".join(
        f'<div class="stat-card"><div class="stat-label">{esc(label)}</div><div class="stat-value">{esc(value)}<small>{esc(unit)}</small></div></div>'
        for label, value, unit in cards
    )
    rarity_html = "".join(
        f'<span class="rarity-pill rarity-{esc(r)}">{esc(RARITY_LABELS.get(r, r))} {count}</span>'
        for r, count in sorted(rarity_counts.items(), key=lambda kv: list(RARITY_LABELS).index(kv[0]) if kv[0] in RARITY_LABELS else 99)
    )

    html_text = f'''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>灰港拾荒 · 物品统计与效果修改表</title>
<style>
  :root {{
    --bg: #090d0c; --panel: #111716; --panel2: #151d1b; --line: #2c352e;
    --ink: #eadfc8; --muted: #9b9789; --dim: #68695f; --amber: #d8a85c;
    --green: #72c58a; --red: #df7768; --blue: #79a9c9; --violet: #b58ed1;
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0; background: radial-gradient(circle at 20% 0%, #17221d 0, var(--bg) 42%, #070a09 100%);
    color: var(--ink); font-family: "Microsoft YaHei", "Noto Sans SC", sans-serif; font-size: 13px;
  }}
  .wrap {{ max-width: 2200px; margin: 0 auto; padding: 24px 22px 48px; }}
  header {{ display: flex; justify-content: space-between; gap: 24px; align-items: flex-start; margin-bottom: 18px; }}
  h1 {{ margin: 0 0 6px; font-size: 28px; letter-spacing: 1px; font-weight: 600; }}
  .sub {{ color: var(--muted); line-height: 1.7; }}
  .sub b {{ color: var(--amber); }}
  .muted {{ color: var(--dim); }}
  .mono, pre, .mask-cell {{ font-family: Consolas, "Cascadia Mono", monospace; }}
  .toolbar {{ display: flex; flex-wrap: wrap; gap: 8px; justify-content: flex-end; }}
  button, .file-label {{
    border: 1px solid #3c473a; background: #18201c; color: var(--ink); padding: 8px 12px;
    border-radius: 5px; cursor: pointer; font-size: 12px; white-space: nowrap;
  }}
  button:hover, .file-label:hover {{ border-color: var(--amber); color: var(--amber); }}
  button.primary {{ border-color: #8b6a36; background: #2a2115; color: #f0c783; }}
  button.danger {{ border-color: #6e3934; color: #e69387; }}
  .stats {{ display: grid; grid-template-columns: repeat(7, minmax(110px, 1fr)); gap: 8px; margin: 14px 0; }}
  .stat-card {{ background: var(--panel); border: 1px solid var(--line); border-radius: 6px; padding: 10px 12px; }}
  .stat-label {{ color: var(--muted); font-size: 11px; margin-bottom: 4px; }}
  .stat-value {{ font-size: 21px; color: var(--amber); }}
  .stat-value small {{ font-size: 11px; color: var(--dim); margin-left: 3px; }}
  .rarity-strip {{ display: flex; gap: 8px; flex-wrap: wrap; margin: 10px 0 14px; }}
  .rarity-pill {{ padding: 4px 9px; border: 1px solid var(--line); border-radius: 999px; color: var(--muted); font-size: 11px; }}
  .filters {{
    display: flex; flex-wrap: wrap; gap: 8px; align-items: center; background: var(--panel);
    border: 1px solid var(--line); padding: 10px; border-radius: 6px; position: sticky; top: 0; z-index: 5;
  }}
  .filters input[type=search], .filters select {{
    background: #0c1210; color: var(--ink); border: 1px solid #354039; border-radius: 4px; padding: 7px 9px;
  }}
  .filters input[type=search] {{ min-width: 280px; }}
  .filters label {{ color: var(--muted); white-space: nowrap; }}
  .count {{ color: var(--muted); margin-left: auto; white-space: nowrap; }}
  .table-wrap {{ margin-top: 10px; border: 1px solid var(--line); border-radius: 6px; overflow: auto; max-height: 72vh; }}
  table {{ border-collapse: separate; border-spacing: 0; min-width: 1920px; width: 100%; }}
  th {{
    position: sticky; top: 0; z-index: 3; background: #151c19; color: #cfc4ac; text-align: left;
    font-weight: 500; font-size: 11px; padding: 9px 8px; border-bottom: 1px solid #3a443b; white-space: nowrap;
  }}
  td {{ border-bottom: 1px solid #1f2822; padding: 7px 8px; vertical-align: top; }}
  tbody tr:nth-child(even) {{ background: rgba(255,255,255,.018); }}
  tbody tr:hover {{ background: rgba(216,168,92,.06); }}
  tbody tr.changed {{ background: rgba(216,168,92,.12); box-shadow: inset 3px 0 0 var(--amber); }}
  tbody tr.hidden {{ display: none; }}
  .icon-cell {{ width: 54px; }}
  .icon-box {{ width: 46px; height: 46px; display: flex; align-items: center; justify-content: center; background: #0b100e; border: 1px solid #2a342c; border-radius: 4px; }}
  .icon-box img {{ max-width: 42px; max-height: 42px; image-rendering: auto; }}
  .en {{ color: var(--dim); font-size: 10px; }}
  .badge {{ display: inline-block; padding: 2px 6px; border: 1px solid var(--line); border-radius: 3px; font-size: 11px; white-space: nowrap; }}
  .type-weapon {{ color: #e4c179; }} .type-melee {{ color: #d29c76; }} .type-armor {{ color: #8cc6a0; }}
  .type-buff {{ color: #9bb8dd; }} .type-med {{ color: #d78b87; }} .type-stim {{ color: #cba1df; }}
  .type-consumable {{ color: #b9c98a; }}
  .type-explosive {{ color: #e09b62; }} .type-junk {{ color: #aaa690; }}
  .rarity-common {{ color: #aaa690; border-color: #3a3a32; }}
  .rarity-uncommon {{ color: #83c68f; border-color: #355640; }}
  .rarity-rare {{ color: #79a9c9; border-color: #34536c; }}
  .rarity-epic {{ color: #b58ed1; border-color: #5b3b6d; }}
  .rarity-legendary {{ color: #e2b665; border-color: #726035; }}
  .num {{ text-align: right; color: #d4c4a3; white-space: nowrap; }}
  .mask-cell {{ color: #b9ad94; line-height: 1.15; min-width: 72px; }}
  .save-mask {{ margin-top: 4px; font-size: 10px; line-height: 1.3; font-family: Consolas, "Cascadia Mono", monospace; white-space: nowrap; }}
  .save-mask.ok {{ color: #72c58a; }}
  .save-mask.bad {{ color: #df7768; }}
  .stat-cell {{ color: #cbbfa7; min-width: 200px; line-height: 1.6; }}
  .effect-cell {{ min-width: 230px; max-width: 330px; color: #d8c9ae; line-height: 1.5; }}
  .source-cell {{ min-width: 150px; max-width: 260px; }}
  .tag {{ display: inline-block; margin: 1px 3px 3px 0; padding: 1px 4px; border-radius: 3px; font-size: 10px; border: 1px solid #354039; color: #aaa690; }}
  .tag.shop {{ color: #d8b77b; border-color: #5d4c2d; }}
  .tag.quest {{ color: #8fbc9c; border-color: #355640; }}
  .tag.loot {{ color: #8ea9c0; border-color: #354a5d; }}
  .tag.boss {{ color: #df9a8c; border-color: #6b3a34; }}
  .tag.air {{ color: #c8b0dd; border-color: #4f3c60; }}
  .tag.start {{ color: #a9b9a0; border-color: #3d4a3c; }}
  details summary {{ cursor: pointer; color: var(--dim); font-size: 10px; margin-top: 3px; }}
  details pre {{ white-space: pre-wrap; word-break: break-all; max-width: 320px; max-height: 150px; overflow: auto; background: #0a100d; padding: 6px; border: 1px solid #263129; color: #aebaa8; font-size: 10px; }}
  .change-cell {{ min-width: 300px; }}
  textarea.change {{
    width: 100%; min-height: 52px; resize: vertical; background: #0b110e; border: 1px solid #354039;
    color: var(--ink); border-radius: 4px; padding: 6px 7px; font-size: 12px; line-height: 1.45;
  }}
  textarea.change:focus {{ outline: 1px solid var(--amber); border-color: var(--amber); }}
  .row-state {{ color: var(--dim); font-size: 10px; margin-top: 3px; }}
  tr.changed .row-state {{ color: var(--amber); }}
  .status {{ color: var(--muted); font-size: 11px; margin-top: 10px; }}
  .status.ok {{ color: var(--green); }}
  .status.warn {{ color: var(--red); }}
  .help {{ background: #101713; border: 1px solid #2a352d; border-left: 3px solid var(--amber); padding: 10px 13px; margin: 12px 0; color: var(--muted); line-height: 1.7; }}
  .help b {{ color: var(--ink); }}
  .footer {{ color: var(--dim); font-size: 11px; margin-top: 10px; line-height: 1.7; }}
  @media (max-width: 1100px) {{
    .stats {{ grid-template-columns: repeat(3, 1fr); }}
    header {{ display: block; }}
    .toolbar {{ justify-content: flex-start; margin-top: 12px; }}
    .filters input[type=search] {{ min-width: 180px; }}
  }}
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div>
      <h1>灰港拾荒 · 物品统计与效果修改表</h1>
      <div class="sub">数据源：<b>data/items.json</b> · 生成于 {esc(generated)} · 共 <b>{len(items)}</b> 件物品<br>
      占格对照：<b>data/item_mapping_v8.csv</b> · 存档精确占格 <b>{len(save_masks)}</b> 条 · 本表命中 <b>{matched_count}</b> 件 · 与 items.json 不一致 <b style="color:var(--red)">{mismatch_count}</b> 件（红色标注）<br>
      直接在“修改效果”栏填写想改成什么；修改会自动保存在当前浏览器，导出 JSON 后交给 CodeBuddy，即可据此修改 <b>items.json</b>。</div>
    </div>
    <div class="toolbar">
      <button class="primary" id="btn-export">导出修改 JSON</button>
      <button id="btn-copy">复制修改 JSON</button>
      <label class="file-label" for="file-import">导入修改 JSON</label>
      <input id="file-import" type="file" accept=".json,application/json" hidden>
      <button class="danger" id="btn-clear">清空修改</button>
    </div>
  </header>

  <div class="stats">{cards_html}</div>
  <div class="rarity-strip">{rarity_html}<span class="muted">合计价值 {total_value} 废料 · 合计重量 {total_weight:.1f} kg</span></div>

  <div class="help">
    <b>填写方式：</b>可以写自然语言，例如“伤害 +10%，穿透 +1，换弹变慢”；也可以直接写 effect 键值，例如
    <code>{{"dmg": 0.10, "pierce": 1, "reload": 0.10}}</code>。留空表示不改。
    当前效果和 effect JSON 仅供查看；导出文件只包含已填写的行。<br>
    <b>获取列：</b>商店 / 任务 / 掉落来自 data 配置；另外 <b>Boss 军需箱</b>可掉出非专属、稀有及以上的物品（少数枪械已被排除），
    <b>军需空投</b>固定给 SVD / 防暴护甲 / 高倍瞄准镜；只有完全没有获取途径的物品才显示 “—”。
  </div>

  <div class="filters">
    <input id="search" type="search" placeholder="搜索 ID / 名称 / 英文名 / 描述…">
    <select id="filter-type"><option value="">全部类别</option>
      <option value="weapon">枪械</option><option value="melee">近战</option><option value="armor">护甲</option>
      <option value="buff">配件/饰品</option><option value="med">医疗</option><option value="stim">药剂</option>
      <option value="consumable">消耗品</option>
      <option value="explosive">投掷物</option><option value="junk">杂物</option>
    </select>
    <select id="filter-rarity"><option value="">全部稀有度</option>
      <option value="common">普通</option><option value="uncommon">优秀</option><option value="rare">稀有</option>
      <option value="epic">史诗</option><option value="legendary">传说</option>
    </select>
    <label><input id="only-changed" type="checkbox"> 只看已修改</label>
    <button id="btn-reset-filter">重置筛选</button>
    <span class="count" id="visible-count"></span>
  </div>

  <div class="table-wrap">
    <table>
      <thead><tr>
        <th>图标</th><th>ID</th><th>名称</th><th>类别</th><th>稀有度</th><th>价值</th><th>重量</th>
        <th>占格</th><th>核心数值</th><th>当前效果</th><th>获取</th><th>修改效果（填写后导出）</th>
      </tr></thead>
      <tbody>{''.join(rows)}</tbody>
    </table>
  </div>
  <div class="status" id="status">正在读取浏览器本地修改…</div>
  <div class="footer">物品图标相对路径：assets/art/icons/；如页面移动位置，图标路径可能失效。修改记录只存当前浏览器，不会自动写回 data/items.json。</div>
</div>

<script>
(() => {{
  const STORAGE_KEY = 'greyharbor_item_effect_changes_v1';
  const areas = Array.from(document.querySelectorAll('textarea.change'));
  const rows = Array.from(document.querySelectorAll('tr.item-row'));
  const PENDING_PREFIX = 'pending:';
  function noteCells() {{ return Array.from(document.querySelectorAll('.note-cell[data-note-id]')); }}
  function syncNoteCell(cell) {{
    const row = cell.closest('tr');
    if (row) row.classList.toggle('changed', cell.textContent.trim().length > 0);
  }}
  const search = document.getElementById('search');
  const filterType = document.getElementById('filter-type');
  const filterRarity = document.getElementById('filter-rarity');
  const onlyChanged = document.getElementById('only-changed');
  const visibleCount = document.getElementById('visible-count');
  const status = document.getElementById('status');
  let state = {{}};
  let saveTimer = 0;

  function setStatus(text, cls = '') {{
    status.textContent = text;
    status.className = 'status ' + cls;
  }}

  function loadState() {{
    try {{
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {{
        const parsed = JSON.parse(raw);
        if (parsed && typeof parsed === 'object') state = parsed;
      }}
    }} catch (e) {{
      state = {{}};
      setStatus('浏览器本地存储不可用；请填写后立即导出 JSON，刷新页面会丢失。', 'warn');
    }}
  }}

  function persist() {{
    try {{
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
      setStatus('已自动保存到浏览器本地 · ' + new Date().toLocaleTimeString(), 'ok');
    }} catch (e) {{
      setStatus('本地保存失败；请先导出 JSON。', 'warn');
    }}
  }}

  function rowFor(area) {{
    return area.closest('tr');
  }}

  function syncRow(area) {{
    const row = rowFor(area);
    const value = area.value.trim();
    row.classList.toggle('changed', value.length > 0);
    const stateEl = row.querySelector('.row-state');
    stateEl.textContent = value ? '已填写，等待导出' : '未填写';
  }}

  function syncAllRows() {{
    areas.forEach(area => {{
      area.value = state[area.dataset.id] || '';
      syncRow(area);
    }});
    applyFilter();
  }}

  function updateChangedCount() {{
    const n = Object.values(state).filter(v => String(v || '').trim()).length;
    document.querySelector('.count')?.setAttribute('data-changed', String(n));
    return n;
  }}

  function applyFilter() {{
    const q = search.value.trim().toLowerCase();
    const typ = filterType.value;
    const rarity = filterRarity.value;
    const changedOnly = onlyChanged.checked;
    let visible = 0;
    rows.forEach(row => {{
      const okSearch = !q || row.dataset.search.toLowerCase().includes(q);
      const okType = !typ || row.dataset.type === typ;
      const okRarity = !rarity || row.dataset.rarity === rarity;
      const okChanged = !changedOnly || row.classList.contains('changed');
      const show = okSearch && okType && okRarity && okChanged;
      row.classList.toggle('hidden', !show);
      if (show) visible += 1;
    }});
    const changed = updateChangedCount();
    visibleCount.textContent = '显示 ' + visible + ' / ' + rows.length + ' 件 · 已填写 ' + changed + ' 件';
  }}

  function exportPayload() {{
    const changes = areas.map(area => {{
      const text = (state[area.dataset.id] || area.value || '').trim();
      if (!text) return null;
      const row = rowFor(area);
      return {{
        id: area.dataset.id,
        name: area.dataset.name,
        type: row.dataset.type,
        current_effect_text: area.dataset.currentEffect || '',
        requested_change: text,
      }};
    }}).filter(Boolean);
    const pendingChanges = noteCells().map(cell => {{
      const text = (state[PENDING_PREFIX + cell.dataset.noteId] || cell.textContent || '').trim();
      if (!text) return null;
      const row = cell.closest('tr');
      const nameEl = row ? row.querySelector('td b') : null;
      return {{
        id: cell.dataset.noteId,
        name: nameEl ? nameEl.textContent : '',
        pending: true,
        requested_change: text,
      }};
    }}).filter(Boolean);
    return {{
      project: 'GreyHarbor',
      source: 'data/items.json',
      exported_at: new Date().toISOString(),
      note: 'changes：正式物品（items.json）的修改说明；pending_changes：待确认导入物品（items_pending.json）的备注，请据此修改后并入 items.json。',
      changes: changes,
      pending_changes: pendingChanges,
    }};
  }}

  function downloadJSON() {{
    const payload = exportPayload();
    const total = payload.changes.length + (payload.pending_changes || []).length;
    if (!total) {{
      setStatus('还没有填写任何修改。', 'warn');
      return;
    }}
    const blob = new Blob([JSON.stringify(payload, null, 2)], {{ type: 'application/json;charset=utf-8' }});
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    const stamp = new Date().toISOString().slice(0, 19).replace(/[:T]/g, '-');
    a.href = url;
    a.download = 'greyharbor_item_effect_changes_' + stamp + '.json';
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
    setStatus('已导出 ' + total + ' 条修改（正式 ' + payload.changes.length + ' · 待确认 ' + (payload.pending_changes || []).length + '）。', 'ok');
  }}

  async function copyJSON() {{
    const payload = exportPayload();
    const total = payload.changes.length + (payload.pending_changes || []).length;
    if (!total) {{
      setStatus('还没有填写任何修改。', 'warn');
      return;
    }}
    const text = JSON.stringify(payload, null, 2);
    try {{
      await navigator.clipboard.writeText(text);
      setStatus('已复制 ' + total + ' 条修改到剪贴板。', 'ok');
    }} catch (e) {{
      const ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      ta.remove();
      setStatus('已复制 ' + total + ' 条修改。', 'ok');
    }}
  }}

  function importJSON(file) {{
    const reader = new FileReader();
    reader.onload = () => {{
      try {{
        const parsed = JSON.parse(String(reader.result));
        let incoming = {{}};
        let pendingIncoming = {{}};
        if ((parsed && Array.isArray(parsed.changes)) || (parsed && Array.isArray(parsed.pending_changes))) {{
          (parsed.changes || []).forEach(c => {{
            if (c && c.id) incoming[String(c.id)] = String(c.requested_change || c.change || '');
          }});
          (parsed.pending_changes || []).forEach(c => {{
            if (c && c.id) pendingIncoming[String(c.id)] = String(c.requested_change || c.change || '');
          }});
        }} else if (parsed && typeof parsed === 'object') {{
          const pendingIds = new Set(noteCells().map(c => c.dataset.noteId));
          Object.keys(parsed).forEach(k => {{
            if (typeof parsed[k] === 'string') {{
              if (pendingIds.has(k)) pendingIncoming[k] = parsed[k];
              else incoming[k] = parsed[k];
            }}
          }});
        }} else {{
          throw new Error('unsupported');
        }}
        const known = new Set(areas.map(a => a.dataset.id));
        Object.keys(incoming).forEach(k => {{ if (known.has(k)) state[k] = incoming[k]; }});
        const knownPending = new Set(noteCells().map(c => c.dataset.noteId));
        Object.keys(pendingIncoming).forEach(k => {{ if (knownPending.has(k)) state[PENDING_PREFIX + k] = pendingIncoming[k]; }});
        syncAllRows();
        persist();
        setStatus('已导入 ' + (Object.keys(incoming).length + Object.keys(pendingIncoming).length) + ' 条修改（正式 ' + Object.keys(incoming).length + ' · 待确认 ' + Object.keys(pendingIncoming).length + '）。', 'ok');
      }} catch (e) {{
        setStatus('导入失败：文件不是本页面导出的 JSON。', 'warn');
      }}
    }};
    reader.readAsText(file, 'utf-8');
  }}

  areas.forEach(area => {{
    area.addEventListener('input', () => {{
      const id = area.dataset.id;
      const value = area.value;
      if (value.trim()) state[id] = value;
      else delete state[id];
      syncRow(area);
      updateChangedCount();
      clearTimeout(saveTimer);
      saveTimer = setTimeout(persist, 180);
      if (onlyChanged.checked) applyFilter();
    }});
  }});

  [search, filterType, filterRarity, onlyChanged].forEach(el => el.addEventListener('input', applyFilter));
  document.getElementById('btn-export').addEventListener('click', downloadJSON);
  document.getElementById('btn-copy').addEventListener('click', copyJSON);
  document.getElementById('file-import').addEventListener('change', e => {{
    const f = e.target.files && e.target.files[0];
    if (f) importJSON(f);
    e.target.value = '';
  }});
  document.getElementById('btn-clear').addEventListener('click', () => {{
    if (!Object.keys(state).length) return;
    if (!confirm('确认清空所有修改？此操作不可撤销。')) return;
    state = {{}};
    areas.forEach(a => a.value = '');
    noteCells().forEach(c => {{
      c.textContent = '';
      const r = c.closest('tr');
      if (r) r.classList.remove('changed');
    }});
    try {{ localStorage.removeItem(STORAGE_KEY); }} catch (e) {{}}
    syncAllRows();
    setStatus('已清空修改。', 'ok');
  }});
  document.getElementById('btn-reset-filter').addEventListener('click', () => {{
    search.value = '';
    filterType.value = '';
    filterRarity.value = '';
    onlyChanged.checked = false;
    applyFilter();
  }});

  loadState();
  syncAllRows();
  function initNoteCells() {{
    noteCells().forEach(cell => {{
      cell.textContent = state[PENDING_PREFIX + cell.dataset.noteId] || '';
      syncNoteCell(cell);
      cell.addEventListener('input', () => {{
        const key = PENDING_PREFIX + cell.dataset.noteId;
        const value = cell.textContent.trim();
        if (value) state[key] = value;
        else delete state[key];
        syncNoteCell(cell);
        updateChangedCount();
        clearTimeout(saveTimer);
        saveTimer = setTimeout(persist, 180);
      }});
    }});
    updateChangedCount();
  }}
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initNoteCells);
  else initNoteCells();
  if (Object.values(state).some(v => String(v || '').trim())) {{
    setStatus('已从当前浏览器恢复 ' + Object.values(state).filter(v => String(v || '').trim()).length + ' 条修改。', 'ok');
  }} else {{
    setStatus('修改会自动保存在当前浏览器；填写后请导出 JSON。', '');
  }}
}})();
</script>
</body>
</html>'''

    # —— 待确认导入物品（data/items_pending.json）追加到页面最底部，带可编辑备注栏 ——
    import json as _json
    _pp = ROOT / "data" / "items_pending.json"
    _pending = _json.loads(_pp.read_text(encoding="utf-8")) if _pp.exists() else {}
    if _pending:
        _rows = ""
        for _iid, _v in sorted(_pending.items()):
            _w = _v.get("weapon", {})
            _cn = CLASS_NAMES_CN.get(_w.get("class", ""), _w.get("class", ""))
            if _w:
                _pl = int(_w.get("pellets", 1))
                _dt = ("%d×%d" % (int(_w.get("dmg", 0)), _pl)) if _pl > 1 else ("%d" % int(_w.get("dmg", 0)))
                _st = "%s 伤害 · 弹匣 %d · 武器·%s" % (_dt, int(_w.get("mag", 0)), _cn)
            elif _v.get("type") == "melee":
                _m = _v.get("melee", {})
                _st = "伤害 %d · 范围 %d" % (int(_m.get("dmg", 0)), int(_m.get("range", 0)))
            elif _v.get("type") == "armor":
                _st = "护甲 +%d" % int(_v.get("armor", 0))
            elif _v.get("explosive"):
                _st = "投掷物 伤害 %d" % int(_v["explosive"].get("dmg", 0))
            elif _v.get("effect"):
                _st = _json.dumps(_v["effect"], ensure_ascii=False)
            else:
                _st = "—"
            _mask = "<br>".join(_v.get("mask", []))
            _rows += ('<tr><td class="icon-cell"><div class="icon-box"><img src="assets/art/icons/'
                      + _v.get("icon", "") + '.png" onerror="this.style.display=\'none\'"></div></td>'
                      + '<td class="mono">' + _iid + '</td><td><b>' + _v.get("name", "") + '</b></td>'
                      + '<td><span class="badge type-' + _v.get("type", "") + '">' + _v.get("type", "") + '</span></td>'
                      + '<td class="mask-cell">' + _mask + '</td>'
                      + '<td class="num">' + str(int(_v.get("value", 0))) + '</td>'
                      + '<td class="stat-cell">' + _st + '</td>'
                      + '<td class="effect-cell">' + (_v.get("effect_text", "") or "—") + '</td>'
                      + '<td class="note-cell" contenteditable="true" data-note-id="' + _iid + '" data-placeholder="填写修改要求，留空则按原数值导入"></td></tr>')
        _sec = ('<style>\n'
                '.note-th{min-width:220px}\n'
                '.note-cell{min-width:220px;max-width:340px;cursor:text;outline:none}\n'
                '.note-cell:focus{background:rgba(216,168,92,.08);box-shadow:inset 0 0 0 1px #d8a85c}\n'
                '.note-cell:empty::before{content:attr(data-placeholder);color:#6b6357;font-style:italic}\n'
                '#gh-note-bar{position:fixed;right:18px;bottom:18px;display:flex;gap:10px;z-index:99}\n'
                '#gh-note-bar button{background:#2a2318;color:#d8a85c;border:1px solid #d8a85c;border-radius:6px;padding:10px 16px;font-size:14px;cursor:pointer}\n'
                '#gh-note-bar button:hover{background:#d8a85c;color:#141210}\n'
                '#gh-note-status{position:fixed;right:18px;bottom:64px;color:#8fc47f;font-size:13px;z-index:99}\n'
                '</style>\n'
                '<div style="margin-top:40px;border-top:3px solid #d8a85c;padding-top:16px">'
                + '<h2 style="color:#d8a85c">待确认导入物品（' + str(len(_pending)) + ' 件 · 尚未进入游戏）</h2>'
                + '<div class="sub">以下物品按 v8 表设计完毕但未启用。备注栏可直接点击编辑（自动保存在浏览器），随顶部“导出修改 JSON / 复制修改 JSON”一并导出；确认后告知将并入 items.json。</div>'
                + '<div class="table-wrap"><table><thead><tr><th>图标</th><th>ID</th><th>名称</th><th>类别</th><th>占格</th><th>价值</th><th>设计数值</th><th>效果</th><th class="note-th">备注（可编辑）</th></tr></thead>'
                + '<tbody>' + _rows + '</tbody></table></div></div>')
        html_text = html_text.replace("</body>", _sec + "</body>", 1)

    OUT.write_text(html_text, encoding="utf-8")
    print(f"wrote {OUT} rows={len(rows)} items={len(items)} icons={sum(1 for v in items.values() if v.get('icon'))}")


def six_value(value, digits=0):
    if digits:
        return f"{float(value):,.{digits}f}"
    return f"{int(value):,}"


if __name__ == "__main__":
    main()
