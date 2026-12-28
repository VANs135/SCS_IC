# -*- coding: utf-8 -*-
"""Import Iron Curtain (SCS #23) snapshot -> data/works/ic engine data pack.

Source (frozen snapshot, isolated from user's live map edits):
  _工作文件/ic/src/works-ic/          rules/profile/units/markers/charts/scenarios/reinforcements
  _工作文件/ic/src/map/_terr/         map_hexes / map_edges_v2 / entry_areas / ...
  _工作文件/ic/src/map/_标定/         grid_fit / map_boxes（印面盒轨外框与格位）
Output:
  data/works/ic/                      engine-format work pack
  assets/map/ic.png, assets/counters/ic/  (already copied by snapshot)

Discipline: no fabricated data. Gaps (missing edge columns, misjudged cities)
are reported, not papered over with neighbouring-work values.
"""
import json, sys, io, math, shutil, re
from pathlib import Path

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8")
ROOT = Path(r"E:\Project_SCS\SCS_IC")
SRC = ROOT / "_工作文件" / "ic" / "src"
DB = SRC / "works-ic"
TERR = SRC / "map" / "_terr"
CAL = SRC / "map" / "_标定"
OUT = ROOT / "data" / "works" / "ic"
# live works-ic 的元数据（版本/状态/数据审计）是 L3 源头；导入时原样带入 data pack，
# 不再在导入器里写死过期版本号与“后续缺口”备注。
SRC_WORK = {}
if (DB / "work.json").exists():
    with open(DB / "work.json", encoding="utf-8") as _f:
        SRC_WORK = json.load(_f)
OUT.mkdir(parents=True, exist_ok=True)
(OUT / "scenarios").mkdir(exist_ok=True)


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def dump(p, obj):
    with open(p, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)


REPORT = []


def log(*a):
    line = " ".join(str(x) for x in a)
    REPORT.append(line)
    print(line)


# ---------------------------------------------------------------- map
grid = load(CAL / "grid_fit.json")["grid"]
R = float(grid["R"])
W = float(grid["W"])
PITCH = float(grid["pitch"])
X0, Y0, A0, B0 = grid["X0"], grid["Y0"], grid["A0"], grid["B0"]

hexsrc = load(TERR / "map_hexes.json")
EDGE_SRC = load(TERR / "map_edges_v2.json")
edges = EDGE_SRC["items"]
items = hexsrc["items"]
# 快照刷新记录（tools/sync_ic_map_snapshot.py 写）：来源时刻/版本/哈希，写进 meta 便于溯源。
SNAP_MANIFEST = SRC / "map" / "_snapshot.json"
SNAP_META = load(SNAP_MANIFEST) if SNAP_MANIFEST.exists() else {}
SNAP_FILES = SNAP_META.get("files", {})


def snap_rec(rel):
    r = SNAP_FILES.get(rel) or {}
    return {"sha256_12": str(r.get("sha256", ""))[:12], "mtime": r.get("mtime", "")}


# 5.3b：每格国别（快照 country_assign.json，编辑器目检辅助数据；空串=快照没标到）。
# 注意：它只给 5.3b 入场池用；3.1f 的国界限制读格边 border_class（见 BORDER_TOKEN）。
COUNTRY_SRC = load(TERR / "country_assign.json")
COUNTRY_OF = COUNTRY_SRC.get("items", {})

# IC edge code scheme: 1=NE 2=E 3=SE 4=SW 5=W 6=NW.
# Engine HexGrid DIRECTIONS = [N, NE, SE, S, SW, NW]; in map-mode the slot names
# are opaque channels, so map IC codes onto engine slots consistently:
#   engine N  <- IC code 2 (E)
#   engine NE <- IC code 1 (NE)
#   engine SE <- IC code 3 (SE)
#   engine S  <- IC code 5 (W)
#   engine SW <- IC code 4 (SW)
#   engine NW <- IC code 6 (NW)
CODE_TO_SLOT = {"2": "N", "1": "NE", "3": "SE", "5": "S", "4": "SW", "6": "NW"}
SLOT_ORDER = ["N", "NE", "SE", "S", "SW", "NW"]
SLOT_TO_CODE = {v: k for k, v in CODE_TO_SLOT.items()}

SETTLE_MAP = {"major": "Major City", "city": "City", "MajorCity": "Major City",
              "City": "City", "none": None, None: None}


def water_token(wc):
    if not wc:
        return None
    s = str(wc).lower()
    if "major" in s:
        return "major_river"
    if "sea" in s or "ocean" in s or "coast" in s:
        return "sea_line"
    if "river" in s or "canal" in s:
        return "river"
    return None


# 国界按类别落格边 token（live map_edges_v2 的 border_classes）：6.0c 只拦构成铁幕的边
# （1945 两本按 3.1d-2 用 1945 接触线），3.1f 拦 national / 铁幕（铁幕本身就是国境线的一段）。
# 一条边可以同时压着多条分界线（印面上刺网、亮红接触线、暗红国界常并排走同一格边），
# 库自 2.9 起用 border_classes 列表记录，这里逐类落 token（如 border_iron_curtain+border_loc_1945）。
BORDER_TOKEN = {"iron_curtain": "border_iron_curtain", "national": "border_national",
                "loc_1945": "border_loc_1945"}


def border_classes_of(rec):
    """本边压着的印面线类别。live 2.9 起读 border_classes（列表），老库退回单值 border_class。"""
    cls = rec.get("border_classes")
    if isinstance(cls, list):
        out = [str(c) for c in cls if str(c) in BORDER_TOKEN]
        if out:
            return out
    c = str(rec.get("border_class") or "")
    return [c] if c in BORDER_TOKEN else []


def border_tokens(rec):
    if not rec.get("border"):
        return []
    cls = border_classes_of(rec)
    if not cls:
        return ["border"]
    return [BORDER_TOKEN[c] for c in cls]


def edge_tokens(rec):
    """Composite hexside token string from an edge record."""
    toks = []
    wt = water_token(rec.get("water_class"))
    if wt:
        toks.append(wt)
    if rec.get("coast") and "sea_line" not in toks:
        toks.append("sea_line")
    rc = rec.get("road_colors") or []
    if rec.get("road") or rc:
        if "white" in rc:
            toks.append("road_white")
        if "gray" in rc:
            toks.append("road_gray")
        if "yellow" in rc:
            toks.append("road_yellow")
        if not rc:
            toks.append("road_secondary")
    if rec.get("rail"):
        toks.append("railroad")
    if rec.get("bridge"):
        toks.append("bridge")
    if rec.get("ferry"):
        toks.append("ferry")
    toks.extend(border_tokens(rec))
    # dedup keep order
    seen = set()
    out = []
    for t in toks:
        if t not in seen:
            seen.add(t)
            out.append(t)
    return "+".join(out)


def center(A, B):
    cx = X0 + (B0 - B) * W + ((A0 - A) % 2) * (W / 2.0)
    cy = Y0 + (A0 - A) * PITCH
    return cx, cy


# pointy-top pixel->cube (mirror engine HexGrid._pixel_cube pointy branch)
def cube(cx, cy):
    q = (math.sqrt(3.0) / 3.0 * cx - 1.0 / 3.0 * cy) / R
    r = (2.0 / 3.0 * cy) / R
    return q, r, -q - r


def cube_dist(a, b):
    ca, cb = cube(*a), cube(*b)
    dq, dr, ds = ca[0] - cb[0], ca[1] - cb[1], ca[2] - cb[2]
    rq, rr, rs = round(dq), round(dr), round(ds)
    eq, er, es = abs(rq - dq), abs(rr - dr), abs(rs - ds)
    if eq > er and eq > es:
        rq = -rr - rs
    elif er > es:
        rr = -rq - rs
    else:
        rs = -rq - rr
    return int(max(abs(rq), abs(rr), abs(rs)))


