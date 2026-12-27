extends RefCounted

## Iron Curtain Special Munitions (7.5) state machine: release declarations (7.5a),
## Nuke / Chem strikes (7.5b / 7.5c), marker inventory + on-map markers, 7.5d entry
## rolls and the turn-end Chem marker removal. Plain data so the profile can
## snapshot it into work_state (undo / save / net snapshot), same shape as airwar.gd.
## Order inside the phase: 1.4 「Special Munitions WP executes first, NATO second」;
## 4.2 reverses it when NATO is the aggressor.

const KINDS := ["nuclear", "chemical"]

var rules: IcRules = null
var turn := 0
## "" = not started (Run-Up / before first War Turn) | "active" | "done"
var stage := ""
## ["wp", "nato"] or ["nato", "wp"] (4.2 NATO aggressor)
var order: Array = []
var slot := 0
var done: Dictionary = {"nato": false, "wp": false}
## markers still in the Special Assets Box: {side: {nuclear: n, chemical: n}}
var left: Dictionary = {"nato": {"nuclear": 0, "chemical": 0}, "wp": {"nuclear": 0, "chemical": 0}}
## 7.5a: release is permanent; enemy release does not count as your own.
var released: Dictionary = {"nato": {"nuclear": false, "chemical": false},
	"wp": {"nuclear": false, "chemical": false}}
## Nuke markers (never removed): hex -> {by: side, nato: bool, serial: int}.
## `nato` = NATO nuked this hex at some point -> 8.3 counts it as WP occupied.
var nuke: Dictionary = {}
## Chem markers (removed at each War Turn End): hex -> {by: side, serial: int}
var chem: Dictionary = {}
var serial_seq := 0
## 7.5d: "uid|kind|serial" -> true (rolled once; no repeat roll just for sitting)
var rolled: Dictionary = {}
## 7.5a: same type against the same hex in one turn = no extra effect (marker still spent)
var struck_turn: Dictionary = {"nuclear": {}, "chemical": {}}
var last_strike: Dictionary = {}


# ---------------------------------------------------------------- lifecycle
func setup(scenario: Dictionary) -> void:
	var sm = scenario.get("specialMarkers", {})
	if not (sm is Dictionary):
		sm = {}
	left = {"nato": {"nuclear": 0, "chemical": 0}, "wp": {"nuclear": 0, "chemical": 0}}
	for side in ["nato", "wp"]:
		var d = sm.get(side, {})
		if not (d is Dictionary):
			d = {}
		left[side]["nuclear"] = int(d.get("nuclear", 0))
		left[side]["chemical"] = int(d.get("chemical", 0))
	released = {"nato": {"nuclear": false, "chemical": false},
		"wp": {"nuclear": false, "chemical": false}}
	nuke = {}
	chem = {}
	serial_seq = 0
	rolled = {}
	struck_turn = {"nuclear": {}, "chemical": {}}
	done = {"nato": false, "wp": false}
	slot = 0
	turn = 0
	stage = ""
	last_strike = {}


## Start one War Turn's Special Munitions cycle (called before the first slot).
func begin_turn(turn_no: int, nato_aggressor: bool) -> void:
	turn = turn_no
	order = ["nato", "wp"] if nato_aggressor else ["wp", "nato"]
	slot = 0
	done = {"nato": false, "wp": false}
	struck_turn = {"nuclear": {}, "chemical": {}}
	last_strike = {}
	stage = "active"


func cur_side() -> String:
	return str(order[slot]) if slot >= 0 and slot < order.size() else ""


func is_released(side: String, kind: String) -> bool:
	return bool((released.get(side, {}) as Dictionary).get(kind, false))


func nuke_at(hx: String) -> Dictionary:
	var v = nuke.get(hx, {})
	return v if v is Dictionary else {}


func chem_at(hx: String) -> Dictionary:
	var v = chem.get(hx, {})
	return v if v is Dictionary else {}


