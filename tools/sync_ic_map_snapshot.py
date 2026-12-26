# -*- coding: utf-8 -*-
"""把用户 live IC 地图库（只读）刷进项目内的只读快照 —— 可反复重跑。

用法（工程根下）:
    py -3 tools/sync_ic_map_snapshot.py            # 刷新快照 + 打印差异
    py -3 tools/sync_ic_map_snapshot.py --check    # 只比不拷（有差异 exit 1）

源（只读，本脚本绝不写入）:
    E:\\Project_SCS\\Iron_Curtain\\图片素材\\map\\_数据库\\_terr
    E:\\Project_SCS\\Iron_Curtain\\图片素材\\map\\_数据库\\_标定
镜像（项目内快照，导入工具只读这里）:
    _工作文件/ic/src/map/_terr 、 _工作文件/ic/src/map/_标定

口径:
  * 必需文件（导入工具要读的）: _terr/{map_hexes,map_edges_v2,country_assign,entry_areas}.json
    与 _标定/grid_fit.json —— 缺一个就报错退出。
  * 快照目录里已有的其它文件（上次快照带过来的对照资料）: live 有同名就跟着刷新，live 没有就留着不动。
  * live 的脚本/图片/中间量测 json 一律不拷（快照只放数据层资料）。
  * 每次同步写 _工作文件/ic/src/map/_snapshot.json：同步时刻、源路径、每文件 bytes/mtime/sha256/version。
  * 同步后打印与上一版快照的逐字段差异；并在 live 的 country_assign.json 比
    map_edges_v2.json 旧时给出陈旧提醒（国别辅助层与国界线不是同一批）。
"""
import hashlib
import io
import json
import shutil
import sys
from datetime import datetime
from pathlib import Path

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

ROOT = Path(r"E:\Project_SCS\SCS_IC")
LIVE = Path(r"E:\Project_SCS\Iron_Curtain\图片素材\map\_数据库")
SNAP = ROOT / "_工作文件" / "ic" / "src" / "map"
MANIFEST = SNAP / "_snapshot.json"

REQUIRED = {
    "_terr": ["map_hexes.json", "map_edges_v2.json", "country_assign.json", "entry_areas.json"],
    "_标定": ["grid_fit.json"],
}


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def iso_mtime(p):
    return datetime.fromtimestamp(p.stat().st_mtime).isoformat(timespec="seconds")


def file_record(p, rel):
    rec = {"bytes": p.stat().st_size, "mtime": iso_mtime(p), "sha256": sha256(p)}
    if p.suffix.lower() == ".json":
        try:
            with open(p, encoding="utf-8") as f:
                d = json.load(f)
            if isinstance(d, dict) and d.get("version") is not None:
                rec["version"] = d.get("version")
        except Exception as e:  # noqa: BLE001 - 读不出就当没有 version
            rec["json_error"] = str(e)[:200]
    return rec


def collect_targets():
    """(sub, name) 列表：必需 + 快照里已有且 live 仍有的同名文件。"""
    out = []
    for sub, names in REQUIRED.items():
        for n in names:
            if not (LIVE / sub / n).exists():
                raise SystemExit("缺少 live 必需文件: %s" % (LIVE / sub / n))
            out.append((sub, n))
    for sub in ("_terr", "_标定"):
        sdir = SNAP / sub
        if not sdir.is_dir():
            continue
        for p in sorted(sdir.iterdir()):
            if not p.is_file() or p.suffix.lower() != ".json":
                continue
            rel = (sub, p.name)
            if rel not in out and (LIVE / sub / p.name).exists():
                out.append(rel)
    return out


# ---------------------------------------------------------------- diff report
HEX_KEYS = ["terrain", "natural", "terrains_present", "settle", "city", "name",
            "terrain_status", "coastal", "port", "pomcus", "poi", "entry_letter",
            "ring_edges", "neighbors"]
EDGE_KEYS = ["water", "water_class", "coast", "road", "road_colors", "rail", "bridge",
             "bridge_kind", "ferry", "border", "border_class", "road_end"]


def _hex_diff(old, new):
    om, nm = old.get("items", {}), new.get("items", {})
    if isinstance(om, list):
        om = {x["hex_id"]: x for x in om}
    if isinstance(nm, list):
        nm = {x["hex_id"]: x for x in nm}
    cnt = {}
    only_old = sorted(set(om) - set(nm))
    only_new = sorted(set(nm) - set(om))
    for k in set(om) & set(nm):
        a, b = om[k], nm[k]
        for f in HEX_KEYS:
            if a.get(f) != b.get(f):
                cnt[f] = cnt.get(f, 0) + 1
    return {"hex_old": len(om), "hex_new": len(nm), "only_old": only_old, "only_new": only_new,
            "changed": cnt}


