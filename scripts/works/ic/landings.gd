extends RefCounted

## Iron Curtain (SCS #23) Landings (7.6) state machine: the Special Assets Box unit
## pool (2.3b), Air Drops (7.6b) and Amphibious Landings (7.6c). Plain data so the
## profile can snapshot it into work_state (undo / save / net snapshot), same shape
## as airwar.gd / munitions.gd.
##
## 7.6a: landings happen in any friendly Landings Phase, ONLY by units sitting in the
## player's Special Assets Box. EZOC has no effect; a hex holding an enemy unit can
## never be a landing hex; more than one unit may land into the same hex (stacking
## limit applies); landed units function normally in the following phases.
## 7.6d: once a unit sets foot on the map it NEVER goes back to the box.

const NAME_ZH := {"airborne": "空降", "commando": "突击队", "special_forces": "突击队", "marine": "陆战"}

var rules: IcRules = null
var turn := 0
## {side: [{iid, unit, name, cls, air: bool, amp: bool}]} — units still in the box.
var pool: Dictionary = {"nato": [], "wp": []}
## 7.6d: iid -> true once it landed (never returns to the box). Kept for save/undo.
var landed: Dictionary = {}
## Units that air dropped in the CURRENT Landings Phase: they cannot anchor 7.6b's
## "within 3 hexes of a friendly unit which did not just air drop itself".
var air_dropped: Dictionary = {}
## Amphibiously landed this phase (informational; they DO anchor air drops per 7.6b).
var beach_landed: Array = []


# ---------------------------------------------------------------- lifecycle
## 2.3b: the scenario's Special Assets Box contents come in as `specialUnits`.
func setup(state) -> void:
	pool = {"nato": [], "wp": []}
	landed = {}
	air_dropped = {}
	beach_landed = []
	turn = 0
	if state == null:
		return
	var su = state.scenario.get("specialUnits", [])
	if not (su is Array):
		return
	for raw in su:
		if not (raw is Dictionary):
			continue
		var iid := str(raw.get("unit", ""))
		if iid == "":
			continue
		# Already on the map at setup: it can never be a landing unit (7.6d).
		if state.unit_state.has(iid):
			landed[iid] = true
			continue
		if not pool.has(str(raw.get("side", ""))):
			continue
		var def: Dictionary = state.unit_def(iid)
		var cls := str(def.get("class", "")).to_lower()
		var kinds := _kinds_for(cls)
		if kinds.is_empty():
			continue
		pool[str(raw.get("side", ""))].append({
			"iid": iid,
			"unit": str(def.get("id", iid)),
			"name": str(raw.get("name", def.get("name", iid))),
			"cls": cls,
			"air": bool(kinds.get("air", false)),
			"amp": bool(kinds.get("amp", false)),
		})


## 2.3b：玩家对本回合 Special Assets 候选选「进 Special Assets Box」时，直入本方盒内
## （Preparation 早段 / Run-Up 增援时，当回合即可登陆）。只收 7.6 可登陆兵种。
## 已经上图或已经落地的单位不收（7.6d 永不回盒）。
func add_to_box(state, side: String, iid: String, name: String = "") -> Dictionary:
	if state == null or not pool.has(side):
		return {}
	if state.unit_state.has(iid) or bool(landed.get(iid, false)):
		return {}
	for e in pool_for(side):
		if str(e.get("iid", "")) == iid:
			return e
	var def: Dictionary = state.unit_def(iid)
	if def.is_empty():
		return {}
	var cls := str(def.get("class", "")).to_lower()
	var kinds := _kinds_for(cls)
	if kinds.is_empty():
		return {}
	var e2 := {"iid": iid, "unit": str(def.get("id", iid)),
		"name": name if name != "" else str(def.get("name", iid)),
		"cls": cls, "air": bool(kinds.get("air", false)), "amp": bool(kinds.get("amp", false))}
	pool[side].append(e2)
	return e2


func begin_turn(turn_no: int) -> void:
	turn = turn_no
	air_dropped = {}
	beach_landed = []


## 7.6b / 7.6c allowed classes. `special_forces` is the printed Commando subtype.
func _kinds_for(cls: String) -> Dictionary:
	match cls:
		"airborne":
			return {"air": true, "amp": false}
		"marine":
			return {"air": false, "amp": true}
		"commando", "special_forces":
			return {"air": true, "amp": true}
	return {}


# ---------------------------------------------------------------- queries
func pool_for(side: String) -> Array:
	return pool.get(side, [])


func find(side: String, iid: String) -> Dictionary:
	for e in pool_for(side):
		if str(e.get("iid", "")) == iid:
			return e
	return {}


func kinds_of(state, iid: String) -> Dictionary:
	var cls := str(state.unit_def(iid).get("class", "")).to_lower()
	return _kinds_for(cls)


func is_commando(state, iid: String) -> bool:
	var cls := str(state.unit_def(iid).get("class", "")).to_lower()
	return cls == "commando" or cls == "special_forces"


func kind_label(kind: String) -> String:
	return "空降" if kind == "air" else "两栖登陆"