## 7.5a: any map hex may be targeted EXCEPT an Eastern Map Edge hex holding an
## Entry Area Stripe (map.json `entry_letter` non-empty; normal air strikes unaffected).
func is_forbidden_target(state, hx: String) -> bool:
	if not state.hexes.has(hx):
		return false
	var h: Dictionary = state.hexes[hx]
	# map.json 里非入场带格的 entry_letter 是 null，不是 ""。
	var el = h.get("entry_letter")
	return el != null and str(el) != ""


# ---------------------------------------------------------------- 7.5a release
func release(side: String, kind: String) -> Dictionary:
	if stage != "active":
		return {"ok": false, "error": "not_special_phase"}
	if side != cur_side() or bool(done.get(side, false)):
		return {"ok": false, "error": "not_your_slot"}
	if not KINDS.has(kind):
		return {"ok": false, "error": "bad_kind"}
	if bool(released[side][kind]):
		return {"ok": false, "error": "already_released"}
	released[side][kind] = true
	return {"ok": true, "side": side, "kind": kind}


# ---------------------------------------------------------------- 7.5b / 7.5c strikes
func strike(state, side: String, kind: String, hx: String) -> Dictionary:
	if stage != "active":
		return {"ok": false, "error": "not_special_phase"}
	if side != cur_side() or bool(done.get(side, false)):
		return {"ok": false, "error": "not_your_slot"}
	if not KINDS.has(kind):
		return {"ok": false, "error": "bad_kind"}
	if not bool(released[side][kind]):
		return {"ok": false, "error": "not_released"}
	if int(left[side][kind]) <= 0:
		return {"ok": false, "error": "no_marker"}
	if not state.hexes.has(hx):
		return {"ok": false, "error": "bad_hex"}
	if is_forbidden_target(state, hx):
		return {"ok": false, "error": "entry_stripe"}
	# Each marker allows exactly one strike of its type; a repeat against the same
	# hex in the same turn spends the marker but has no additional effect (7.5a).
	left[side][kind] = int(left[side][kind]) - 1
	var left_now := int(left[side][kind])
	if (struck_turn[kind] as Dictionary).has(hx):
		# 7.5a：同回合对同格重复打击无额外效果，但仍耗标记；8.3 只看「NATO 在该格
		# 爆过核」这一事实，所以后手 NATO 重复核击也要补记 nato=true（不重掷、不新开 serial）。
		if kind == "nuclear" and side == "nato":
			var mk_rep: Dictionary = nuke.get(hx, {}) if nuke.get(hx, {}) is Dictionary else {}
			if mk_rep.is_empty():
				mk_rep = {"by": side, "serial": 0, "nato": true}
				nuke[hx] = mk_rep
			else:
				mk_rep["nato"] = true
		last_strike = {"side": side, "kind": kind, "hex": hx, "repeat": true, "results": []}
		return {"ok": true, "repeat": true, "hex": hx, "kind": kind, "results": [], "left": left_now}
	struck_turn[kind][hx] = true
	var mk: Dictionary = nuke if kind == "nuclear" else chem
	var entry: Dictionary = mk.get(hx, {}) if mk.get(hx, {}) is Dictionary else {}
	var serial := int(entry.get("serial", 0))
	if serial == 0:
		serial_seq += 1
		serial = serial_seq
		entry = {"by": side, "serial": serial, "nato": false}
		mk[hx] = entry
	if kind == "nuclear" and side == "nato":
		entry["nato"] = true
	# 7.5b/7.5c 表现层：先放打击动画，随后的消灭/减损特效会按爆点时刻对齐。
	if state.has_signal("fx_event"):
		state.fx_event.emit("nuke" if kind == "nuclear" else "chem",
			{"hx": hx, "side": side, "kind": kind})
	var results: Array = []
	for raw in state.hex_units(hx):
		var uid := str(raw)
		var roll: int = state.roll_d6()
		var res := "none"
		if kind == "nuclear":
			res = str(rules.nuclear_strike_result(roll))
		else:
			res = str(rules.chemical_strike_result(roll))
		rolled["%s|%s|%d" % [uid, kind, serial]] = true
		var rec := {"uid": uid, "name": state.unit_name(uid), "roll": roll, "result": res}
		if res == "elim":
			state.eliminate_unit(uid)
		elif res == "step":
			state._step_loss_unit(uid)
		rec["alive"] = state.is_alive(uid)
		results.append(rec)
	last_strike = {"side": side, "kind": kind, "hex": hx, "repeat": false, "serial": serial,
		"results": results}
	return {"ok": true, "repeat": false, "hex": hx, "kind": kind, "serial": serial,
		"results": results, "left": left_now}