hexes = {}
centers = {}
terrain_counts = {}
terrain_set_sizes = {}
tp_conflict = []
playable_count = 0
coastal_count = 0
for it in items:
    k = it["hex_id"]
    A, B = int(it["A"]), int(it["B"])
    cx, cy = it.get("cx"), it.get("cy")
    if cx is None:
        cx, cy = center(A, B)
    centers[k] = (cx, cy)
    natural = it.get("natural") or it.get("terrain") or "Open"
    settle = SETTLE_MAP.get(it.get("settle"), None)
    # 3.1b 一格多地形：live 的 terrains_present 是权威集合（310_terrain_multi.py 按通道阈值现算，
    # 有效地形 natural = 集合里成本最高者）。引擎 terrain_names() 吃整集、地形 MP 取 max；
    # 旧库没有 terrains_present 时退回 [natural]。集合里没有 natural 的格（live 自身矛盾）
    # 把 natural 并进集合，并记进 meta 缺口。
    tp = it.get("terrains_present")
    if isinstance(tp, list) and tp:
        terrains = [str(t) for t in tp]
        if natural not in terrains:
            terrains.insert(0, natural)
            tp_conflict.append("%s(natural=%s,set=%s)" % (k, natural, "+".join(str(t) for t in tp)))
    else:
        terrains = [natural]
    if settle and settle not in terrains:
        terrains.append(settle)
    playable = natural != "Ocean"
    if playable:
        playable_count += 1
    # 7.6c 海岸格：live coastal 字段（2026-12-26 起由用户在编辑器自标，113 格；旧 311_coastal.py
    # 的「陆格邻 Ocean 或 行≥42 邻 sea_line」口径已被 313_clear_coastal.py 撤掉）。
    coastal = 1 if int(it.get("coastal", 0) or 0) else 0
    if coastal:
        coastal_count += 1
    for t in terrains:
        terrain_counts[t] = terrain_counts.get(t, 0) + 1
    n_nat = len([t for t in terrains if t not in ("City", "Major City")])
    terrain_set_sizes[n_nat] = terrain_set_sizes.get(n_nat, 0) + 1
    erec = edges.get(k, {})
    nb = {s: "" for s in SLOT_ORDER}
    hs = {}
    for code, slot in CODE_TO_SLOT.items():
        er = erec.get(code) or erec.get(int(code)) if isinstance(erec, dict) else None
        if er is None and isinstance(erec, dict):
            er = erec.get(code)
        if not isinstance(er, dict):
            continue
        other = er.get("other")
        if other:
            nb[slot] = str(other)
        tok = edge_tokens(er)
        if tok:
            hs[slot] = tok
    hexes[k] = {
        "col": int(it.get("col", B)),
        "row": int(it.get("row", A)),
        "A": A, "B": B,
        "cx": round(float(cx), 3), "cy": round(float(cy), 3),
        "on_map": True,
        "playable": playable,
        "terrains": terrains,
        "natural": natural,
        "settle": settle,
        "coastal": coastal,
        # 展示地名：live `name`（用户在 2026-12-27 补的印面市名，多格同城同名）；旧 `city` 是聚落级别不是名字
        "city_name": (it.get("name") or None),
        "country": str(COUNTRY_OF.get(k, "")),
        "entry_letter": it.get("entry_letter"),
        "poi": int(it.get("poi", 0) or 0),
        "port": int(it.get("port", 0) or 0),
        "pomcus": int(it.get("pomcus", 0) or 0),
        "nb": [nb[s] for s in SLOT_ORDER],
        "hexsides": hs,
    }

# neighbour distance roundtrip check (pointy cube must give 1 for adjacent)
bad = 0
checked = 0
for k, h in hexes.items():
    for n in h["nb"]:
        if n and n in centers:
            checked += 1
            if cube_dist(centers[k], centers[n]) != 1:
                bad += 1
log("MAP hexes=%d playable=%d coastal=%d directed_nb=%d dist!=1:%d" % (
    len(hexes), playable_count, coastal_count, checked, bad))
log("MAP terrain_counts=%s set_sizes=%s" % (
    json.dumps(terrain_counts, ensure_ascii=False), dict(sorted(terrain_set_sizes.items()))))


# ---------------------------------------------------------------- 边界类别（3.1d-2 / 3.1f / 6.0c）
def pair_key(a, b):
    """与 runup.gd `_edge_key` 同序：字符串序较小者在前。"""
    return a + "|" + b if a < b else b + "|" + a


def edge_tok_between(a, b):
    ha = hexes.get(a)
    if not ha:
        return ""
    for i, s in enumerate(SLOT_ORDER):
        if ha["nb"][i] == b:
            return str(ha["hexsides"].get(s, ""))
    return ""


BORDER_PAIRS = {"iron_curtain": set(), "national": set(), "loc_1945": set()}
# 同一格边可以同时压着两条印面线（刺网带与亮红接触线并排、铁幕本身就是国境线的一段），
# 库 2.9 起用 border_classes 列表直接记下本边压了哪几类；EDGE_CLASSES 就是这张汇总表。
# PAIR_INK 另记两线的墨量读数，只用来补「库按单类收、但另一条线在同一格边上墨量够厚」的段
# （如 43.17|44.16 归 iron_curtain，可亮红接触线在那里有 20 px 墨）。
EDGE_CLASSES = {}
PAIR_INK = {}
_unclassified_border = 0
for k, erec in edges.items():
    if not isinstance(erec, dict):
        continue
    for code, er in erec.items():
        if not isinstance(er, dict) or not er.get("border"):
            continue
        cls = border_classes_of(er)
        other = er.get("other")
        if cls and other and str(other) in hexes:
            pk = pair_key(k, str(other))
            EDGE_CLASSES.setdefault(pk, set()).update(cls)
            ink = PAIR_INK.setdefault(pk, {"iron": 0, "loc": 0})
            ink["iron"] = max(ink["iron"], int(er.get("border_iron_px") or 0))
            ink["loc"] = max(ink["loc"], int(er.get("border_loc_px") or 0))
            for bc in cls:
                BORDER_PAIRS[bc].add(pk)
        else:
            _unclassified_border += 1
BORDER_PAIRS = {k: sorted(v) for k, v in BORDER_PAIRS.items()}
# 双向自检：每对边界边两侧格都要带同一个 border_<class> token（不对称就记进 meta）
BORDER_ASYM = {}
for bc, pairs in BORDER_PAIRS.items():
    tok = BORDER_TOKEN[bc]
    badp = []
    for pk in pairs:
        a, b = pk.split("|")
        ta = edge_tok_between(a, b).split("+")
        tb = edge_tok_between(b, a).split("+")
        if tok not in ta or tok not in tb:
            badp.append(pk)
    if badp:
        BORDER_ASYM[bc] = badp
log("BORDER pairs=%s unclassified_directed=%d asym=%s" % (
    {k: len(v) for k, v in BORDER_PAIRS.items()}, _unclassified_border,
    {k: len(v) for k, v in BORDER_ASYM.items()}))

countries_present = sorted({h["country"] for h in hexes.values() if h["playable"] and h["country"]})
unlabeled_country = sorted(k for k, h in hexes.items() if h["playable"] and not h["country"])
log("COUNTRY labeled=%d unlabeled_playable=%d countries=%s" % (
    sum(1 for h in hexes.values() if h["country"]), len(unlabeled_country), countries_present))