# ---------------------------------------------------------------- validation
## ctx = {"weather": "Fair"|"Soup", "sup_idx": int}
func can_land(state, side: String, iid: String, hx: String, kind: String, ctx: Dictionary) -> Dictionary:
	if state == null:
		return {"ok": false, "error": "没有棋局"}
	if kind != "air" and kind != "amp":
		return {"ok": false, "error": "未知的登陆方式"}
	# 7.6d: a unit already on the map never lands again (this also covers a unit that
	# left the box as a normal reinforcement before it ever landed).
	if state.unit_state.has(iid):
		return {"ok": false, "error": "7.6d：该单位已经在地图上，永久失去登陆能力"}
	var e := find(side, iid)
	if e.is_empty():
		if bool(landed.get(iid, false)):
			return {"ok": false, "error": "7.6d：该单位已经落地，永久失去登陆能力"}
		return {"ok": false, "error": "该单位不在 Special Assets Box 里"}
	if kind == "air" and not bool(e.get("air", false)):
		return {"ok": false, "error": "7.6b：只有 Airborne / Commando 能空降"}
	if kind == "amp" and not bool(e.get("amp", false)):
		return {"ok": false, "error": "7.6c：只有 Marine / Commando 能两栖登陆"}
	var h: Dictionary = state.hexes.get(hx, {})
	if h.is_empty() or not bool(h.get("playable", true)):
		return {"ok": false, "error": "该格不在可推演地图内"}
	# 3.1g: Switzerland / Sweden can never be entered (landing is an entry too).
	if state.profile != null and state.profile.has_method("_is_forbidden_country") \
			and bool(state.profile._is_forbidden_country(state, hx)):
		return {"ok": false, "error": "3.1g：不能登陆进入瑞士或瑞典"}
	# 7.6a: never into a hex holding an enemy unit (EZOC has no effect).
	for uid in state.hex_units(hx):
		if state.unit_side(str(uid)) != side:
			return {"ok": false, "error": "7.6a：不能登陆到有敌军的格"}
	if kind == "air":
		var err := _check_air(state, side, iid, hx, h, ctx)
		if err != "":
			return {"ok": false, "error": err}
	else:
		var err2 := _check_amp(state, side, iid, hx, h)
		if err2 != "":
			return {"ok": false, "error": err2}
	# 7.6a: stacking limit still applies (5.1a: Attack Helicopter extra slot, commando ignored).
	if not _stack_ok(state, side, hx, iid):
		return {"ok": false, "error": "堆叠已满（5.1a：每格 2 个单位；Attack Helicopter 额外 +1，Commando 不计）"}
	return {"ok": true, "error": ""}


## map.json 里没有聚落时 `settle` 是 null（不是 "None"），必须先归一化。
func _settle(h: Dictionary) -> String:
	var v = h.get("settle")
	if v == null:
		return "None"
	var s := str(v)
	return "None" if s == "" or s == "<null>" else s


func _check_air(state, side: String, iid: String, hx: String, h: Dictionary, ctx: Dictionary) -> String:
	# 7.6b Weather: no air drops in Soup turns.
	if str(ctx.get("weather", "Fair")) == "Soup":
		return "7.6b：浓雾（Soup）天气回合不能空降"
	# 7.6b Air Superiority: the track's airDrop row lists the classes allowed this turn.
	var idx := int(ctx.get("sup_idx", -1))
	if idx >= 0 and rules != null:
		var allowed: Array = rules.airdrop_classes(idx, side)
		if not allowed.has(_airdrop_class_key(state, iid)):
			return "7.6b：当前空优等级下 %s 不能空降" % state.side_name(side)
	# 7.6b Terrain: no Major City / City / Mountain (Commando may drop anywhere).
	if not is_commando(state, iid):
		var settle := _settle(h)
		if settle == "City" or settle == "Major City":
			return "7.6b：不能空降进 Major City / City（Commando 例外）"
		if str(h.get("natural", "")) == "Mountain":
			return "7.6b：不能空降进 Mountain（Commando 例外）"
	# 7.6b Location: within 3 hexes of a friendly unit that did not itself just air drop.
	if not _airdrop_anchor(state, side, hx):
		return "7.6b：落点 3 格内没有「不是刚空降而来」的友军单位"
	return ""


func _check_amp(state, side: String, iid: String, hx: String, h: Dictionary) -> String:
	# 7.6c Terrain: non-City coastal hexes. City coastal hexes are allowed if a
	# friendly unit already occupies the hex OR the landing unit is a Commando.
	if not is_coastal(state, hx):
		return "7.6c：只能落在沿海格"
	var settle := _settle(h)
	if settle == "City" or settle == "Major City":
		var occupied := false
		for uid in state.hex_units(hx):
			if state.unit_side(str(uid)) == side:
				occupied = true
				break
		if not occupied and not is_commando(state, iid):
			return "7.6c：城市沿海格需已有友军占或登陆单位是 Commando"
	return ""


