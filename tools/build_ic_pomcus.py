# -*- coding: utf-8 -*-
"""IC 9.1 Historical POMCUS（可选）→ data/works/ic/pomcus.json

规则原文（rules.json IC-9.1）按年代/回合/格点名 US、CA 增援的 POMCUS 站点。
本表照 IC-9.1 印面逐条转录，再把每条的 unit 与 data/works/ic/scenario_*.json
（OOA 增援表）按「年代 + 战争回合 + 编队番号」对齐，填 units（ID 列表）。
对齐不上（或数量不一致）的条目只登记进 gaps，不臆造 unit。
每条印刷条目只出 1 条 entry（同年代的两个剧本共用一份 units，记在 scenarios 里），gaps 同。

用法：python tools/build_ic_pomcus.py
"""
import json
import sys
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parents[1]
IC = ROOT / "data" / "works" / "ic"

# ---------------------------------------------------------------- IC-9.1 转录
# printed 照规则原文；turn 是该条在 10.x 战争回合（scenario periodTurn）里的回号。
TABLE = {
    "1962": {
        "scenarios": ["10_3"],
        "entries": [
            dict(turn=3, printTurn=3, hex="23.30", place="Kaiserslautern", formation="4 US Inf Div",
                 printed="Turn 3 Kaiserslautern (23.30): 4 US Inf Div (1-2-8 Inf Bn (1/12, 2/47))"),
            dict(turn=4, printTurn=4, hex="23.27", place="Mannheim", formation="1 US Inf Div",
                 printed="Turn 4 Mannheim (23.27): 1 US Inf Div (1-2-8 Inf Bn (1/5, 2/26, 1/28))"),
            dict(turn=5, printTurn=5, hex="43.30", place="Emmen", formation="2 US Inf Div",
                 printed="Turn 5 Emmen (43.30): 2 US Inf Div (1-2-8 Inf Bn (2/1, 2/9, 1/11, 2/23, 1/87))"),
            dict(turn=6, printTurn=6, hex="34.32", place="Mönchengladbach", formation="2 US Arm Div",
                 printed="Turn 6 Mönchengladbach (34.32): 2 US Arm Div (5-5-9 Arm Bde (CCA), 3-3-9 Arm Bde (CCB, CCC))"),
        ],
    },
    "1975": {
        "scenarios": ["10_4"],
        "entries": [
            dict(turn=3, printTurn=3, hex="34.32", place="Mönchengladbach", formation="",
                 printed="Turn 3 Mönchengladbach (34.32): 5-4-9 US Arm Cav Rgt (3)"),
            dict(turn=3, printTurn=3, hex="23.27", place="Mannheim", formation="1 US Inf Div",
                 printed="Turn 3 Mannheim (23.27): 1 US Inf Div (4-4-8 Mech Inf Bde (1), 5-3-8 Arm Bde (2))"),
            dict(turn=4, printTurn=4, hex="34.32", place="Mönchengladbach", formation="2 US Arm Div",
                 printed="Turn 4 Mönchengladbach (34.32): 2 US Arm Div (6-4-8 Arm Bde (1), 5-3-8 Arm Bde (2))"),
            dict(turn=5, printTurn=5, hex="33.35", place="Maastricht", formation="1 US Cav Div",
                 printed="Turn 5 Maastricht (33.35): 1 US Cav Div (6-4-8 Arm Bde (1), 4-4-8 Mech Inf Bde (2), 3-3-8 Arm Bde (3))"),
        ],
    },
    "1983": {
        "scenarios": ["10_5", "10_6"],
        "entries": [
            dict(turn=3, printTurn=3, hex="34.32", place="Mönchengladbach", formation="",
                 printed="Turn 3 Mönchengladbach (34.32): 5-4-9 US Arm Cav Rgt (3), 8-8-[10] US Attack Helo Bde (6)"),
            dict(turn=3, printTurn=3, hex="23.27", place="Mannheim", formation="1 US Inf Div",
                 printed="Turn 3 Mannheim (23.27): 1 US Inf Div (4-4-8 Mech Inf Bde (1), 5-3-8 Arm Bde (2), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=4, printTurn=4, hex="34.32", place="Mönchengladbach", formation="2 US Arm Div",
                 printed="Turn 4 Mönchengladbach (34.32): 2 US Arm Div (6-4-8 Arm Bde (1), 5-3-8 Arm Bde (2), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=4, printTurn=4, hex="23.30", place="Kaiserslautern", formation="4 US Inf Div",
                 printed="Turn 4 Kaiserslautern (23.30): 4 US Inf Div (5-4-8 Mech Inf Bde (1), 5-3-8 Arm Bde (2), 4-4-8 Mech Inf Bde (3), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=5, printTurn=5, hex="33.35", place="Maastricht", formation="1 US Cav Div",
                 printed="Turn 5 Maastricht (33.35): 1 US Cav Div (6-4-8 Arm Bde (1), 4-4-8 Mech Inf Bde (2), 3-3-8 Arm Bde (3), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=5, printTurn=5, hex="43.30", place="Emmen", formation="5 US Inf Div",
                 printed="Turn 5 Emmen (43.30): 5 US Inf Div (6-5-9 Arm Bde (1), 7-6-9 Mech Inf Bde (2), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=5, printTurn=5, hex="22.30", place="Pirmasens", formation="",
                 printed="Turn 5 Pirmasens (22.30): 7-5-9 US Arm Bde (194), 4-4-8 US Mech Inf Bde (197)"),
            dict(turn=7, printTurn=7, hex="16.30", place="Lahr", formation="",
                 printed="Turn 7 Lahr (16.30): 4-6-9 Can Mech Inf Bde (5), 5-6-9 Can Mech Inf Bde (1)"),
        ],
    },
    "1989": {
        "scenarios": ["10_7", "10_8"],
        "entries": [
            dict(turn=3, printTurn=3, hex="34.32", place="Mönchengladbach", formation="",
                 printed="Turn 3 Mönchengladbach (34.32): 9-9-9 Arm Cav Rgt (3), 8-8-[10] Attack Helo Bde (6)"),
            dict(turn=3, printTurn=3, hex="23.27", place="Mannheim", formation="1 US Inf Div",
                 printed="Turn 3 Mannheim (23.27): 1 Inf Div (7-6-9 Mech Inf Bde (1), 6-5-9 Arm Bde (2), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=4, printTurn=4, hex="34.32", place="Mönchengladbach", formation="2 US Arm Div",
                 printed="Turn 4 Mönchengladbach (34.32): 2 Arm Div (6-6-9 Arm Bde (1), 7-7-9 Mech Inf Bde (2), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=4, printTurn=4, hex="23.30", place="Kaiserslautern", formation="4 US Inf Div",
                 printed="Turn 4 Kaiserslautern (23.30): 4 Inf Div (8-6-9 Mech Inf Bde (1), 7-5-9 Arm Bde (2), 5-5-9 Mech Inf Bde (3), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=5, printTurn=5, hex="33.35", place="Maastricht", formation="1 US Cav Div",
                 printed="Turn 5 Maastricht (33.35): 1 Cav Div (7-7-9 Mech Inf Bde (1), 6-6-9 Arm Bde (2), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=5, printTurn=5, hex="43.30", place="Emmen", formation="5 US Inf Div",
                 printed="Turn 5 Emmen (43.30): 5 Inf Div (6-5-9 Arm Bde (1), 7-6-9 Mech Inf Bde (2), 4-4-[10] Attack Helo Bde (4))"),
            dict(turn=5, printTurn=5, hex="22.30", place="Pirmasens", formation="",
                 printed="Turn 5 Pirmasens (22.30): 7-5-9 Arm Bde (194), 4-4-8 Mech Inf Bde (197)"),
            dict(turn=7, printTurn=7, hex="16.30", place="Lahr", formation="",
                 printed="Turn 7 Lahr (16.30): 4-6-9 Can Mech Inf Bde (5), 5-6-9 Can Mech Inf Bde (1)"),
            # 印面 9.1 把下面两枚写在 Turn 9；1989 OOA 摘要把它们列在 Turn 8（10.7/10.8 war 回合 8）。
            dict(turn=8, printTurn=9, hex="33.35", place="Maastricht", formation="1 US Cav Div",
                 printed="Turn 9 Maastricht (33.35): 1 Cav Div (6-6-8 Arm Bde (155))",
                 note="印面回合号为 Turn 9；1989 OOA/10.7-10.8 增援表在 war 回合 8 → 按 OOA 回合对齐"),
            dict(turn=8, printTurn=9, hex="43.30", place="Emmen", formation="5 US Inf Div",
                 printed="Turn 9 Emmen (43.30): 5 Inf Div (4-4-8 Mech Inf Bde (256))",
                 note="印面回合号为 Turn 9；1989 OOA/10.7-10.8 增援表在 war 回合 8 → 按 OOA 回合对齐"),
        ],
    },
}