meta = {
    "workId": "iron-curtain",
    "orientation": "pointy-top odd-r sideways（A行自下而上1..62 / B列自东向西1..35）",
    "size_R": R,
    "dx": W,
    "dy": PITCH,
    "origin": {"X0": X0, "Y0": Y0, "A0": A0, "B0": B0,
               "formula": "cx=X0+(B0-B)*W+((A0-A)%2)*(W/2); cy=Y0+(A0-A)*pitch"},
    "cols": 35, "rows": 62,
    "image": "res://assets/map/ic.png",
    "image_wh": [3630, 5610],
    "hex_count": len(hexes),
    "playable_count": playable_count,
    "coastal_hexes": coastal_count,
    "hex_id_scheme": "A.B（A行/B列，去前导零；printed_id 印面 A.BB）",
    "terrain_db": {
        "source": "Iron_Curtain/图片素材/map/_数据库/_terr → 快照 _工作文件/ic/src/map/_terr（tools/sync_ic_map_snapshot.py）",
        "syncedAt": SNAP_META.get("syncedAt", ""),
        "version": hexsrc.get("version"),
        "edge_version": EDGE_SRC.get("version"),
        "hex_sha12": snap_rec("_terr/map_hexes.json")["sha256_12"],
        "edges_sha12": snap_rec("_terr/map_edges_v2.json")["sha256_12"],
        "terrain_model": "3.1b 多地形：terrains = live terrains_present 集合 + 聚落；地形 MP 取集合最高，natural 为有效地形",
        "terrain_set_sizes": {str(k): v for k, v in sorted(terrain_set_sizes.items())},
        "terrains_present_conflict": tp_conflict,
        "coastal_note": "7.6c 海岸格：读 live coastal 字段（2026-12-26 起用户在编辑器自标，113 格），landings.is_coastal 优先读它；字段缺失才退回「六邻有 Ocean」",
        "border_pairs": {k: len(v) for k, v in BORDER_PAIRS.items()},
        "border_asym": {k: len(v) for k, v in BORDER_ASYM.items()},
        "border_unclassified_directed": _unclassified_border,
        "border_note": "格边 token border_iron_curtain / border_national / border_loc_1945 照 live border_classes（一条格边可同时压两类线，按 + 拼成一条 token）；6.0c 拦本年代印面线（1945 两本按 3.1d-2 取 loc_1945），两条线在印面重合的段按本线墨量补回（runUp.curtainOverlap），3.1f 拦 national 与铁幕（铁幕本身是国境线的一段）；湖/河/海面的 sea_line 格边同样照 live border_classes（库侧已把这类水面边的界线类别一起标了），程序不按国别推线",
    },
    "country_db": {
        "source": "country_assign.json (snapshot, schema %s)" % COUNTRY_SRC.get("schema"),
        "note": COUNTRY_SRC.get("note", ""),
        "labeled": sum(1 for h in hexes.values() if h["country"]),
        "unlabeled": unlabeled_country,
        "countries": countries_present,
        "home_pool_empty": [],
        "usage": "只给 5.3b 入场池用（编辑器说明.md：目检辅助层）；3.1f 国界限制读格边 border_class，不读这份国别",
    },
    "known_gaps": [],
}
# map.json 在脚本末尾（8 本剧本扫完、缺格/本国池都算完）再落盘。
MAP_META = meta

# ---------------------------------------------------------------- units
usrc = load(DB / "units.json")
units = []
markers = []


def _i(x, d=0):
    if x is None:
        return d
    if isinstance(x, str):
        s = x.strip().lower()
        if s in ("", "na", "n/a", "-"):
            return d
        try:
            return int(float(s))
        except ValueError:
            return d
    return int(x)


def _b(x):
    return bool(x) if x is not None else False


def normalize_unit(u):
    o = dict(u)
    o["attack"] = _i(u.get("attack"))
    o["defense"] = _i(u.get("defense"))
    o["movement"] = _i(u.get("movement"))
    o["steps"] = _i(u.get("steps"), 1)
    for f in ("motorized", "recon", "exploit", "artillery", "air_mobile",
              "heavy_artillery", "movement_na"):
        o[f] = _b(u.get(f))
    o["barrage"] = _i(u.get("barrage")) if u.get("barrage") is not None else 0
    o["range"] = _i(u.get("range")) if u.get("range") is not None else 0
    # engine reads back_attack/back_defense/back_movement for the reduced face.
    back = u.get("back")
    if str(o.get("class", "")).lower() == "air":
        # 空军双面机（2.2a/2.2b）：背面是另一种任务角色，图在 back_image，
        # 角色/全天气/x2 在 air_faces；不能按陆军减损面清掉。
        o["back_image"] = u.get("back_image")
    elif isinstance(back, dict) and o["steps"] >= 2:
        o["back_attack"] = _i(back.get("attack"))
        o["back_defense"] = _i(back.get("defense"))
        o["back_movement"] = _i(back.get("movement"))
        o["step_stats"] = {"attack": o["back_attack"], "defense": o["back_defense"],
                           "movement": o["back_movement"]}
    else:
        o["back_image"] = None
    # capabilities: engine/UI tolerate list; keep source list.
    return o


for u in usrc["units"]:
    side = u.get("side")
    if side not in ("nato", "wp"):
        markers.append(u)
        continue
    units.append(normalize_unit(u))
log("UNITS combat=%d markers/non-side=%d" % (len(units), len(markers)))
dump(OUT / "units.json", {"schemaVersion": 1, "workId": "iron-curtain",
                          "meta": usrc.get("meta", {}), "units": units})
# markers passthrough (source markers.json is authoritative)
if (DB / "markers.json").exists():
    shutil.copy(DB / "markers.json", OUT / "markers.json")

# ---------------------------------------------------------------- charts passthrough
for fn in ("tec.json", "crt_1945.json", "crt_1962.json", "tec_combat_1945.json",
           "tec_combat_1962_1989.json", "roads.json", "tracks.json", "nuclear.json",
           "chemical.json", "air_loss.json", "rules.json", "profile.json"):
    if (DB / fn).exists():
        shutil.copy(DB / fn, OUT / fn)
# inject data-driven era split so L2 scripts carry no year literal
_pf = load(OUT / "profile.json")
_pf["eraSplit"] = 1945
dump(OUT / "profile.json", _pf)
# crt.json: era-keyed container the profile/tables read
crt45 = load(DB / "crt_1945.json")
crt62 = load(DB / "crt_1962.json")
dump(OUT / "crt.json", {"meta": {"note": "IC 双年代 CRT；profile 按剧本 era 选表",
                                 "source_pdf": "IC_Tables.pdf", "page": 1},
                        "y1945": crt45, "y1962_1989": crt62})

# ---------------------------------------------------------------- 印面盒/轨（回合 / 紧张度 / 天气 / 空优）
# _标定/map_boxes.json 是印面四处盒/轨的外框与格位（图像像素，3630×5610）：
#   TURN 1..10、TENSION 0..4、WEATHER SOUP/FAIR、AIRSUP 五档（TERRKEY 是静态图例）。
# 6.1 / 6.3：Tension 轨 0..4 是白格，Level 5 另印成右侧红框「5 WAR OUTBREAK」（外框实测
# x3421..3572 / y105..253）；map_boxes 只列了 0..4 白格，这里把 Level 5 补成 TENSION 的
# 第 6 个槽（derived 标记来源），供紧张度标记到 5 时落位。原始 live/快照文件不改。
BOXES_SRC = CAL / "map_boxes.json"


def _fix_term(obj):
    """live 标定文件里的旧译名（张力）重导时统一为「紧张度」，live 原文件不改。"""
    if isinstance(obj, str):
        return obj.replace("张力", "紧张度")
    if isinstance(obj, list):
        return [_fix_term(x) for x in obj]
    if isinstance(obj, dict):
        return {k: _fix_term(v) for k, v in obj.items()}
    return obj