## 7.6b: 3 hexes from a friendly unit that did not itself air drop this phase.
func _airdrop_anchor(state, side: String, hx: String) -> bool:
	for uid in state.unit_state:
		var u := str(uid)
		if state.unit_side(u) != side:
			continue
		if not state.is_alive(u):
			continue
		if bool(air_dropped.get(u, false)):
			continue
		var ux := str(state.unit_state[u].get("hex", ""))
		if ux == "":
			continue
		if HexGrid.distance(ux, hx) <= 3:
			return true
	return false


func is_coastal(state, hx: String) -> bool:
	var h: Dictionary = state.hexes.get(hx, {})
	if h.is_empty():
		return false
	# 7.6c 海岸格：地图库 live coastal 字段（2026-12-26 起用户在编辑器自标，113 格）。
	# 旧地图/测试手造格没有 coastal 字段时才退回「六邻有 Ocean」的推算法。
	if h.has("coastal"):
		return int(h.get("coastal", 0)) != 0
	for nb in h.get("nb", []):
		var nk := str(nb)
		if nk == "" or not state.hexes.has(nk):
			continue
		if str(state.hexes[nk].get("natural", "")) == "Ocean":
			return true
	return false


func _stack_ok(state, side: String, hx: String, iid: String) -> bool:
	# 5.1a：与在地面上的堆叠规则共用同一套计算（额外位、Commando 豁免、堆叠上限）。
	if state.has_method("_stack_fits_with_unit"):
		return bool(state._stack_fits_with_unit(hx, side, iid))
	var limit := 2
	if state.profile != null and state.profile.has_method("stacking_limit"):
		limit = int(state.profile.stacking_limit())
	if limit <= 0:
		return true
	var n := 0
	for uid in state.hex_units(hx):
		if state.unit_side(str(uid)) != side:
			continue
		if state.profile != null and state.profile.has_method("counts_for_stacking"):
			if not bool(state.profile.counts_for_stacking(state.unit_def(str(uid)))):
				continue
		n += 1
	return n < limit


## 7.6b airDrop row uses the printed class names: airborne / commando.
func _airdrop_class_key(state, iid: String) -> String:
	return "commando" if is_commando(state, iid) else "airborne"


## Legal hexes for this unit/kind (UI highlight; same yardstick as can_land).
func eligible_hexes(state, side: String, iid: String, kind: String, ctx: Dictionary) -> Array:
	var out: Array = []
	if state == null:
		return out
	for k in state.hexes:
		var hx := str(k)
		if bool(can_land(state, side, iid, hx, kind, ctx).get("ok", false)):
			out.append(hx)
	return out


# ---------------------------------------------------------------- perform
func land(state, side: String, iid: String, hx: String, kind: String, ctx: Dictionary) -> Dictionary:
	var chk := can_land(state, side, iid, hx, kind, ctx)
	if not bool(chk.get("ok", false)):
		return chk
	var e := find(side, iid)
	# 7.6e: Nuke / Chem markers do not preclude landing; the 7.5d entry roll still
	# happens — `_place_unit` fires profile.on_unit_placed for it.
	state._place_unit(iid, hx, false)
	# 7.6c 表现层：两栖登陆播"登陆艇自海上开来、触滩下船"的动画；
	# 空降（7.6b）不走这条链路（伞降另有表现）。
	if state.has_signal("fx_event"):
		state.fx_event.emit("landing", {"hex": hx, "hx": hx, "side": side, "uid": iid,
			"kind": kind, "name": str(e.get("name", iid)), "cls": str(e.get("cls", ""))})
	var idx := pool_for(side).find(e)
	if idx >= 0:
		pool_for(side).remove_at(idx)
	landed[iid] = true
	if kind == "air":
		air_dropped[iid] = true
	else:
		beach_landed.append(iid)
	state.log_event("%s %s %s 于 %s 登陆（7.6%s）" % [state.side_name(side),
		kind_label(kind), str(e.get("name", iid)), hx, "b" if kind == "air" else "c"])
	return {"ok": true, "error": "", "hex": hx, "name": str(e.get("name", iid)), "kind": kind}


func snapshot() -> Dictionary:
	return {"turn": turn, "pool": pool.duplicate(true), "landed": landed.duplicate(true),
		"air_dropped": air_dropped.duplicate(true), "beach_landed": beach_landed.duplicate(true)}


func restore(s: Dictionary) -> void:
	turn = int(s.get("turn", 0))
	var p = s.get("pool", {})
	pool = {"nato": [], "wp": []}
	if p is Dictionary:
		for side in ["nato", "wp"]:
			var arr = p.get(side, [])
			pool[side] = arr.duplicate(true) if arr is Array else []
	landed = (s.get("landed", {}) as Dictionary).duplicate(true) if s.get("landed") is Dictionary else {}
	air_dropped = (s.get("air_dropped", {}) as Dictionary).duplicate(true) \
		if s.get("air_dropped") is Dictionary else {}
	var bl = s.get("beach_landed", [])
	beach_landed = bl.duplicate(true) if bl is Array else []