def _edge_diff(old, new):
    om, nm = old.get("items", {}), new.get("items", {})
    cnt = {}
    n_old = n_new = 0
    for k in set(om) | set(nm):
        a, b = om.get(k) or {}, nm.get(k) or {}
        for code in set(a) | set(b):
            ra, rb = a.get(code), b.get(code)
            n_old += 1 if isinstance(ra, dict) else 0
            n_new += 1 if isinstance(rb, dict) else 0
            if not isinstance(ra, dict) or not isinstance(rb, dict):
                if isinstance(ra, dict) or isinstance(rb, dict):
                    cnt["__record__"] = cnt.get("__record__", 0) + 1
                continue
            for f in EDGE_KEYS:
                if ra.get(f) != rb.get(f):
                    cnt[f] = cnt.get(f, 0) + 1
    return {"records_old": n_old, "records_new": n_new, "changed": cnt}


def print_diff():
    pairs = [("map_hexes.json", _hex_diff, "格"), ("map_edges_v2.json", _edge_diff, "定向边")]
    for name, fn, unit in pairs:
        op = SNAP / "_terr" / name
        lp = LIVE / "_terr" / name
        if not op.exists():
            print("  %s: 旧快照没有该文件（首次同步）" % name)
            continue
        old, new = load(op), load(lp)
        d = fn(old, new)
        print("  %s  [%s → %s]" % (name, old.get("version"), new.get("version")))
        if "hex_old" in d:
            print("    格数 %d → %d；只在旧: %s；只在新: %s" % (
                d["hex_old"], d["hex_new"], d["only_old"], d["only_new"]))
        else:
            print("    边记录 %d → %d" % (d["records_old"], d["records_new"]))
        ch = d["changed"]
        if ch:
            top = sorted(ch.items(), key=lambda kv: -kv[1])
            print("    变更(%s): %s" % (unit, "  ".join("%s=%d" % (k, v) for k, v in top)))
        else:
            print("    无字段变化")
    op = SNAP / "_terr" / "country_assign.json"
    lp = LIVE / "_terr" / "country_assign.json"
    if op.exists():
        o, n = load(op), load(lp)
        oi, ni = o.get("items", {}), n.get("items", {})
        diff = sum(1 for k in set(oi) | set(ni) if oi.get(k) != ni.get(k))
        print("  country_assign.json  条目 %d → %d，国别有变 %d 格" % (len(oi), len(ni), diff))


def stale_warnings():
    w = []
    terr = LIVE / "_terr"
    try:
        m_ca = (terr / "country_assign.json").stat().st_mtime
        m_edge = (terr / "map_edges_v2.json").stat().st_mtime
        m_hex = (terr / "map_hexes.json").stat().st_mtime
        if m_ca < m_edge - 1:
            w.append("country_assign.json (%s) 比 map_edges_v2.json (%s) 旧 —— 国别辅助层可能没跟上最新国界线" % (
                iso_mtime(terr / "country_assign.json"), iso_mtime(terr / "map_edges_v2.json")))
        if m_ca < m_hex - 1:
            w.append("country_assign.json 比 map_hexes.json 旧 —— 地形/海岸类改动未反映到国别辅助层")
    except OSError:
        pass
    return w


def main():
    check = "--check" in sys.argv
    targets = collect_targets()
    prev = load(MANIFEST) if MANIFEST.exists() else {}
    prev_files = prev.get("files", {})

    if check:
        changed = []
        for sub, name in targets:
            rel = "%s/%s" % (sub, name)
            lp = LIVE / sub / name
            if prev_files.get(rel, {}).get("sha256") != sha256(lp):
                changed.append(rel)
        print("LIVE 相对快照有变化: %d 个文件" % len(changed))
        for r in changed:
            print("  " + r)
        return 1 if changed else 0

    print("== 同步前差异（旧快照 → live） ==")
    print_diff()

    files = {}
    for sub, name in targets:
        src = LIVE / sub / name
        dst = SNAP / sub / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, dst)
        rel = "%s/%s" % (sub, name)
        files[rel] = file_record(src, rel)
        files[rel]["snapshot_sha256"] = sha256(dst)
        if files[rel]["snapshot_sha256"] != files[rel]["sha256"]:
            raise SystemExit("拷贝校验失败: %s" % rel)

    warnings = stale_warnings()
    manifest = {
        "syncedAt": datetime.now().isoformat(timespec="seconds"),
        "source": str(LIVE),
        "snapshot": str(SNAP),
        "note": "只读镜像；导入工具 (tools/import_ic_data.py) 只读这里。重跑 tools/sync_ic_map_snapshot.py 刷新。",
        "files": files,
        "warnings": warnings,
    }
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)

    print("== 已同步 %d 个文件 → %s ==" % (len(files), SNAP))
    for rel, rec in sorted(files.items()):
        print("  %-32s %10d B  %s  %s" % (rel, rec["bytes"], rec["mtime"], rec.get("version") or ""))
    for w in warnings:
        print("WARN " + w)
    print("manifest -> %s" % MANIFEST)
    return 0


if __name__ == "__main__":
    sys.exit(main())