if BOXES_SRC.exists():
    boxes = _fix_term(load(BOXES_SRC))
    for item in boxes.get("items", []):
        if str(item.get("box_id", "")) != "TENSION":
            continue
        slots = item.setdefault("slots", [])
        if not any(str(s.get("slot")) == "5" for s in slots):
            r = [3421, 105, 3572, 253]
            slots.append({
                "slot": "5", "rect": r,
                "center": [(r[0] + r[2]) // 2, (r[1] + r[3]) // 2],
                "derived": "6.1 Level 5 War Outbreak 印面红框（外框像素实测）",
            })
        item["slot_count"] = len(slots)
    boxes.setdefault("meta", {})["derived_slots"] = \
        "TENSION 槽 5 = 印面右侧 War Outbreak 红框（外框实测 x3421..3572 y105..253）"
    dump(OUT / "map_boxes.json", boxes)
    log("MAP_BOXES boxes=%s" % {b.get("box_id"): b.get("slot_count") for b in boxes.get("items", [])})
else:
    log("MAP_BOXES missing: %s" % BOXES_SRC)

# ---------------------------------------------------------------- entry areas
# 东缘 Entry Area A–D（全属 WP；OOA：Sov→A / Pol→B / Czech→C / Hun→D）。
# 范围以 live `map_hexes.json` 每格 `entry_letter`（用户按印面红带逐格标的）为准：
# 印面红带只在 A=41.01–48.01、B=27.01–38.01、C=13.01–23.01、D=1.01–9.01。
# 旧做法（已废）按 entry_areas.json 的 band_rows 取 "%d.1"，会把红带两端之外的边界行
# 也带进来（39.1 / 40.1 / 49.1 / 59.1 / 26.1 / 12.1 / 24.1 / 25.1 / 10.1 / 11.1）。
def _hex_key(k):
    a, b = k.split(".")
    return (int(a), int(b))

_by_letter = {}
for _k, _h in hexes.items():
    _lt = _h.get("entry_letter")
    if _lt is None or str(_lt).strip() == "":
        continue
    if not _h.get("playable"):
        log("ENTRY WARN: %s marked entry_letter=%s but not playable (skipped)" % (_k, _lt))
        continue
    _by_letter.setdefault(str(_lt).strip(), []).append(_k)

areas = {}
for _lt in sorted(_by_letter):
    hx = sorted(_by_letter[_lt], key=_hex_key)
    areas[_lt] = {"side": "wp", "anchors": hx[:1], "hexes": hx}
_order = [x for x in ("A", "B", "C", "D") if x in areas] + [x for x in sorted(areas) if x not in ("A", "B", "C", "D")]
dump(OUT / "entry_areas.json", {"schemaVersion": 1, "areas": areas,
                                "order": _order,
                                "note": "东缘 Entry Area A–D 全属 WP；按 live map_hexes.json 每格 entry_letter（用户标注）生成；NATO 按 OOA 印面 location/POMCUS/Port 入场"})
log("ENTRY areas=%s" % {k: len(v["hexes"]) for k, v in areas.items()})

# ---------------------------------------------------------------- scenarios
reinf_all = load(DB / "reinforcements.json")
by_scen = reinf_all.get("byScenario", {})
idx = {s["scenarioId"]: s for s in load(DB / "scenarios" / "index.json")["scenarios"]}


def parse_turn(t):
    """'Run Up N' -> ('runup', N); 'N' / 'War N' -> ('war', N)."""
    s = str(t).strip()
    low = s.lower()
    if "run" in low:
        num = "".join(ch for ch in s if ch.isdigit())
        return ("runup", int(num) if num else 1)
    num = "".join(ch for ch in s if ch.isdigit())
    return ("war", int(num) if num else 1)


def build_units_setup(s):
    out = []
    for e in s.get("setup", []):
        uid = e.get("unit")
        hx = e.get("hex")
        if not uid:
            continue
        out.append({"unitId": uid, "hex": hx, "side": e.get("side") or "",
                    "stepLoss": bool(e.get("startReduced", False)), "dg": False})
    return out


def war_turn_base(scen_id):
    """1.2a / 6.2b：所有剧本都从 Run-Up 开局（6.0），战争回合 1 排在 Run-Up 之后。
    名义 Run-Up 长度 = 该剧本 OOA 里印的最大 "Run Up N" 回合号（没有 Run-Up 增援为 0）。"""
    bs = by_scen.get(scen_id) or {}
    mx = 0
    for side, sd in bs.get("sides", {}).items():
        for e in sd.get("entries", []):
            if not e.get("unit"):
                continue
            mode, tn = parse_turn(e.get("turn", "1"))
            if mode == "runup" and tn > mx:
                mx = tn
    return mx


# ---------------------------------------------------------------- 5.3 entry categories
# 7.6b/c：能进 Special Assets Box 的登陆兵种（空降 / 陆战 / 突击队）。
LANDING_CLASSES = ("airborne", "marine", "special_forces")
_ENTRY_AREA_RE = re.compile(r"^\s*entry\s+area\s+([A-Za-z])\s*$", re.I)
# 5.3a 的「33.35 or Port」＝ 点名格或任一 Port 格（port==1，来自地图快照）。
PORT_HEXES = sorted([k for k, h in hexes.items() if int(h.get("port", 0) or 0) == 1])


def parse_location(loc):
    """5.3a 印面 location → (areas, hexes)。None/空 → 没点名（走 5.3b）。"""
    areas, hx = [], []
    if not loc:
        return areas, hx
    s = str(loc).strip()
    m = _ENTRY_AREA_RE.match(s)
    if m:
        areas.append(m.group(1).upper())
        return areas, hx
    if s.lower().endswith(" or port"):
        first = s[: -len(" or port")].strip()
        if first:
            hx.append(first)
        for p in PORT_HEXES:
            if p not in hx:
                hx.append(p)
        return areas, hx
    hx.append(s)
    return areas, hx


# ---------------------------------------------------------------- 多番号行展开（5.3 / 2.3b）
# OOA 一行 "9-6-9 Arm Div (40 Gd, 1)" = 括号里每个番号各是一枚算子（units.json 里各番号
# 都是独立算子）。源表每行只记一个代表单位 `unit`、`labels` 列全部番号；源表的 `members`
# 有错配（10.1 印度师配成美军师、'1' 配成 13 Gd 等），不能照抄。这里按「同国 + 同兵种 +
# 同三值」的候选集现算兄弟单位：
#   1) 锚替换：拿代表单位名里出现的那个番号做锚，换成其余番号，按归一化名字查同组单位；
#   2) 回退：代表单位名不含任何番号（源表代表单位选错）时，按词元匹配同组单位。
# 解不出（不唯一 / 查无）只落代表单位并写日志，不臆造。
_EXPAND_IDX = None


def _unit_norm(s):
    s = str(s).lower().replace("\u2013", "-").replace("\u2014", "-")
    return re.sub(r"[\s\-]+", "", s)


def _unit_strip_variant(name):
    return re.sub(r"\s*\(\d+\)\s*$", "", str(name)).strip()


def _unit_replace_label(name, anchor, label):
    m = re.search(r"\s*\(\d+\)\s*$", str(name))
    base, suffix = (str(name)[:m.start()], m.group(0)) if m else (str(name), "")
    pat = r"(?i)" + r"[\s\-]*".join(re.escape(c) for c in anchor if not c.isspace() and c != "-")
    hit = re.search(pat, base)
    if not hit:
        return None
    return base[:hit.start()] + label + base[hit.end():] + suffix


def _unit_tok_match(label, name):
    lt = [t.lower() for t in str(label).split()]
    nt = [t.lower() for t in re.split(r"[\s/]+", _unit_strip_variant(name)) if t]
    n = len(lt)
    return any(nt[i:i + n] == lt for i in range(len(nt) - n + 1))


def _expand_index():
    global _EXPAND_IDX
    if _EXPAND_IDX is None:
        d = {}
        for x in units:
            key = (x.get("nation"), x.get("class"), x.get("attack"), x.get("defense"), x.get("movement"))
            d.setdefault(key, []).append(x)
        _EXPAND_IDX = d
    return _EXPAND_IDX


def expand_unit_ids(e):
    """源表一行 → 实际到达的 unit id 列表。单番号行原样返回 [unit]；多番号行按 labels
    展开成兄弟单位（顺序 = labels 顺序）；解不出时只返回代表单位。"""
    uid = e.get("unit")
    labels = e.get("labels") or []
    if not uid:
        return []
    if len(labels) <= 1:
        return [uid]
    u0 = umap.get(uid) or {}
    key = (u0.get("nation"), u0.get("class"), u0.get("attack"), u0.get("defense"), u0.get("movement"))
    cands = _expand_index().get(key, [])
    by_full = {}
    for c in cands:
        by_full.setdefault(_unit_norm(c["name"]), []).append(c)
    for anchor in labels:
        if _unit_norm(anchor) not in _unit_norm(u0.get("name", "")):
            continue
        out, ok, used = [], True, set()
        for l in labels:
            if l == anchor:
                cid = uid
            else:
                cand_name = _unit_replace_label(u0.get("name", ""), anchor, l)
                if cand_name is None:
                    ok = False
                    break
                hits = by_full.get(_unit_norm(cand_name), [])
                if not hits:
                    hits = [c for c in cands
                            if _unit_norm(_unit_strip_variant(c["name"])) == _unit_norm(_unit_strip_variant(cand_name))]
                if len(hits) != 1:
                    ok = False
                    break
                cid = hits[0]["id"]
            if cid in used:
                ok = False
                break
            used.add(cid)
            out.append(cid)
        if ok:
            return out
    out = []
    for l in labels:
        hits = [c for c in cands if _unit_tok_match(l, c["name"])]
        if len(hits) != 1:
            return [uid]
        out.append(hits[0]["id"])
    if len(set(out)) != len(labels):
        return [uid]
    return out


# 单番号行映射修正（按算子印面核过）：OOA 摘要把下面两枚旅的 `unit` 绑成了别的算子
# （`194` → 1/1Arm Arm Bde (2) 或 2/4 Arm Bde (2)；`197` → 255/5 Mech Bde 或 2/1Cav Mech Bde）。
# 印面：IC5709「194」装甲旅 7-5-9；IC5710「197」机械化步兵旅 4-4-8。
# 键 = OOA 行的 raw 原文（括号里就是印面番号），只改单番号行的绑定，其他字段照旧。
REINF_UNIT_FIX = {
    "7-5-9 US Arm Bde (194)": "IC5709",
    "4-4-8 US Mech Inf Bde (197)": "IC5710",
}


def build_reinf(scen_id, war_base):
    """把 OOA 增援拆成三股：

    ground  (5.3a/5.3b)  : 印面点名 location 的批次带 areas/hexes；没点名的两者都空，
                           由作品层按 unit.nation / group 给入场池。
    special (2.3b)       : OOA 列在 Special Assets 的登陆单位（kind=special、无 location、
                           class∈空降/陆战/突击队）——玩家二选一，不进普通地面批。
    air     (5.3c)       : 空军单位到回合进 Available Box，不是地面增援。
    """
    bs = by_scen.get(scen_id)
    ground, special, air = {}, {}, []
    if not bs:
        return [], [], []
    n_multi = n_expanded = n_air_count = n_fixed = 0
    unresolved = []
    for side, sd in bs.get("sides", {}).items():
        for e in sd.get("entries", []):
            uid = e.get("unit")
            if not uid:
                continue
            fix = REINF_UNIT_FIX.get(str(e.get("raw", "")).strip())
            if fix and fix in umap and len(e.get("labels") or []) == 1:
                e = dict(e, unit=fix)
                uid = fix
                n_fixed += 1
            u = umap.get(uid) or {}
            mode, tn = parse_turn(e.get("turn", "1"))
            # engine turn model：Run-Up 回合 = 回合号 1..war_base（印面 "Run Up N" 原样落 N），
            # 战争回合 N 名义落在 war_base + N；开战时 6.3 会按 periodTurn 重新落到 epoch + N。
            eng_turn = tn if mode == "runup" else war_base + tn
            cls = str(u.get("class", "")).lower()
            typ = str(u.get("type", "")).lower()
            loc = e.get("location")
            grp = str(e.get("group") or "")
            labels = e.get("labels") or []
            ids = expand_unit_ids(e)
            if len(labels) > 1:
                n_multi += 1
                if ids == [uid]:
                    unresolved.append("%s/%s/%s %s %s" % (side, e.get("turn"), uid, labels, e.get("raw")))
                else:
                    n_expanded += 1
            if cls == "air" or typ == "air" or e.get("kind") == "air":
                # 5.3c：同一行可能印 "2x US F-84"（count>1）→ 逐架生成，每架独立到 Available Box。
                cnt = max(1, int(e.get("count") or 1))
                for _ in range(cnt):
                    air.append({"turn": eng_turn, "side": side, "period": mode,
                                "periodTurn": tn, "unit": uid,
                                "name": u.get("name", ""), "nation": u.get("nation", "")})
                if cnt > 1:
                    n_air_count += cnt - 1
                continue
            if e.get("kind") == "special" and not loc and cls in LANDING_CLASSES:
                key = (mode, tn, side)
                b = special.setdefault(key, {"turn": eng_turn, "side": side,
                                             "period": mode, "periodTurn": tn,
                                             "units": [], "source": "reinforcements.json"})
                for cid in ids:
                    cu = umap.get(cid) or {}
                    b["units"].append({"unitId": cid,
                                       "class": str(cu.get("class", cls)).lower(),
                                       "nation": cu.get("nation", u.get("nation", "")), "group": grp,
                                       "name": cu.get("name", "")})
                continue
            key = (mode, tn, side, str(loc or ""), grp)
            b = ground.setdefault(key, {"turn": eng_turn, "side": side,
                                        "period": mode, "periodTurn": tn,
                                        "formation": grp,
                                        "units": [], "source": "reinforcements.json"})
            areas, hx = parse_location(loc)
            if areas:
                b.setdefault("areas", [])
                for a in areas:
                    if a not in b["areas"]:
                        b["areas"].append(a)
            if hx:
                b.setdefault("hexes", [])
                for h in hx:
                    if h not in b["hexes"]:
                        b["hexes"].append(h)
            if loc:
                b["location"] = str(loc)
            for cid in ids:
                cu = umap.get(cid) or u
                b["units"].append({"unitId": cid, "stepLoss": False,
                                   "nation": cu.get("nation", u.get("nation", "")),
                                   "class": str(cu.get("class", cls)).lower(),
                                   "group": grp})
    ground_list = sorted(ground.values(),
                         key=lambda b: (b["turn"], b["side"], str(b.get("formation", ""))))
    special_list = sorted(special.values(), key=lambda b: (b["turn"], b["side"]))
    air_list = sorted(air, key=lambda a: (a["turn"], a["side"]))
    log("REINF %s multiRows=%d expanded=%d unresolved=%d airExtra=%d unitFix=%d" % (
        scen_id, n_multi, n_expanded, len(unresolved), n_air_count, n_fixed))
    for row in unresolved:
        log("REINF-UNRESOLVED %s %s" % (scen_id, row))
    return ground_list, special_list, air_list


# 4.3e：只有 10.1 / 10.2 的 Run-Up 有数值差异（双倍 MA / 续掷骰结束值），逐本按原文，
# 不写进作品层（profile 层不出现剧本号）；其余剧本走 6.0f 默认值。
RUNUP_PATCH = {
    "10.1": {"nato": {"doubleMa": True}, "refs": ["4.3e", "IC-10.1"]},
    "10.2": {"nato": {"continuationEndsOn": [1, 2, 3]}, "refs": ["4.3e", "IC-10.2"]},
}

# 6.0c / 3.1d-2：Run-Up 不得越过的铁幕格边，逐剧本按年代取线 ——
#   1945 两本用 "1945 Line of Contact"（3.1d-2：铁幕在 1945 未成形，力线接触线代替，
#   所有适用于铁幕的规则同样适用于 10.1 & 10.2 的接触线）；其余剧本用 Iron Curtain。
# 数据源是 live map_edges_v2 的 border_classes（BORDER_PAIRS / EDGE_CLASSES），不写死边表。
# 印面上刺网、亮红接触线、暗红国界常并排走同一格边，铁幕本身也是国境线的一段，所以一条边
# 可以同时属于多条线：库里 border_classes 直接给的就是权威答案，按类别取表即可。
# 库按单类收（border_ink 自动归类只留主类）而另一条线在同一条格边上墨量够厚的段，按墨量补回：
# 本线墨量 >= 10 px，或本线墨量虽薄但占本边两线墨量 >= 1/4（15.8|16.8 这类两线各半的段）。
# 判据只看库给的类别与印面墨量，不按国别推阵营；national 类边一律不进本表（那是 3.1f 的活）。
CURTAIN_OVERLAP_INK = 10      # 本线墨量单独够厚
CURTAIN_OVERLAP_SHARE = 0.25  # 或本线墨量 >= 本边两线合计的这个比例（且 > 0）


def curtain_line(cls):
    """按印面线取本年代的格挡边表：库给的类别 ∪ 另一条线墨量够厚的补回段（不按水类过滤）。
    墨量看的是**本线**的读数（铁幕压在某条格边上 → border_iron_px 有墨）。"""
    other = "loc_1945" if cls == "iron_curtain" else "iron_curtain"
    key = "iron" if cls == "iron_curtain" else "loc"
    base = set(BORDER_PAIRS[cls])
    out = set(base)
    for pk in BORDER_PAIRS[other]:
        ink = PAIR_INK.get(pk)
        if not ink:
            continue
        mine = int(ink[key])
        total = int(ink["iron"]) + int(ink["loc"])
        if mine >= CURTAIN_OVERLAP_INK or (mine > 0 and total > 0 and mine >= total * CURTAIN_OVERLAP_SHARE):
            out.add(pk)
    # overlap：本边压了两条以上印面线（库多类），或本年代线是靠墨量补回进来的
    overlap = sorted(pk for pk in out
                     if len(EDGE_CLASSES.get(pk, ())) > 1 or pk not in base)
    return sorted(out), overlap


def curtain_class_for_era(era):
    return "loc_1945" if int(era) == 1945 else "iron_curtain"


def build_runup(scen_id, era):
    patch = json.loads(json.dumps(RUNUP_PATCH.get(scen_id, {})))
    cls = curtain_class_for_era(era)
    line, overlap = curtain_line(cls)
    patch["curtainClass"] = cls
    patch["curtainEdges"] = line
    if overlap:
        # 重合段单独留档，便于核对「这条边在印面上两边都画了」
        patch["curtainOverlap"] = overlap
    log("CURTAIN %s cls=%s edges=%d overlap=%s" % (scen_id, cls, len(line), overlap))
    return patch


# 4.3d "No Autobahn Breaks"：原文点名三对白主路在 10.1 & 10.2 连续不断（不是被铁幕切断）：
#   38.17/38.18、31.21/31.22、27.16/26.16 —— 一个值一个来源，照原文抄；键同 runup.gd `_edge_key`。
# 其他剧本这三对边照地图库原样（无路 / 只有 border），不进这个字段。
AUTOBAHN_BREAKS_1945 = [pair_key("38.17", "38.18"), pair_key("31.21", "31.22"),
                        pair_key("27.16", "26.16")]
AUTOBAHN_SCENARIOS = ("10.1", "10.2")  # IC-4.3d 原文点名


def build_autobahn_breaks(scen_id):
    return list(AUTOBAHN_BREAKS_1945) if scen_id in AUTOBAHN_SCENARIOS else []


for _pk in AUTOBAHN_BREAKS_1945:
    _a, _b = _pk.split("|")
    log("AUTOBAHN 4.3d pair %s adjacent=%s tok=%s/%s" % (
        _pk, (_a in hexes and _b in hexes[_a]["nb"]),
        edge_tok_between(_a, _b), edge_tok_between(_b, _a)))


# 10.x 开局胜利格归属。胜利格如果开局没有单位占住，control 就是空，盘面会把空归属
# 按「作品第一方」兜底涂成北约色——于是 10.1 的柏林、维也纳这些苏联占领区里的胜利格
# 会显示成北约色。口径（用户定）：不存在中立格，未被敌方易手就保持初始归属。
# 判据是地图国别 + 剧本年代，不按某格有没有初设单位（城市多格会半红半蓝）。
# 口径（用户定）：不存在中立控制——领土开局一律按所属国落在铁幕某一侧，没有「中立/无归属」这一档。
WP_COUNTRIES = {"East Germany", "Poland", "Czechoslovakia", "Hungary", "Yugoslavia",
                "Soviet Union", "Romania", "Bulgaria", "Albania"}
NATO_COUNTRIES = {"West Germany", "France", "Netherlands", "Belgium", "Luxembourg",
                  "Denmark", "Italy", "Norway", "United Kingdom", "United States",
                  "Canada", "Greece", "Turkey", "Spain", "Portugal",
                  "Switzerland", "Sweden"}  # 3.1g 禁入国仍记西方一侧，只是无人能进
ERA_SPLIT = 1945  # work.json 的 eraSplit；早期年代 = 1945 两本剧本


def initial_side_of_country(c, era):
    """国籍 → 开局归属方：'' = 解析不出（导入时告警，不臆造；不代表「中立」）。"""
    early = int(era or 0) <= ERA_SPLIT
    # 3.1e：早期年代全柏林属苏联占领区（1945 Berlin: 没有单独的 West Berlin）。
    if c == "West Berlin":
        return "wp" if early else "nato"
    # 3.1d 史注：铁幕把「西德与奥地利」与「东德、捷克斯洛伐克、匈牙利、南斯拉夫」分开，
    # 故奥地利在西方一侧（国籍表：Austrian units are controlled by the NATO player）；
    # 1945 的奥地利是苏占区，10.1 维也纳按苏方记。
    if c == "Austria":
        return "wp" if early else "nato"
    if c in WP_COUNTRIES:
        return "wp"
    if c in NATO_COUNTRIES:
        return "nato"
    return ""


def initial_side_of_hex(hx, era):
    h = hexes.get(hx) or {}
    return initial_side_of_country(str(h.get("country", "")), era)


# 6.0c 兜底：作品层判「这一格属于哪个阵营」不再自己写死国家表，名单落 map.json。
# 印面那条铁幕线（剧本 curtainEdges）本身还带华约内部的匈南段，所以两者是并集：
# 跨阵营国界只补「英国防军线在河口/河线并行处只标到 national 或 1945 线」的漏口。
MAP_META["country_db"]["bloc"] = {
    "wp": sorted(WP_COUNTRIES),
    # 战后年代按 3.1d 史注：West Berlin 与奥地利都在西方一侧（奥地利部队归北约玩家）；
    # 1945 两本里它们是苏占区，但 6.0c 的跨阵营兜底只在 eraSplit 之后生效，故这里按战后记。
    "nato": sorted(NATO_COUNTRIES | {"West Berlin", "Austria"}),
    "note": "国籍 → 阵营（6.0c 兜底判据）。West Berlin / Austria 的年代差异由作品层 eraSplit 处理，"
            "这份表按战后年代记：West Berlin、Austria 都在西方一侧。",
}


def build_victory(s, era):
    v = s.get("victory") or {}
    owners = {}

    def own(hx):
        if hx not in owners:
            owners[hx] = initial_side_of_hex(hx, era)
            if owners[hx] == "":
                log("WARN victory hex %s country=%s unresolved (%s)" % (
                    hx, str((hexes.get(hx) or {}).get("country", "")),
                    s.get("scenarioId", "")))
        return owners[hx]

    if v.get("cityHexes"):
        locs = []
        for c in v["cityHexes"]:
            hs = [str(h) for h in c.get("hexes", [])]
            sides = {own(h) for h in hs}
            # 多格城市整组同属一方（同组里解析出不同方或解析不出时留空，逐格归属兜底）。
            group = sides.pop() if len(sides) == 1 else ""
            if group == "":
                log("WARN victory location %s spans mixed/unresolved sides (%s)" % (
                    c.get("city", ""), ",".join(str(owners.get(h, "")) for h in hs)))
            locs.append({"name": c.get("city", ""), "hexes": hs,
                         "vp": c.get("points", 1), "enterVp": 0,
                         "initialOwner": group})
        block = {"locations": locs, "need": v.get("need"), "of": v.get("of"),
                 "winner": v.get("winner"), "type": "cityPoints"}
    else:
        block = {"type": "victoryReasons", "warTurns": v.get("warTurns", 10),
                 "berlinTriggerHexes": [str(x) for x in v.get("berlinTriggerHexes", [])],
                 "wpWin": v.get("wpWin"), "natoWin": v.get("natoWin"),
                 "collapseRule": v.get("collapseRule"), "ruleRef": v.get("ruleRef", [])}
    # 逐格开局归属（L1 的通用键）：胜利窗/盘面都在读 victory 块，逐格给不会漏。
    hs_all = [h for loc in block.get("locations", []) for h in loc.get("hexes", [])]
    hs_all += block.get("berlinTriggerHexes", [])
    ctl = {}
    for h in hs_all:
        sd = own(h)
        if sd in ("nato", "wp"):
            ctl[h] = sd
    block["initialControl"] = ctl
    log("VICTORY %s control=%s" % (s.get("scenarioId", ""),
        ",".join("%s:%s" % (k, ctl[k]) for k in sorted(ctl))))
    return block


# ---------------------------------------------------------------- special boxes (air / special assets)
# Snapshot parser 漏链的 3 条，均见剧本正文 clause，units.json 有同名同侧单位——按原文补链，不臆造。
BOX_LINK_PATCH = {
    "10.1": [
        {"block": 1, "clause": "IC-10.1",
         "unitLine": {"a": 4, "d": 8, "m": 5, "type": "Abn Div", "labels": "82",
                      "unit": "IC5024", "unitName": "US 82 AB Div"}},
        {"block": 2, "clause": "IC-10.1",
         "item": {"count": 1, "name": "British Spitfire", "unit": "IC5066",
                  "unitName": "UK Spitfire"}},
    ],
    "10.7": [
        {"block": 5, "clause": "IC-10.7",
         "unitLine": {"a": 1, "d": 2, "m": 5, "type": "Abn Bde", "labels": "6",
                      "unit": "IC6056", "unitName": "Pol 6 AB Bde"}},
    ],
}

# Snapshot parser 漏解析的 markerItems：10.7 北约 Special Assets Box 的 raw 文本是
# "12x Nuclear Weapon Markers 5x Chemical Weapon Markers"（同 IC-10.7 原文），快照只落了核 12。
MARKER_PATCH = {
    "10.7": [
        {"block": 2, "clause": "IC-10.7", "name": "Chemical Weapon Markers", "count": 5},
    ],
}


def annotate_special_boxes(sid, blocks, umap):
    """给每个 specialBoxes 块定 side，展开空军实例，汇总核化标记与特种资产单位。"""
    patched = 0
    for p in MARKER_PATCH.get(sid, []):
        b = blocks[p["block"]]
        if not any(str(m.get("name", "")).lower() == p["name"].lower()
                   for m in b.get("markerItems", [])):
            b.setdefault("markerItems", []).append(
                {"count": p["count"], "name": p["name"], "linkedFromClause": p["clause"]})
            patched += 1
    for p in BOX_LINK_PATCH.get(sid, []):
        b = blocks[p["block"]]
        if "unitLine" in p:
            uid = p["unitLine"]["unit"]
            if not any(ln.get("unit") == uid for ln in b.get("unitLines", [])):
                ln = dict(p["unitLine"])
                ln["linkedFromClause"] = p["clause"]
                b.setdefault("unitLines", []).append(ln)
                patched += 1
        if "item" in p:
            uid = p["item"]["unit"]
            if not any(it.get("unit") == uid for it in b.get("items", [])):
                it = dict(p["item"])
                it["linkedFromClause"] = p["clause"]
                b.setdefault("items", []).append(it)
                patched += 1
    last = ""
    for i, b in enumerate(blocks):
        side = ""
        for coll in ("items", "unitLines"):
            for ln in b.get(coll, []):
                u = umap.get(ln.get("unit")) or {}
                if u.get("side") in ("nato", "wp"):
                    side = u["side"]
                    break
            if side:
                break
        if not side:
            side = last  # 只含 markerItems 的块跟随最近一个已知侧别块
        b["side"] = side
        if side:
            last = side
        for coll in ("items", "unitLines"):
            for ln in b.get(coll, []):
                u = umap.get(ln.get("unit")) or {}
                if u.get("side") in ("nato", "wp") and u["side"] != side:
                    log("WARN %s block %d side mismatch %s (%s != %s)" % (
                        sid, i, ln.get("unit"), u["side"], side))
    air = []
    markers = {"nato": {"nuclear": 0, "chemical": 0}, "wp": {"nuclear": 0, "chemical": 0}}
    sa_units = []
    for i, b in enumerate(blocks):
        side = b.get("side", "")
        if side not in ("nato", "wp"):
            log("WARN %s block %d has no side" % (sid, i))
            continue
        if b.get("box") == "Air Units Box":
            for it in b.get("items", []):
                uid = str(it.get("unit", ""))
                if not uid:
                    continue
                for k in range(max(1, int(it.get("count", 1) or 1))):
                    air.append({"iid": "%s#%d" % (uid, k + 1), "unit": uid, "side": side})
        for m in b.get("markerItems", []):
            nm = str(m.get("name", "")).lower()
            kind = "nuclear" if "nuclear" in nm else ("chemical" if "chemical" in nm else "")
            if kind:
                markers[side][kind] += int(m.get("count", 0) or 0)
            else:
                log("WARN %s unknown markerItem %s" % (sid, m.get("name")))
        for ln in b.get("unitLines", []):
            uid = str(ln.get("unit", ""))
            if uid:
                sa_units.append({"unit": uid, "side": side, "type": ln.get("type", ""),
                                 "name": ln.get("unitName", "")})
    return blocks, air, markers, sa_units, patched


umap = {u["id"]: u for u in units}
scen_ids = ["10.1", "10.2", "10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]
setup_cache = {}
special_cache = {}
hex_not_in_map = {}
for sid in scen_ids:
    s = load(DB / "scenarios" / ("scenario_%s.json" % sid))
    inherit = s.get("setupFromScenario")
    if inherit and s.get("setupCount", 0) == 0:
        if inherit not in setup_cache:
            setup_cache[inherit] = build_units_setup(load(DB / "scenarios" / ("scenario_%s.json" % inherit)))
        units_setup = [dict(u) for u in setup_cache[inherit]]
    else:
        units_setup = build_units_setup(s)
        setup_cache[sid] = units_setup
    sb_raw = s.get("specialBoxes", [])
    boxes_from = ""
    if sb_raw:
        sb, air_units, special_markers, special_units, patched = annotate_special_boxes(sid, sb_raw, umap)
        special_cache[sid] = (sb, air_units, special_markers, special_units)
        log("BOXES %s blocks=%d air=%d markers=%s sa=%d patched=%d" % (
            sid, len(sb), len(air_units), special_markers, len(special_units), patched))
    elif inherit and inherit in special_cache:
        sb, air_units, special_markers, special_units = json.loads(json.dumps(special_cache[inherit]))
        boxes_from = inherit
        log("BOXES %s inherited from %s air=%d sa=%d" % (sid, inherit, len(air_units), len(special_units)))
    else:
        sb, air_units = [], []
        special_markers = {"nato": {"nuclear": 0, "chemical": 0}, "wp": {"nuclear": 0, "chemical": 0}}
        special_units = []
        log("BOXES %s none" % sid)
    era = s.get("era") or idx.get(sid, {}).get("era") or 1962
    first_side = s.get("firstSide") or ("nato" if era == 1945 else "wp")
    # 1.2a / 6.0：所有剧本都从 Run-Up 开局（回合 1）；名义末回合 = 名义 Run-Up 长度 + 战争回合数。
    war_base = war_turn_base(sid)
    war_turns = int((s.get("victory") or {}).get("warTurns") or 10)
    first_turn, last_turn = 1, war_base + war_turns
    weather = "Fair"
    victory_block = build_victory(s, era)
    # 缺格登记同时覆盖初设单位与胜利点表：胜利点格不在图时 control_of 为空，VP 会静默失效。
    victory_hexes = [h for loc in victory_block.get("locations", []) for h in loc.get("hexes", [])]
    miss = sorted({u["hex"] for u in units_setup if u["hex"] and u["hex"] not in hexes}
                  | {h for h in victory_hexes if h and h not in hexes})
    hex_not_in_map[sid] = miss
    ground_reinf, special_reinf, air_reinf = build_reinf(sid, war_base)
    out = {
        "schemaVersion": 1, "scenarioId": sid, "workId": "iron-curtain",
        "name": s.get("title", ""), "nameZh": s.get("title_zh", ""),
        # 战场背景：规则书 10.x 剧本引言的中文意译，剧本页右侧「战场背景」块用。
        "background": s.get("background_zh", ""),
        "era": era, "seriesVersion": "1.8",
        "firstTurn": first_turn, "lastTurn": last_turn,
        "weather": weather, "weatherAutomatic": False,
        "initiative": first_side, "firstSide": first_side,
        "units": units_setup,
        "reinforcements": ground_reinf,
        "specialReinforcements": special_reinf,
        "airReinforcements": air_reinf,
        "runUp": build_runup(sid, era),
        "autobahnBreaks": build_autobahn_breaks(sid),
        "victory": victory_block,
        "airStrikes": {"nato": 0, "wp": 0},
        "setupFromScenario": inherit,
        "hexNotInMap": miss,
        "specialBoxes": sb,
        "specialBoxesFrom": boxes_from,
        "airUnits": air_units,
        "specialMarkers": special_markers,
        "specialUnits": special_units,
        # 勘误/备选初设（S3 等）与审计溯源：原样透传，不在导入器里丢字段。
        "alternateSetup": s.get("alternateSetup", []),
        "alternateSetupNote": s.get("alternateSetupNote", ""),
        "errataApplied": s.get("errataApplied", []),
        "errataAppliedViaInherit": s.get("errataAppliedViaInherit", {}),
        "victoryNote": s.get("victoryNote", ""),
        "firstSideNote": s.get("firstSideNote", ""),
        "notes": s.get("notes", []),
        "source": s.get("source", {}),
    }
    dump(OUT / ("scenario_%s.json" % sid.replace(".", "_")), out)
    log("SCEN %s era=%s setup=%d reinf=%d special=%d airReinf=%d miss=%s air=%d" % (
        sid, era, len(units_setup), len(out["reinforcements"]), len(special_reinf),
        len(air_reinf), miss, len(air_units)))

# ---------------------------------------------------------------- map.json 收尾
# 5.3b 的「本国任意格」入场池（profile._entry_category_hexes 的 else 分支）读 map.json 的 country；
# 这里只做体检报告：units 里有、地图上却没有该国格的北约国别。us/ca/uk/wg/eg 另有专门池
# （POMCUS / Port / 城市），不算缺。
HOME_COUNTRY = {"fr": "France", "nl": "Netherlands", "be": "Belgium", "lu": "Luxembourg",
                "dk": "Denmark", "it": "Italy", "au": "Austria", "ca": "Canada",
                "uk": "United Kingdom", "us": "United States", "wg": "West Germany",
                "eg": "East Germany"}
DEDICATED_POOL = {"us", "ca", "uk", "wg", "eg"}
nato_nations = sorted({str(u.get("nation", "")).lower() for u in units
                       if str(u.get("side", "")).lower() == "nato"})
missing_home = [n for n in nato_nations
                if n in HOME_COUNTRY and n not in DEDICATED_POOL
                and HOME_COUNTRY[n] not in countries_present]
meta["country_db"]["home_pool_empty"] = missing_home
gaps = []
if unlabeled_country:
    gaps.append("country_assign 未标国别 %d 格（%s）" % (
        len(unlabeled_country), " ".join(unlabeled_country[:14])))
if missing_home:
    gaps.append("5.3b 本国任意格入场池为空: %s（country_assign 里没有这些国家的格）" % ", ".join(missing_home))
miss_any = {sid2: m for sid2, m in hex_not_in_map.items() if m}
if miss_any:
    gaps.append("剧本引用格不在图: %s" % json.dumps(miss_any, ensure_ascii=False))
if _unclassified_border:
    gaps.append("border 无 border_class 的定向边 %d 条（落库为旧 token 'border'）" % _unclassified_border)
if BORDER_ASYM:
    gaps.append("国界格边双向不一致: %s" % {k: len(v) for k, v in BORDER_ASYM.items()})
if tp_conflict:
    gaps.append("terrains_present 不含 natural 的格（已把 natural 并入集合）: %s" % "; ".join(tp_conflict))
# 开局归属体检：不存在中立控制，可玩格的国别必须能落到铁幕某一侧。
# 之后地图库再加国别（比如补一个 Balkan 国）而没同步 WP_/NATO_COUNTRIES 时，这里直接失败。
_unowned = sorted({str(h.get("country", "")) for h in hexes.values()
                   if bool(h.get("playable", False)) and str(h.get("country", "")) != ""
                   and initial_side_of_country(str(h.get("country", "")), 0) == ""})
if _unowned:
    gaps.append("国别未落到任何一侧（不存在中立控制）: %s" % ", ".join(_unowned))
meta["known_gaps"] = gaps
dump(OUT / "map.json", {"meta": meta, "hexes": hexes})
log("MAP_GAPS %s" % json.dumps(gaps, ensure_ascii=False))
log("OWNER_COVERAGE %s" % ("ok" if not _unowned else "FAIL " + ", ".join(_unowned)))
if _unowned:
    raise SystemExit("开局归属请先补国别集合：%s" % ", ".join(_unowned))

# ---------------------------------------------------------------- work.json
work = {
    "workId": "iron-curtain", "name": "Iron Curtain", "nameZh": "铁幕",
    "series": SRC_WORK.get("series", "SCS"),
    "seriesVersion": str(SRC_WORK.get("seriesVersion", "1.8")),
    "rulesVersion": str(SRC_WORK.get("rulesVersion", "1.10")),
    "dataVersion": str(SRC_WORK.get("dataVersion", "")),
    "status": str(SRC_WORK.get("status", "")),
    "dataAudit": SRC_WORK.get("dataAudit", {}),
    "rulesAudit": SRC_WORK.get("rulesAudit", {}),
    "eraSplit": 1945,
    "mapHexCount": len(hexes),
    "scenarios": scen_ids,
    "defaultScenario": "10.3",
    "unitCount": len(units),
    "modules": {
        "profile": "res://scripts/works/ic/profile.gd",
        "rules": "res://scripts/works/ic/rules.gd",
        "tables": "res://scripts/works/ic/tables.gd",
        "airwar": "res://scripts/works/ic/airwar.gd",
        "landings": "res://scripts/works/ic/landings.gd",
        "munitions": "res://scripts/works/ic/munitions.gd",
        "runup": "res://scripts/works/ic/runup.gd",
    },
    "notes": str(SRC_WORK.get("notes", "")),
}
dump(OUT / "work.json", work)

log("WORK defaultScenario=10.3 scenarios=%s" % scen_ids)
log("HEX_NOT_IN_MAP=%s" % json.dumps(hex_not_in_map, ensure_ascii=False))

with open(ROOT / "_工作文件" / "ic" / "import_report.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(REPORT))
print("\nIMPORT DONE ->", OUT)