func finish_side(side: String) -> Dictionary:
	if stage != "active":
		return {"ok": false, "error": "not_special_phase"}
	if side != cur_side() or bool(done.get(side, false)):
		return {"ok": false, "error": "not_your_slot"}
	done[side] = true
	if slot >= order.size() - 1:
		stage = "done"
		return {"ok": true, "stage": stage, "done": true}
	slot += 1
	return {"ok": true, "stage": stage, "done": false, "next": cur_side()}


# ---------------------------------------------------------------- 7.5d entry rolls
## A unit enters a hex holding a marker (move / advance / retreat / placement all
## come through here). Roll once per (unit, kind, marker instance); a hex holding
## BOTH a Nuke and a Chem marker makes both rolls (7.5e).
func enter_hex(state, uid: String, hx: String) -> Array:
	var out: Array = []
	if hx == "" or not state.is_alive(uid):
		return out
	var unit_side := str(state.unit_side(uid))
	for kind in KINDS:
		if not state.is_alive(uid):
			break
		var mk: Dictionary = nuke_at(hx) if kind == "nuclear" else chem_at(hx)
		if mk.is_empty():
			continue
		var key := "%s|%s|%d" % [uid, kind, int(mk.get("serial", 0))]
		if rolled.has(key):
			continue
		rolled[key] = true
		var roll: int = state.roll_d6()
		var res := "none"
		if kind == "nuclear":
			res = str(rules.nuclear_entry_result(roll))
		else:
			res = str(rules.chemical_entry_result(roll, unit_side))
		var rec := {"uid": uid, "kind": kind, "hex": hx, "roll": roll, "result": res, "side": unit_side}
		if res == "step":
			state._step_loss_unit(uid)
			rec["alive"] = state.is_alive(uid)
		out.append(rec)
	return out


## 7.5d: remove every Chem marker after the NATO Collapse Check at Turn End.
## Nuke markers are never removed.
func remove_chem() -> int:
	var n := chem.size()
	chem.clear()
	return n


func snapshot() -> Dictionary:
	return {"turn": turn, "stage": stage, "order": order.duplicate(), "slot": slot,
		"done": done.duplicate(), "left": left.duplicate(true), "released": released.duplicate(true),
		"nuke": nuke.duplicate(true), "chem": chem.duplicate(true), "serial_seq": serial_seq,
		"rolled": rolled.duplicate(), "struck_turn": struck_turn.duplicate(true),
		"last_strike": last_strike.duplicate(true)}


func restore(s: Dictionary) -> void:
	turn = int(s.get("turn", 0))
	stage = str(s.get("stage", ""))
	order = (s.get("order", []) as Array).duplicate()
	slot = int(s.get("slot", 0))
	done = (s.get("done", {"nato": false, "wp": false}) as Dictionary).duplicate()
	left = (s.get("left", left) as Dictionary).duplicate(true)
	released = (s.get("released", released) as Dictionary).duplicate(true)
	nuke = (s.get("nuke", {}) as Dictionary).duplicate(true)
	chem = (s.get("chem", {}) as Dictionary).duplicate(true)
	serial_seq = int(s.get("serial_seq", 0))
	rolled = (s.get("rolled", {}) as Dictionary).duplicate()
	struck_turn = (s.get("struck_turn", {"nuclear": {}, "chemical": {}}) as Dictionary).duplicate(true)
	last_strike = (s.get("last_strike", {}) as Dictionary).duplicate(true)