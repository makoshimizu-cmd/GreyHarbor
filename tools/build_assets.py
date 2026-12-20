# -*- coding: utf-8 -*-
"""Copy / process assets from the unpacked 丧尸背包 folder into the Godot project."""
import os
import math
import wave
import audioop
import random
from PIL import Image, ImageDraw, ImageFilter, ImageChops, ImageEnhance

SRC = r"D:\（1111）桌面文件\解包材料\丧尸背包"
TEX = os.path.join(SRC, "Texture2D")
FONT = os.path.join(SRC, "Font")
AUD = os.path.join(SRC, "AudioClip")

ROOT = r"D:\GreyHarbor"
A = os.path.join(ROOT, "assets")
DIRS = {
    "font": os.path.join(A, "fonts"),
    "char": os.path.join(A, "art", "char"),
    "terrain": os.path.join(A, "art", "terrain"),
    "icon": os.path.join(A, "art", "icons"),
    "fx": os.path.join(A, "art", "fx"),
    "prop": os.path.join(A, "art", "props"),
    "light": os.path.join(A, "art", "light"),
    "bg": os.path.join(A, "art", "bg"),
    "sfx": os.path.join(A, "audio", "sfx"),
    "bgm": os.path.join(A, "audio", "bgm"),
    "data": os.path.join(ROOT, "data"),
}
for d in DIRS.values():
    os.makedirs(d, exist_ok=True)

random.seed(20261023)


def tex(name):
    return Image.open(os.path.join(TEX, name)).convert("RGBA")


def trim(im):
    bbox = im.split()[3].getbbox()
    return im.crop(bbox) if bbox else im


def fit_height(im, h):
    w = max(1, int(round(im.width * h / im.height)))
    return im.resize((w, h), Image.LANCZOS)


def save(im, key, name):
    p = os.path.join(DIRS[key], name)
    im.save(p)
    print("  ->", p, im.size)


def radial_mask(size, power=1.0, blur=0):
    m = Image.new("L", (size, size), 0)
    px = m.load()
    c = (size - 1) / 2.0
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - c, y - c) / c
            v = max(0.0, 1.0 - d) ** power
            px[x, y] = int(255 * min(1.0, v))
    if blur:
        m = m.filter(ImageFilter.GaussianBlur(blur))
    return m


def noisy_blob_mask(size, seed, radius=0.82, softness=0.35, lumps=7, blur=3):
    rnd = random.Random(seed)
    ph = [rnd.uniform(0, math.tau) for _ in range(lumps)]
    amp = [rnd.uniform(0.03, 0.10) for _ in range(lumps)]
    m = Image.new("L", (size, size), 0)
    px = m.load()
    c = (size - 1) / 2.0
    for y in range(size):
        for x in range(size):
            dx, dy = (x - c) / c, (y - c) / c
            d = math.hypot(dx, dy)
            ang = math.atan2(dy, dx)
            r = radius
            for i in range(lumps):
                r += amp[i] * math.sin(ang * (i + 2) + ph[i])
            a = (r - d) / max(0.001, softness)
            m.putpixel((x, y), int(255 * max(0.0, min(1.0, a))))
    return m.filter(ImageFilter.GaussianBlur(blur))


def bake_shadow(im, offset=(10, 14), blur=9, alpha=150):
    pad = blur * 2 + 4
    W, H = im.width + pad * 2, im.height + pad * 2
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    a = im.split()[3].point(lambda v: int(v * alpha / 255))
    sh = Image.new("RGBA", im.size, (0, 0, 0, 255))
    sh.putalpha(a)
    shadow.paste(sh, (pad + offset[0], pad + offset[1]), sh)
    shadow = shadow.filter(ImageFilter.GaussianBlur(blur))
    out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    out.alpha_composite(shadow)
    out.alpha_composite(im, (pad, pad))
    return out


