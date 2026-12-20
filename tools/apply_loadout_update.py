import json
import os
from PIL import Image

ROOT = r"D:\GreyHarbor"
SRC = r"D:\（1111）桌面文件\解包材料\丧尸背包\Texture2D"
ICON_DIR = os.path.join(ROOT, "assets", "art", "icons")
ITEMS = os.path.join(ROOT, "data", "items.json")
LOOT = os.path.join(ROOT, "data", "loot.json")


def copy_icon(name):
    dst = os.path.join(ICON_DIR, name + ".png")
    if os.path.exists(dst):
        return
    src = os.path.join(SRC, name + ".png")
    if not os.path.exists(src):
        print("missing", name)
        return
    im = Image.open(src).convert("RGBA")
    b = im.split()[3].getbbox()
    if b:
        im = im.crop(b)
    im.save(dst)
    print("icon", name, im.size)


items = json.load(open(ITEMS, encoding="utf-8"))

# 名称 / 图标严格按 V8 表校正。
RENAME = {
    "w_m1911": ("手枪", "icon_handgun_1"),
    "w_smg": ("冲锋枪", "icon_smg_2"),
    "w_m870": ("泵动霰弹枪", "icon_shotgun_2"),
    "w_ak": ("突击步枪", "icon_rifle_5"),
    "w_svd": ("狙击步枪", "icon_rifle_3"),
    "ar_vest": ("防弹插板背心", "ar_vest"),
    "ar_helmet": ("头盔", "ar_helmet"),
    "ammo_box": ("弹药盒", "ac_ammo_case"),
    "stopwatch": ("秒表", "ac_start_timer"),
}
for iid, (name, icon) in RENAME.items():
    if iid in items:
        items[iid]["name"] = name
        items[iid]["icon"] = icon

# 删除完全对不上的“能量饮料”，用表里的咖啡因片替代。
items.pop("energy", None)

# 咖啡因片：1 格消耗品。
items["stimulant"] = {
    "name": "咖啡因片", "en": "Caffeine Pills", "type": "stim", "icon": "ac_stimulant",
    "shape": [1, 1], "mask": ["#"], "value": 30, "rarity": "common", "keep": False,
    "desc": "嚼碎后能短暂压住疲惫，但不能当饭吃。",
    "use": {"stamina": 65},
    "use_text": "恢复 65 体力",
}

# 枪械备用弹匣：-1 为无限（初始手枪），其余为可换弹匣数量。
MAGS = {
    "w_m1911": -1, "w_revolver": 3, "w_smg": 4, "w_pdw": 4, "w_machine_pistol": 4,
    "w_sawed_off": 3, "w_m870": 4, "w_auto_shotgun": 3, "w_ak": 4, "w_lmg": 2,
    "w_gatling": 1, "w_svd": 3, "w_antimateriel_rifle": 2, "w_rail_pistol": 2,
}
for iid, n in MAGS.items():
    if iid in items:
        items[iid]["weapon"]["mags"] = n

# 图标原生朝向：这些图标枪口朝左，世界内需要先水平镜像。
FACE_LEFT = {"w_svd", "w_pdw", "w_antimateriel_rifle", "w_rail_pistol", "w_gatling"}
for iid, it in items.items():
    if it.get("type") == "weapon":
        it["face_left"] = iid in FACE_LEFT

# 近战武器：一把枪 + 一把近战，F 扇形攻击。
MELEE = {
    "w_machete": {
        "name": "砍刀", "en": "Machete", "icon": "icon_melee_3", "mask": ["##"],
        "value": 120, "rarity": "common", "desc": "刀背厚重，砍开挡路的感染者足够用了。",
        "melee": {"dmg": 38, "range": 74.0, "arc": 82.0, "cd": 0.50, "knock": 80.0, "stamina": 8.0, "sound": "melee_blade"},
    },
    "w_crowbar": {
        "name": "撬棍", "en": "Crowbar", "icon": "icon_melee_2", "mask": ["##", "#."],
        "value": 150, "rarity": "uncommon", "desc": "既能撬门，也能把扑上来的脑袋敲偏。",
        "melee": {"dmg": 46, "range": 82.0, "arc": 64.0, "cd": 0.62, "knock": 120.0, "stamina": 10.0, "sound": "melee_blade"},
    },
    "w_club": {
        "name": "棍棒", "en": "Club", "icon": "icon_melee_1", "mask": ["###"],
        "value": 100, "rarity": "common", "desc": "一截包了铁皮的木棍，挥起来范围很大。",
        "melee": {"dmg": 32, "range": 78.0, "arc": 92.0, "cd": 0.55, "knock": 100.0, "stamina": 8.0, "sound": "melee_blade"},
    },
    "w_chainsaw": {
        "name": "电锯", "en": "Chainsaw", "icon": "icon_melee_5", "mask": ["####"],
        "value": 650, "rarity": "rare", "desc": "油味很重，但靠近尸群时没人会嫌它吵。",
        "melee": {"dmg": 66, "range": 66.0, "arc": 70.0, "cd": 0.38, "knock": 40.0, "stamina": 14.0, "sound": "melee_hit"},
    },
}
for iid, data in MELEE.items():
    data["type"] = "melee"
    data["shape"] = [len(data["mask"][0]), len(data["mask"])]
    data["keep"] = True
    items[iid] = data