def us_ca_units(batch):
    return [str(u.get("unitId", "")) for u in batch.get("units", [])
            if str(u.get("nation", "")).lower() in ("us", "ca")]


def resolve_era(era_label, spec):
    """每条印刷条目只出 1 条 entry（同年代多剧本时合并，记在 scenarios 里）。

    10.5/10.6、10.7/10.8 的 OOA 增援表同构，同一个点名的 units 在两个剧本一致。
    逐剧本各抄一份会让 entries / gaps 翻倍（同一条印刷条目计两次）。
    """
    entries = []
    gaps = []
    scens = spec["scenarios"]
    pools_by_scen = {}
    for scen_id in scens:
        sc = json.loads((IC / f"scenario_{scen_id}.json").read_text(encoding="utf-8"))
        pools = {}
        for b in sc.get("reinforcements", []):
            if str(b.get("side", "")) != "nato" or str(b.get("period", "")) != "war":
                continue
            tn = int(b.get("periodTurn", 0))
            pools.setdefault((tn, str(b.get("formation", ""))), []).append(us_ca_units(b))
        pools_by_scen[scen_id] = pools
    for e in spec["entries"]:
        key = (int(e["turn"]), str(e.get("formation", "")))
        hits = {}
        for scen_id in scens:
            cands = pools_by_scen[scen_id].get(key, [])
            print(f"  [{era_label}/{scen_id}] turn {e['turn']} {e['place']} ({e['hex']}) "
                  f"formation={e.get('formation')!r} → {len(cands)} 批: {cands}")
            # 同 (回合, 编队) 可能有多批（另一批不带 US/CA 单位时为空列表），取唯一非空的一批
            nonempty = [c for c in cands if c]
            if len(nonempty) == 1:
                hits[scen_id] = nonempty[0]
            elif len(nonempty) > 1:
                print(f"    ! 多批都可选 {nonempty} → 登记待核")
                hits[scen_id] = None
            else:
                hits[scen_id] = None
        lists = [hits[s] for s in scens]
        ok_scens = [s for s in scens if hits[s]]
        distinct = {json.dumps(x, sort_keys=True) for x in lists if x}
        ok = all(x is not None for x in lists) and len(distinct) == 1
        if len(distinct) > 1:
            print(f"    ! 同一条目各剧本对上的 units 不一致 {hits} → 登记待核")
        units = lists[0] if ok else []
        entries.append(dict(e, units=units, scenarios=scens if ok else ok_scens,
                            status="ok" if ok else "gap"))
        if not ok:
            gaps.append(dict(era=era_label, scenarios=scens, turn=int(e["turn"]),
                             printTurn=int(e.get("printTurn", e["turn"])),
                             hex=e["hex"], place=e["place"],
                             printed=e["printed"],
                             reason="10.5/10.6 的 OOA 增援表止于 Turn 6，无该两枚 Can 旅的增援条目（10.5/10.6 增援表内也没有 war Turn 7 批次）"
                             if scens == ["10_5", "10_6"]
                             else "未能在该年代增援表里按（回合, 编队）唯一定位"))
    return entries, gaps


