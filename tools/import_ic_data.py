# -*- coding: utf-8 -*-
"""Import Iron Curtain (SCS #23) snapshot -> data/works/ic engine data pack.

Source (frozen snapshot, isolated from user's live map edits):
  _工作文件/ic/src/works-ic/          rules/profile/units/markers/charts/scenarios/reinforcements
  _工作文件/ic/src/map/_terr/         map_hexes / map_edges_v2 / entry_areas / ...
  _工作文件/ic/src/map/_标定/         grid_fit
Output:
  data/works/ic/                      engine-format work pack
  assets/map/ic.png, assets/counters/ic/  (already copied by snapshot)

Discipline: no fabricated data. Gaps (missing edge columns, misjudged cities)
are reported, not papered over with neighbouring-work values.
"""
import json, sys, io, math, shutil
from pathlib import Path

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8")
ROOT = Path(r"E:\Project_SCS\SCS_IC")
SRC = ROOT / "_工作文件" / "ic" / "src"
DB = SRC / "works-ic"
TERR = SRC / "map" / "_terr"
CAL = SRC / "map" / "_标定"
OUT = ROOT / "data" / "works" / "ic"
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
edges = load(TERR / "map_edges_v2.json")["items"]
items = hexsrc["items"]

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
    if rec.get("border"):
        toks.append("border")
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
playable_count = 0
for it in items:
    k = it["hex_id"]
    A, B = int(it["A"]), int(it["B"])
    cx, cy = it.get("cx"), it.get("cy")
    if cx is None:
        cx, cy = center(A, B)
    centers[k] = (cx, cy)
    natural = it.get("natural") or it.get("terrain") or "Open"
    settle = SETTLE_MAP.get(it.get("settle"), None)
    terrains = [natural]
    if settle and settle not in terrains:
        terrains.append(settle)
    playable = natural != "Ocean"
    if playable:
        playable_count += 1
    for t in terrains:
        terrain_counts[t] = terrain_counts.get(t, 0) + 1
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
        "city_name": it.get("city"),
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
log("MAP hexes=%d playable=%d directed_nb=%d dist!=1:%d" % (len(hexes), playable_count, checked, bad))
log("MAP terrain_counts=%s" % json.dumps(terrain_counts, ensure_ascii=False))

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
    "hex_id_scheme": "A.B（A行/B列，去前导零；printed_id 印面 A.BB）",
    "terrain_db": {
        "source": "Iron_Curtain/图片素材/map/_数据库/_terr/map_hexes.json (snapshot)",
        "edges": "map_edges_v2.json (snapshot ic-edges-2.7+patch)",
        "version": hexsrc.get("version"),
        "edge_version": load(TERR / "map_edges_v2.json").get("version"),
    },
    "known_gaps": [
        "B=0（东缘）/B=35（西缘）两列快照时未入库，影响 30.0/13.35/19.35/36.35/41.35 等剧本引用格",
        "8 个剧本 Major City 格 ring_edges 误判（待用户地图库修正）",
        "沿海/岛屿格 Bornholm 53.05 / Bremerhaven 47.24 误判 Ocean",
    ],
}
dump(OUT / "map.json", {"meta": meta, "hexes": hexes})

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
    if isinstance(back, dict) and o["steps"] >= 2:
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

# ---------------------------------------------------------------- entry areas
ea_src = load(TERR / "entry_areas.json")
# A-D 东缘入场带，全属 WP（OOA：Sov→A / Pol→B / Czech→C / Hun→D）
band_hexes = ea_src.get("hexes", {})  # hex_id -> printed_id
areas = {}
# band_rows 给出行带；取 B=1 列格
band_rows = ea_src.get("band_rows", {})
for letter, rows in band_rows.items():
    hx = []
    for A in rows:
        k = "%d.1" % A
        if k in hexes and hexes[k]["playable"]:
            hx.append(k)
    areas[letter] = {"side": "wp", "anchors": hx[:1], "hexes": hx}
dump(OUT / "entry_areas.json", {"schemaVersion": 1, "areas": areas,
                                "order": ["A", "B", "C", "D"],
                                "note": "东缘 Entry Area A–D 全属 WP；NATO 按 OOA 印面 location/POMCUS/Port 入场"})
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