# 爆炸物：手榴弹 / 管状炸弹 / 炸药 / 阔剑地雷。
EXPLOSIVES = {
    "ex_grenade": {
        "name": "手榴弹", "en": "Grenade", "icon": "ex_grenade", "mask": ["##"],
        "value": 95, "rarity": "uncommon", "desc": "拉环、抛出、卧倒。别在手里数秒。",
        "explosive": {"dmg": 85, "radius": 150.0, "fuse": 1.30, "throw": 420.0, "mode": "throw"},
        "use_text": "投掷 · 85 伤害 / 150 半径",
    },
    "ex_pipe_bomb": {
        "name": "管状炸弹", "en": "Pipe Bomb", "icon": "ex_pipe_bomb", "mask": ["###"],
        "value": 110, "rarity": "uncommon", "desc": "自制引信不太稳，但爆炸范围够大。",
        "explosive": {"dmg": 95, "radius": 135.0, "fuse": 1.10, "throw": 380.0, "mode": "throw"},
        "use_text": "投掷 · 95 伤害 / 135 半径",
    },
    "ex_dynamite": {
        "name": "炸药", "en": "Dynamite", "icon": "ex_dynamite", "mask": ["##", "##"],
        "value": 150, "rarity": "rare", "desc": "一捆老式炸药。引信很短，扔出去就跑。",
        "explosive": {"dmg": 120, "radius": 190.0, "fuse": 1.60, "throw": 340.0, "mode": "throw"},
        "use_text": "投掷 · 120 伤害 / 190 半径",
    },
    "ex_claymore": {
        "name": "阔剑地雷", "en": "Claymore", "icon": "ex_claymore", "mask": ["###", "#.."],
        "value": 130, "rarity": "rare", "desc": "布置后靠近的感染者会触发扇形爆炸。",
        "explosive": {"dmg": 110, "radius": 160.0, "fuse": 0.45, "trigger": 78.0, "mode": "claymore"},
        "use_text": "布置 · 110 伤害 / 160 半径",
    },
}
for iid, data in EXPLOSIVES.items():
    data["type"] = "explosive"
    data["shape"] = [len(data["mask"][0]), len(data["mask"])]
    data["keep"] = False
    items[iid] = data

for iid, data in items.items():
    icon = str(data.get("icon", ""))
    if icon and not os.path.exists(os.path.join(ICON_DIR, icon + ".png")):
        copy_icon(icon)

with open(ITEMS, "w", encoding="utf-8") as f:
    json.dump(items, f, ensure_ascii=False, indent=2)

# 掉落池：补近战 / 爆炸物 / 咖啡因片，删能量饮料。
loot = json.load(open(LOOT, encoding="utf-8"))
for key in loot:
    loot[key]["items"] = [i for i in loot[key].get("items", []) if i != "energy"]
loot["med"]["items"] += ["stimulant"]
loot["supply"]["items"] += ["stimulant"]
loot["weapon"]["items"] += ["w_machete", "w_crowbar", "w_club", "w_chainsaw"]
loot["military"]["items"] += ["w_machete", "w_crowbar", "w_chainsaw", "ex_grenade", "ex_pipe_bomb", "ex_claymore"]
loot["ammo"]["items"] += ["ex_grenade", "ex_pipe_bomb"]
loot["tool"]["items"] += ["ex_dynamite"]
with open(LOOT, "w", encoding="utf-8") as f:
    json.dump(loot, f, ensure_ascii=False, indent=2)

print("items", len(items))
print("missing icons", [k for k, v in items.items() if v.get("icon") and not os.path.exists(os.path.join(ICON_DIR, v["icon"] + ".png"))])