def main():
    out = {
        "schema": "ic-pomcus/1",
        "workId": "iron-curtain",
        "ref": "IC-9.1",
        "title": "Historical POMCUS",
        "note": "可选规则（9.1）：US/CA 点名增援改在清单所列 POMCUS 格入场；未列单位仍按 5.3b。"
                "1945 无 POMCUS 站点（9.1：Use the map symbol as desired for Reinforcements, "
                "but there are no specific units assigned to any given location）→ 1945 不设条目。",
        "eras": {},
        "gaps": [],
    }
    print("== resolve IC-9.1 ==")
    for label in ("1962", "1975", "1983", "1989"):
        spec = TABLE[label]
        entries, gaps = resolve_era(label, spec)
        out["eras"][label] = {"scenarios": spec["scenarios"], "entries": entries}
        out["gaps"].extend(gaps)
    p = IC / "pomcus.json"
    p.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    n_ok = sum(1 for e in out["eras"].values() for x in e["entries"] if x["status"] == "ok")
    n_gap = sum(1 for e in out["eras"].values() for x in e["entries"] if x["status"] != "ok")
    print(f"written {p}: entries ok={n_ok} gap={n_gap}")
    for g in out["gaps"]:
        print("  GAP", g["era"], g["turn"], g["hex"], g["place"], g["reason"])


if __name__ == "__main__":
    main()