def build_reinf(scen_id):
    bs = by_scen.get(scen_id)
    if not bs:
        return []
    batches = {}
    for side, sd in bs.get("sides", {}).items():
        for e in sd.get("entries", []):
            uid = e.get("unit")
            if not uid:
                continue
            mode, tn = parse_turn(e.get("turn", "1"))
            # engine turn model: run-up turns 1..5 nominal, war turns 6..15.
            # 1962+ scenarios start at war -> war turn N maps to engine turn N.
            era = idx.get(scen_id, {}).get("era")
            if era == 1945:
                eng_turn = tn if mode == "runup" else 5 + tn
            else:
                eng_turn = tn if mode == "war" else tn
            loc = e.get("location")
            key = (eng_turn, side, loc or "")
            b = batches.setdefault(key, {"turn": eng_turn, "side": side,
                                         "units": [], "source": "reinforcements.json"})
            if loc:
                b.setdefault("hexes", [])
                if loc not in b["hexes"]:
                    b["hexes"].append(loc)
            b["units"].append({"unitId": uid, "stepLoss": False})
    return sorted(batches.values(), key=lambda b: (b["turn"], b["side"]))


def build_victory(s):
    v = s.get("victory") or {}
    if v.get("cityHexes"):
        locs = []
        for c in v["cityHexes"]:
            locs.append({"name": c.get("city", ""), "hexes": c.get("hexes", []),
                         "vp": c.get("points", 1), "enterVp": 0})
        return {"locations": locs, "need": v.get("need"), "of": v.get("of"),
                "winner": v.get("winner"), "type": "cityPoints"}
    return {"type": "victoryReasons", "warTurns": v.get("warTurns", 10),
            "berlinTriggerHexes": v.get("berlinTriggerHexes", []),
            "wpWin": v.get("wpWin"), "natoWin": v.get("natoWin"),
            "collapseRule": v.get("collapseRule"), "ruleRef": v.get("ruleRef", [])}


scen_ids = ["10.1", "10.2", "10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]
setup_cache = {}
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
    era = s.get("era") or idx.get(sid, {}).get("era") or 1962
    first_side = s.get("firstSide") or ("nato" if era == 1945 else "wp")
    if era == 1945:
        first_turn, last_turn = 1, 15  # 5 run-up (nominal) + 10 war
        weather = "Fair"
    else:
        first_turn, last_turn = 1, 10
        weather = "Fair"
    miss = sorted({u["hex"] for u in units_setup if u["hex"] and u["hex"] not in hexes})
    hex_not_in_map[sid] = miss
    out = {
        "schemaVersion": 1, "scenarioId": sid, "workId": "iron-curtain",
        "name": s.get("title", ""), "nameZh": s.get("title_zh", ""),
        "era": era, "seriesVersion": "1.8",
        "firstTurn": first_turn, "lastTurn": last_turn,
        "weather": weather, "weatherAutomatic": False,
        "initiative": first_side, "firstSide": first_side,
        "units": units_setup,
        "reinforcements": build_reinf(sid),
        "victory": build_victory(s),
        "airStrikes": {"nato": 0, "wp": 0},
        "setupFromScenario": inherit,
        "hexNotInMap": miss,
        "specialBoxes": s.get("specialBoxes", []),
        "source": s.get("source", {}),
    }
    dump(OUT / ("scenario_%s.json" % sid.replace(".", "_")), out)
    log("SCEN %s era=%s setup=%d reinf=%d miss=%s" % (sid, era, len(units_setup), len(out["reinforcements"]), miss))

# ---------------------------------------------------------------- work.json
work = {
    "workId": "iron-curtain", "name": "Iron Curtain", "nameZh": "铁幕",
    "series": "SCS", "seriesVersion": "1.8", "rulesVersion": "1.10",
    "dataVersion": "2026-12-25-ic-onboard",
    "eraSplit": 1945,
    "mapHexCount": len(hexes),
    "scenarios": scen_ids,
    "defaultScenario": "10.3",
    "unitCount": len(units),
    "modules": {
        "profile": "res://scripts/works/ic/profile.gd",
        "rules": "res://scripts/works/ic/rules.gd",
        "tables": "res://scripts/works/ic/tables.gd",
    },
    "notes": "IC 专规集接入：双年代 TEM/TEC/CRT、四轨、Run-Up 张力轨、地形/道路年份/渡口/柏林/禁入国、堆叠2+直升机、空移、突袭需exploit、天气Fair/Soup、1945简式补给(CRT DRM)、1962三段骰CRT、VP城市/崩溃判定。空战任务盒/核化/化学/登陆执行器与Run-Up续掷骰UI为后续缺口（数据已入库）。",
}
dump(OUT / "work.json", work)

log("WORK defaultScenario=10.3 scenarios=%s" % scen_ids)
log("HEX_NOT_IN_MAP=%s" % json.dumps(hex_not_in_map, ensure_ascii=False))

with open(ROOT / "_工作文件" / "ic" / "import_report.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(REPORT))
print("\nIMPORT DONE ->", OUT)