# --------------------------------------------------------------------------------------
# fonts
# --------------------------------------------------------------------------------------
print("fonts")
for src, dst in [
    ("NotoSansSC-SemiBold.ttf", "NotoSansSC-SemiBold.ttf"),
    ("Anton-Regular.ttf", "Anton-Regular.ttf"),
    ("PerfectDOSVGA437.ttf", "PerfectDOSVGA437.ttf"),
]:
    with open(os.path.join(FONT, src), "rb") as f:
        data = f.read()
    with open(os.path.join(DIRS["font"], dst), "wb") as f:
        f.write(data)
    print("  ->", dst, len(data) // 1024, "KB")

# --------------------------------------------------------------------------------------
# characters
# --------------------------------------------------------------------------------------
print("characters")
CHAR_MAP = {
    "player": ("pack_cs_art_4.png", 300),
    "walker": ("frame_003.png", 240),
    "runner": ("frame_013.png", 230),
    "nurse": ("frame_005.png", 235),
    "brute": ("frame_001.png", 320),
    "spitter": ("frame_011.png", 260),
    "bloater": ("frame_008.png", 250),
    "boss": ("frame_010.png", 360),
    "survivor_alt": ("frame_007.png", 260),
    "hazmat": ("frame_000.png", 250),
}
for name, (f, h) in CHAR_MAP.items():
    im = trim(tex(f))
    im = fit_height(im, h)
    save(im, "char", name + ".png")

# portraits
for src, dst in [("face_0.png", "face_player.png"), ("face_3.png", "face_medic.png")]:
    im = trim(tex(src))
    save(fit_height(im, 256), "char", dst)

# camp standee
im = trim(tex("pack_cs_art_4.png"))
save(fit_height(im, 900), "char", "survivor_full.png")

# --------------------------------------------------------------------------------------
# terrain + backgrounds
# --------------------------------------------------------------------------------------
print("terrain / bg")
for n in ["terr_forest", "terr_grass", "terr_rock", "terr_rubble", "terr_sand", "terr_waste", "terr_water"]:
    im = tex(n + ".png")
    save(im, "terrain", n.replace("terr_", "") + ".png")

for n in ["bg_street_i6", "bg_street_i8", "bg_market_i8", "bg_forest_i8", "bg_hospital_i2"]:
    im = tex(n + ".png")
    save(im, "bg", n.replace("bg_", "") + ".png")

# --------------------------------------------------------------------------------------
# icons
# --------------------------------------------------------------------------------------
print("icons")
ICONS = [
    "icon_handgun_1", "icon_handgun_2", "icon_handgun_8",
    "icon_smg_1", "icon_smg_2", "icon_smg_3", "icon_smg_5", "icon_smg_7",
    "icon_shotgun_1", "icon_shotgun_2", "icon_shotgun_4", "icon_rifle_3", "icon_rifle_4",
    "icon_rifle_5", "icon_rifle_6",
    "icon_melee_1", "icon_melee_2", "icon_melee_3", "icon_melee_4", "icon_melee_5",
    "ar_vest", "ar_plate_armor", "ar_helmet",
    "ac_first_aid_kit", "ac_medical_stim", "ac_ammo_case", "ac_dot_sight",
    "ac_high_scope", "ac_weight_grip", "ac_gun_toolkit", "ac_ballistic_pad",
    "ac_luxury_watch", "ac_start_timer", "uq_luxury_jacket", "uq_twin_fang",
    "ac_stimulant", "ac_mag_case", "ac_laser_sight", "ac_ration_pouch",
    "ac_tool_pouch", "ac_reagent_case", "ac_brass_bag", "ac_quick_holster",
    "ac_auto_injector", "ac_ballistic_vest", "ac_iron_apron", "ac_riot_shield",
    "ac_spare_mag", "ac_weapon_cleaner", "ac_rescue_light", "ac_hand_siren",
    "ac_ammo_belt", "ac_ap_pack", "ac_armor_plate", "ac_long_barrel", "ac_muzzle_brake",
    "ac_drum_mag", "ac_laser_pointer", "ac_iron_sight", "ac_reinforced_stock",
    "ac_grip_tape", "ac_high_power_laser", "ac_quick_mag_pouch", "ac_gun_oil",
    "ac_recoil_pad", "ac_rangefinder", "ac_ballistic_panel", "ac_combat_harness",
    "ex_grenade", "ex_pipe_bomb", "ex_dynamite", "ex_claymore", "scrap",
    "res_ammo_1", "res_food", "hud_tool_medkit", "uq_master_key", "uq_spike_bat",
    "icon_acc_1", "icon_armor_1", "icon_melee_1",
]
ICON_ALIASES = {
    "ac_ration_pouch": "ac_powder_pouch",
    "scrap": "pack_adb_scrap",
}
for n in ICONS:
    src_name = ICON_ALIASES.get(n, n)
    p = os.path.join(TEX, src_name + ".png")
    if not os.path.exists(p):
        print("  missing", n)
        continue
    save(trim(tex(src_name + ".png")), "icon", n + ".png")

# --------------------------------------------------------------------------------------
# fx
# --------------------------------------------------------------------------------------
print("fx")
FX = [
    "fx_gun", "vfx_blood_burst", "vfx_blood_hit", "vfx_spark", "vfx_dust",
    "gib_0", "gib_1", "gib_2", "gib_3", "gib_4", "gib_5", "gib_6",
    "eshot_spit", "eshot_acid", "eshot_bone", "fire_flame", "fire_ring",
    "life_orb", "life_cloud2", "barrier_4", "barrier_5", "barrier_2",
    "earth_rock_muddy", "fog_full", "fog_thin",
]
for n in FX:
    p = os.path.join(TEX, n + ".png")
    if not os.path.exists(p):
        print("  missing", n)
        continue
    save(tex(n + ".png"), "fx", n + ".png")

# --------------------------------------------------------------------------------------
# generated props
# --------------------------------------------------------------------------------------
print("props")


def prop_from_tile(tile, name, size, seed, radius=0.8, h=210, shadow=True, darken=1.0, rim=True):
    src = tex(tile + ".png").resize((size + 40, size + 40), Image.LANCZOS)
    mask = noisy_blob_mask(size + 40, seed, radius=radius, softness=0.30, lumps=8, blur=3)
    texc = src.crop((20, 20, 20 + size, 20 + size))
    mask = mask.crop((20, 20, 20 + size, 20 + size))
    if darken != 1.0:
        texc = ImageEnhance.Brightness(texc).enhance(darken)
    if rim:
        edge = ImageChops.subtract(mask, mask.filter(ImageFilter.MinFilter(7)))
        rim_im = Image.new("RGBA", (size, size), (10, 12, 10, 0))
        rim_im.putalpha(edge.point(lambda v: v // 2))
        texc.alpha_composite(rim_im)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(texc, (0, 0), mask)
    if shadow:
        out = bake_shadow(out, offset=(6, 10), blur=8, alpha=130)
    return fit_height(out, h)


# trees / bushes
for i in range(3):
    im = prop_from_tile("terr_forest", "tree", 230 + i * 40, 100 + i, 0.86, h=230 + i * 25)
    # add a few highlights for a canopy feel
    save(im, "prop", "tree_%d.png" % i)

for i in range(3):
    im = prop_from_tile("terr_forest", "bush", 110 + i * 20, 200 + i, 0.92, h=90 + i * 12, darken=0.95)
    save(im, "prop", "bush_%d.png" % i)

for i in range(3):
    tile = "terr_rock" if i != 1 else "terr_mountain"
    im = prop_from_tile(tile, "rock", 150 + i * 35, 300 + i, 0.88, h=125 + i * 22, darken=0.9)
    save(im, "prop", "rock_%d.png" % i)

for i in range(2):
    im = prop_from_tile("terr_rubble", "rubble_pile", 170 + i * 30, 400 + i, 0.9, h=105 + i * 15, darken=1.05)
    save(im, "prop", "rubble_%d.png" % i)


def wood_crate(w, h, seed, base=(104, 72, 44)):
    rnd = random.Random(seed)
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rectangle((3, 3, w - 4, h - 4), fill=base + (255,))
    # planks
    step = max(14, w // 4)
    for x in range(4, w - 4, step):
        d.line((x, 4, x, h - 5), fill=(38, 26, 18, 255), width=2)
        d.line((x + 2, 4, x + 2, h - 5), fill=(145, 104, 64, 120), width=1)
    # metal braces
    d.rectangle((3, 3, 12, h - 4), fill=(52, 50, 46, 255))
    d.rectangle((w - 13, 3, w - 4, h - 4), fill=(52, 50, 46, 255))
    d.rectangle((3, 3, w - 4, 12), fill=(52, 50, 46, 255))
    d.rectangle((3, h - 13, w - 4, h - 4), fill=(52, 50, 46, 255))
    d.rectangle((3, 3, w - 4, h - 4), outline=(22, 20, 17, 255), width=2)
    # stencilled mark
    d.rectangle((w // 2 - 10, h // 2 - 4, w // 2 + 10, h // 2 + 4), outline=(200, 170, 90, 110), width=2)
    # grunge
    n = Image.effect_noise((w, h), 90).convert("L")
    n = n.filter(ImageFilter.GaussianBlur(0.6))
    rust = Image.new("RGBA", (w, h), (60, 40, 24, 0))
    rust.putalpha(n.point(lambda v: int(min(70, max(0, v - 100)))))
    im.alpha_composite(rust)
    return bake_shadow(im, offset=(5, 7), blur=6, alpha=130)


save(wood_crate(84, 84, 1), "prop", "crate_0.png")
save(wood_crate(66, 104, 2), "prop", "crate_1.png")


def barrel(seed, base=(92, 72, 46)):
    rnd = random.Random(seed)
    s = 86
    im = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for r in range(s // 2, 0, -1):
        k = r / (s / 2)
        col = (int(base[0] * (0.55 + 0.55 * (1 - k))), int(base[1] * (0.55 + 0.55 * (1 - k))), int(base[2] * (0.55 + 0.55 * (1 - k))), 255)
        d.ellipse((s / 2 - r, s / 2 - r, s / 2 + r, s / 2 + r), fill=col)
    for rr in (34, 26, 12):
        d.ellipse((s / 2 - rr, s / 2 - rr, s / 2 + rr, s / 2 + rr), outline=(40, 36, 30, 200), width=2)
    d.ellipse((s / 2 - 8, s / 2 - 12, s / 2 + 6, s / 2 + 2), fill=(150, 130, 96, 120))
    # rust spots
    for _ in range(12):
        x, y = rnd.randint(14, s - 14), rnd.randint(14, s - 14)
        r = rnd.randint(2, 6)
        d.ellipse((x, y, x + r, y + r), fill=(112, 52, 24, rnd.randint(60, 140)))
    return bake_shadow(im, offset=(5, 8), blur=6, alpha=140)


save(barrel(11), "prop", "barrel_0.png")
save(barrel(12, (70, 82, 66)), "prop", "barrel_1.png")


def car(seed, body=(92, 44, 36)):
    rnd = random.Random(seed)
    w, h = 104, 196
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    # wheels
    d.rounded_rectangle((0, 30, 14, 70), 4, fill=(24, 24, 24, 255))
    d.rounded_rectangle((w - 14, 30, w, 70), 4, fill=(24, 24, 24, 255))
    d.rounded_rectangle((0, h - 72, 14, h - 32), 4, fill=(24, 24, 24, 255))
    d.rounded_rectangle((w - 14, h - 72, w, h - 32), 4, fill=(24, 24, 24, 255))
    # body
    d.rounded_rectangle((8, 6, w - 9, h - 7), 14, fill=body + (255,))
    d.rounded_rectangle((12, 12, w - 13, h - 13), 11, fill=(int(body[0] * .8), int(body[1] * .8), int(body[2] * .8), 255))
    # hood / roof
    d.rounded_rectangle((16, 20, w - 17, 66), 8, fill=(int(body[0] * .65), int(body[1] * .65), int(body[2] * .65), 255))
    d.rounded_rectangle((16, h - 74, w - 17, h - 22), 8, fill=(int(body[0] * .65), int(body[1] * .65), int(body[2] * .65), 255))
    # windshield
    d.rounded_rectangle((18, 66, w - 19, 100), 6, fill=(60, 78, 86, 235))
    d.rounded_rectangle((18, 148, w - 19, 174), 5, fill=(52, 68, 74, 235))
    d.line((w // 2, 68, w // 2, 98), fill=(30, 40, 44, 255), width=2)
    # cracks
    for _ in range(5):
        x1, y1 = rnd.randint(24, w - 26), rnd.randint(70, 96)
        d.line((x1, y1, x1 + rnd.randint(-12, 12), y1 + rnd.randint(-10, 10)), fill=(200, 210, 210, 120), width=1)
    # roof
    d.rounded_rectangle((20, 100, w - 21, 148), 7, fill=(int(body[0] * .55), int(body[1] * .55), int(body[2] * .55), 255))
    # rust
    for _ in range(26):
        x, y = rnd.randint(12, w - 16), rnd.randint(10, h - 16)
        r = rnd.randint(2, 9)
        d.ellipse((x, y, x + r, y + r), fill=(120, 56, 26, rnd.randint(45, 115)))
    d.rounded_rectangle((8, 6, w - 9, h - 7), 14, outline=(18, 16, 14, 255), width=2)
    return bake_shadow(im, offset=(8, 12), blur=9, alpha=160)


save(car(21, (86, 44, 38)), "prop", "car_0.png")
save(car(22, (40, 56, 66)), "prop", "car_1.png")
save(car(23, (74, 74, 62)), "prop", "car_2.png")


def container(seed):
    rnd = random.Random(seed)
    w, h = 268, 100
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, w - 1, h - 1), fill=(74, 60, 46, 255))
    for x in range(4, w - 4, 9):
        d.line((x, 3, x, h - 4), fill=(56, 45, 35, 255), width=2)
        d.line((x + 3, 3, x + 3, h - 4), fill=(104, 86, 64, 90), width=1)
    d.rectangle((0, 0, w - 1, h - 1), outline=(24, 20, 17, 255), width=3)
    d.rectangle((w - 62, 2, w - 60, h - 3), fill=(36, 30, 24, 255))
    d.rectangle((w - 58, 8, w - 8, h - 9), outline=(38, 32, 26, 255), width=2)
    # lock bars
    d.line((w - 34, 0, w - 34, h), fill=(46, 40, 33, 255), width=5)
    for _ in range(30):
        x, y = rnd.randint(2, w - 10), rnd.randint(2, h - 10)
        d.ellipse((x, y, x + rnd.randint(2, 10), y + rnd.randint(1, 5)), fill=(120, 52, 24, rnd.randint(30, 90)))
    return bake_shadow(im, offset=(10, 14), blur=10, alpha=170)


save(container(31), "prop", "container.png")


def sandbag_wall(seed):
    rnd = random.Random(seed)
    w, h = 250, 92
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    rows = [(0, 34), (28, 62), (56, 90)]
    for ri, (y0, y1) in enumerate(rows):
        x = 4 + (ri % 2) * 12
        while x < w - 30:
            ww = rnd.randint(44, 62)
            col = (144 + rnd.randint(-14, 14), 126 + rnd.randint(-12, 12), 88 + rnd.randint(-12, 12), 255)
            d.rounded_rectangle((x, y0, min(w - 2, x + ww), y1), ww // 4, fill=col, outline=(62, 52, 34, 220), width=2)
            d.arc((x + 4, y0 + 2, min(w - 6, x + ww - 4), y1 - 2), 200, 340, fill=(190, 172, 128, 110), width=2)
            x += ww - 6
    return bake_shadow(im, offset=(6, 10), blur=7, alpha=150)


save(sandbag_wall(41), "prop", "sandbag.png")


def tent():
    w, h = 190, 128
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.polygon([(w // 2, 4), (w - 10, h - 12), (10, h - 12)], fill=(62, 76, 48, 255))
    d.polygon([(w // 2, 4), (w - 10, h - 12), (w // 2, h - 20)], fill=(48, 60, 38, 255))
    d.line((w // 2, 6, w // 2, h - 14), fill=(30, 38, 24, 255), width=3)
    d.polygon([(w // 2 - 24, h - 12), (w // 2, h - 12), (w // 2, h - 48)], fill=(20, 22, 18, 255))
    d.line((10, h - 12, w - 10, h - 12), fill=(24, 28, 20, 255), width=4)
    return bake_shadow(im, offset=(6, 8), blur=7, alpha=120)


save(tent(), "prop", "tent.png")


def campfire():
    s = 96
    im = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for i in range(10):
        a = i / 10.0 * math.tau
        x, y = s / 2 + math.cos(a) * 34, s / 2 + math.sin(a) * 34
        d.ellipse((x - 7, y - 5, x + 7, y + 5), fill=(78, 74, 66, 255), outline=(30, 28, 24, 255), width=2)
    d.rectangle((s / 2 - 22, s / 2 - 6, s / 2 + 22, s / 2 + 4), fill=(60, 38, 24, 255))
    d.rectangle((s / 2 - 20, s / 2 - 2, s / 2 + 20, s / 2 + 8), fill=(48, 30, 20, 255))
    for r, col in [(18, (196, 74, 24, 190)), (11, (240, 140, 40, 210)), (5, (255, 220, 120, 230))]:
        d.ellipse((s / 2 - r, s / 2 - r + 4, s / 2 + r, s / 2 + r + 4), fill=col)
    return bake_shadow(im, offset=(4, 6), blur=5, alpha=110)


save(campfire(), "prop", "campfire.png")

# dead tree: trunk + branches, generated with lines
im = Image.new("RGBA", (200, 200), (0, 0, 0, 0))
d = ImageDraw.Draw(im)
d.line((100, 180, 100, 70), fill=(52, 40, 30, 255), width=9)
for ang, ln in [(-60, 55), (-120, 50), (-30, 44), (-150, 40), (-80, 65), (-100, 58)]:
    a = math.radians(ang)
    x2, y2 = 100 + math.cos(a) * ln, 70 + math.sin(a) * ln
    d.line((100, 100, x2, y2), fill=(46, 34, 26, 255), width=5)
    d.line((x2, y2, x2 + math.cos(a + .6) * 22, y2 + math.sin(a + .6) * 22), fill=(42, 30, 22, 255), width=2)
im = im.rotate(-32, expand=True, resample=Image.BICUBIC)
save(fit_height(bake_shadow(im, offset=(8, 12), blur=8, alpha=150), 175), "prop", "dead_tree.png")

# pond：水面 + 湿润岸线 + 暗色内缘 + 涟漪
water = tex("terr_water.png").resize((760, 560), Image.LANCZOS)
pmask = noisy_blob_mask(760, 777, radius=0.86, softness=0.18, lumps=9, blur=5).resize((760, 560))
pond = Image.new("RGBA", (760, 560), (0, 0, 0, 0))
pond.paste(water, (0, 0), pmask)
shore = ImageChops.subtract(pmask.filter(ImageFilter.MaxFilter(31)), pmask)
sand_ring = Image.new("RGBA", (760, 560), (78, 70, 54, 255))
sand_ring.putalpha(shore.point(lambda v: int(v * 0.75)))
pond.alpha_composite(sand_ring)
inner = ImageChops.subtract(pmask, pmask.filter(ImageFilter.MinFilter(21)))
dark_ring = Image.new("RGBA", (760, 560), (12, 20, 18, 255))
dark_ring.putalpha(inner.point(lambda v: int(v * 0.35)))
pond.alpha_composite(dark_ring)
pd = ImageDraw.Draw(pond)
prnd = random.Random(5)
for i in range(26):
    rx, ry = prnd.randint(90, 670), prnd.randint(80, 480)
    rw = prnd.randint(20, 90)
    pd.arc((rx, ry, rx + rw, ry + rw * 0.5), 200, 340, fill=(190, 210, 205, prnd.randint(20, 60)), width=1)
save(pond, "prop", "pond.png")

# --------------------------------------------------------------------------------------
# light + decal textures
# --------------------------------------------------------------------------------------
print("light")
rad = Image.new("RGBA", (256, 256), (255, 255, 255, 0))
m = radial_mask(256, 1.8, 2)
rad.putalpha(m)
save(rad, "light", "radial.png")

glow = Image.new("RGBA", (128, 128), (255, 255, 255, 0))
glow.putalpha(radial_mask(128, 2.6, 1))
save(glow, "light", "glow.png")

# cone pointing right
S = 512
cone = Image.new("RGBA", (S, S), (255, 255, 255, 0))
px = cone.load()
c = S / 2
for y in range(S):
    for x in range(S):
        dx, dy = x - c, y - c
        dist = math.hypot(dx, dy)
        ang = abs(math.atan2(dy, dx))
        if dist > S / 2 or ang > math.radians(31):
            continue
        a1 = 1.0 - min(1.0, ang / math.radians(31))
        a1 = a1 ** 1.5
        a2 = max(0.0, 1.0 - dist / (S / 2)) ** 0.55
        px[x, y] = (255, 255, 255, int(255 * a1 * a2))
save(cone, "light", "cone.png")

shadow = Image.new("RGBA", (128, 64), (0, 0, 0, 0))
shadow.putalpha(radial_mask(128, 1.4, 3).resize((128, 64)))
save(shadow, "light", "shadow.png")


def blood_decal(seed):
    rnd = random.Random(seed)
    S = 160
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.ellipse((40, 40, 120, 120), fill=(74, 12, 12, 235))
    for _ in range(26):
        a = rnd.uniform(0, math.tau)
        r = rnd.uniform(20, 62)
        x, y = 80 + math.cos(a) * r, 80 + math.sin(a) * r
        rr = rnd.uniform(2, 11)
        d.ellipse((x - rr, y - rr, x + rr, y + rr), fill=(74, 12, 12, rnd.randint(120, 230)))
    im = im.filter(ImageFilter.GaussianBlur(1.2))
    return im


for i in range(3):
    save(blood_decal(51 + i), "fx", "blood_decal_%d.png" % i)

# --------------------------------------------------------------------------------------
# audio
# --------------------------------------------------------------------------------------
print("audio")


def convert_wav(src, dst, seconds=85, rate=22050):
    with wave.open(src, "rb") as w:
        n = w.getnframes()
        ch = w.getnchannels()
        sw = w.getsampwidth()
        fr = w.getframerate()
        frames = w.readframes(min(n, int(fr * seconds)))
    if sw != 2:
        frames = audioop.lin2lin(frames, sw, 2)
    if ch == 2:
        frames = audioop.tomono(frames, 2, 0.5, 0.5)
    if fr != rate:
        frames, _ = audioop.ratecv(frames, 2, 1, fr, rate, None)
    # fade the last 1.2 s so looping is less jarring
    total = len(frames)
    fade = int(rate * 1.2) * 2
    if total > fade:
        head = frames[:total - fade]
        tail = audioop.mul(frames[total - fade:], 2, 1.0)
        tail = bytearray(tail)
        for i in range(0, len(tail) - 1, 2):
            k = 1.0 - (i / len(tail))
            v = int.from_bytes(tail[i:i + 2], "little", signed=True)
            v = int(v * k)
            tail[i:i + 2] = int(v).to_bytes(2, "little", signed=True)
        frames = head + bytes(tail)
    with wave.open(dst, "wb") as o:
        o.setnchannels(1)
        o.setsampwidth(2)
        o.setframerate(rate)
        o.writeframes(frames)


BGM = {
    "bgm_title.wav": "title.wav",
    "bgm_map.wav": "camp.wav",
    "bgm_battle.wav": "raid.wav",
    "amb_ruins.wav": "ambient.wav",
}
for src, dst in BGM.items():
    sp = os.path.join(AUD, src)
    if os.path.exists(sp):
        dp = os.path.join(DIRS["bgm"], dst)
        convert_wav(sp, dp)
        print("  ->", dst, round(os.path.getsize(dp) / 1024 / 1024, 2), "MB")

SFX = [
    "gun_handgun", "gun_rifle", "gun_shotgun", "gun_smg", "reload_start", "reload_done",
    "enemy_impact", "enemy_die", "enemy_shot_acid", "enemy_shot_spit", "player_hurt",
    "loot_pickup", "ui_button", "ui_button_heavy", "ui_grab", "ui_place", "ui_rotate",
    "ui_error", "ui_cancel", "melee_blade", "melee_hit", "wave_start", "zombie_groan",
    "wounded", "jingle_escape", "jingle_defeat", "shop_buy", "reward_get", "raid_siren",
    "boss_roar", "boss_die_voice", "armor_break", "bump", "tv_static", "tv_click",
    "intro_boom", "intro_tick", "crit", "craft", "level_up", "fac_camp", "fac_scavenge",
    "pry_door", "fog_clear", "event_warn", "enemy_charge_warn", "enemy_bomb_warn",
]
for n in SFX:
    sp = os.path.join(AUD, n + ".wav")
    if not os.path.exists(sp):
        print("  missing sfx", n)
        continue
    with open(sp, "rb") as f:
        data = f.read()
    with open(os.path.join(DIRS["sfx"], n + ".wav"), "wb") as f:
        f.write(data)

print("done")
