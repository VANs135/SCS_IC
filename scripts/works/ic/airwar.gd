extends RefCounted

## Iron Curtain Air War (7.3) + Ground Strike (7.4) state machine.
## Every value comes from data/works/ic (tracks.airSuperiority, air_loss.json,
## tec_combat_1945 / tec_combat_1962_1989) through IcRules; the rule flow is:
##   Air Assignment (7.3b) -> Air Superiority Level (7.3d) -> Potential Loss
##   Check (7.3e) -> Loss Resolution (7.3e) -> Ground Strikes (7.4 / 7.4a).
## Air units live in boxes, not on the map; the whole state is plain data so
## the profile can snapshot it into work_state (undo / save / net snapshot).

const BOX_AVAILABLE := "available"
const BOX_SUPERIORITY := "superiority"
const BOX_STRIKE := "strike"
const BOX_POTENTIAL := "potential"
const BOX_RECOVERY := "recovery"
const BOX_DESTROYED := "destroyed"

const STAGE_ASSIGN := "assign"
const STAGE_SUPERIORITY := "superiority"
const STAGE_LOSSES := "losses"
const STAGE_RESOLVE := "resolve"
const STAGE_DONE := "done"

var rules: IcRules = null
## [{iid, unit, side, box, face, return_turn}]
var units: Array = []
var weather := "Fair"
var sup_idx := 2
var turn := 0
var assigned: Dictionary = {"nato": false, "wp": false}
var stage := ""
var strike: Dictionary = {}
var last_superiority: Dictionary = {}
var last_check: Array = []
var last_resolution: Array = []


# ---------------------------------------------------------------- lifecycle
func setup(scenario: Dictionary) -> void:
	units.clear()
	for e in scenario.get("airUnits", []):
		if not (e is Dictionary):
			continue
		var iid := str(e.get("iid", ""))
		var uid := str(e.get("unit", ""))
		if iid == "" or uid == "":
			continue
		units.append({"iid": iid, "unit": uid, "side": str(e.get("side", "")),
			"box": BOX_AVAILABLE, "face": "front", "return_turn": 0})
	weather = str(scenario.get("weather", "Fair"))
	if weather == "":
		weather = "Fair"
	sup_idx = 2
	turn = 0
	assigned = {"nato": false, "wp": false}
	stage = ""
	strike = {}
	last_superiority = {}
	last_check = []
	last_resolution = []


## Start a new War Turn's air cycle (before Air Assignment).
func begin_turn(turn_no: int) -> void:
	turn = turn_no
	# 7.3b / 7.4：上一回合留在任务盒里的飞机不能跨回合继续占盒；新回合
	# 只能从 Available Box 重新指派（防旧存档/未清盒残留绕过指派）。
	return_lingering_assignments()
	assigned = {"nato": false, "wp": false}
	stage = STAGE_ASSIGN
	strike = {}
	last_superiority = {}
	last_check = []
	last_resolution = []


## 7.4：Ground Strikes 阶段结束时仍未出击的 Strike Box 飞机回 Available
## （本回合未使用；次回合重新指派）。只动指定的一方，另一方还要用。
func return_unused_strikes(side: String = "") -> Array:
	var out: Array = []
	for u in units:
		if str(u.get("box", "")) != BOX_STRIKE:
			continue
		if side != "" and str(u.get("side", "")) != side:
			continue
		u["box"] = BOX_AVAILABLE
		u["face"] = "front"
		u["return_turn"] = 0
		out.append(str(u.get("iid", "")))
	return out


## 新 War Turn 开场清掉任何仍滞留在 Superiority / Strike 盒的飞机（正常流程
## 已在 7.3e / 7.4 回 Available；这里兜底读档或中途打断）。
func return_lingering_assignments() -> Array:
	var out: Array = []
	for u in units:
		var box := str(u.get("box", ""))
		if box != BOX_SUPERIORITY and box != BOX_STRIKE:
			continue
		u["box"] = BOX_AVAILABLE
		u["face"] = "front"
		u["return_turn"] = 0
		out.append(str(u.get("iid", "")))
	return out


## 3.2 Weather Phase: one die, 1-2 Soup / 3-6 Fair.
func roll_weather(state) -> Dictionary:
	var roll: int = state.roll_d6()
	weather = str(rules.weather_for(roll))
	return {"roll": roll, "weather": weather}


## 7.3e / 2.3b: recovery air units return in that turn's Air & Special Assets
## Reinforcement Phase. Call before begin_turn() (turn already = war_turn).
func reinforce(turn_no: int) -> Array:
	var back: Array = []
	for u in units:
		if str(u.get("box", "")) == BOX_RECOVERY and int(u.get("return_turn", 0)) == turn_no:
			u["box"] = BOX_AVAILABLE
			u["face"] = "front"
			u["return_turn"] = 0
			back.append(str(u.get("iid", "")))
	return back


## 5.3c：Air units always arrive in the Player Display's Available Box and nowhere
## else. 增援空军按回合直接落 Available Box（新开一个实例 iid：<unit>#A<n>）。
func arrive(side: String, unit_ids: Array) -> Array:
	var ids: Array = []
	for raw in unit_ids:
		var uid := str(raw)
		if uid == "":
			continue
		var n := 0
		for u in units:
			if base_of(str(u.get("iid", ""))) == uid:
				n += 1
		var iid := "%s#A%d" % [uid, n + 1]
		units.append({"iid": iid, "unit": uid, "side": side,
			"box": BOX_AVAILABLE, "face": "front", "return_turn": 0})
		ids.append(iid)
	return ids


func snapshot() -> Dictionary:
	return {"units": units.duplicate(true), "weather": weather, "sup_idx": sup_idx,
		"turn": turn, "assigned": assigned.duplicate(), "stage": stage,
		"strike": strike.duplicate(true), "last_superiority": last_superiority.duplicate(true),
		"last_check": last_check.duplicate(true), "last_resolution": last_resolution.duplicate(true)}


func restore(s: Dictionary) -> void:
	units = (s.get("units", []) as Array).duplicate(true)
	weather = str(s.get("weather", "Fair"))
	sup_idx = int(s.get("sup_idx", 2))
	turn = int(s.get("turn", 0))
	assigned = (s.get("assigned", {"nato": false, "wp": false}) as Dictionary).duplicate()
	stage = str(s.get("stage", ""))
	strike = (s.get("strike", {}) as Dictionary).duplicate(true)
	last_superiority = (s.get("last_superiority", {}) as Dictionary).duplicate(true)
	last_check = (s.get("last_check", []) as Array).duplicate(true)
	last_resolution = (s.get("last_resolution", []) as Array).duplicate(true)


# ---------------------------------------------------------------- unit helpers
static func base_of(iid: String) -> String:
	var k := iid.find("#")
	return iid.substr(0, k) if k >= 0 else iid


func _find(iid: String) -> Dictionary:
	for u in units:
		if str(u.get("iid", "")) == iid:
			return u
	return {}


func face_info(state, iid: String, face: String) -> Dictionary:
	var d: Dictionary = state.unit_def(base_of(iid))
	var af = d.get("air_faces", {})
	if af is Dictionary and af.has(face):
		return af[face]
	# Flat-field fallback (same values the importer mirrors on the prototype).
	# JSON null（单面机没有第二面）不能当成角色名。
	if face == "back":
		var rb = d.get("role_back", "")
		if rb != null and str(rb) != "":
			return {"role": str(rb),
				"all_weather": bool(d.get("all_weather", false)),
				"strike_x2": bool(d.get("strike_x2", false)) and str(d.get("strike_x2_face", "")) == "back"}
	if face == "front":
		return {"role": str(d.get("role", "")),
			"all_weather": bool(d.get("all_weather", false)),
			"strike_x2": bool(d.get("strike_x2", false)) and str(d.get("strike_x2_face", "front")) != "back"}
	return {}


func _has_face(state, iid: String, face: String) -> bool:
	var d: Dictionary = state.unit_def(base_of(iid))
	var af = d.get("air_faces", {})
	return af is Dictionary and af.has(face) and str(af[face].get("role", "")) != ""


## Face to turn up when assigning this unit to `box` under current weather.
## "" = cannot be assigned there (role mismatch, no such face, or Soup + not W).
func assign_face_for(state, iid: String, box: String) -> String:
	if box != BOX_SUPERIORITY and box != BOX_STRIKE:
		return ""
	for face in ["front", "back"]:
		if face == "back" and not _has_face(state, iid, "back"):
			continue
		var info := face_info(state, iid, face)
		if str(info.get("role", "")) != box:
			continue
		if weather == "Soup" and not bool(info.get("all_weather", false)):
			continue
		return face
	return ""


func can_assign(state, iid: String, box: String) -> bool:
	var cur := unit_box(iid)
	if cur != BOX_AVAILABLE and cur != BOX_SUPERIORITY and cur != BOX_STRIKE:
		return false
	return assign_face_for(state, iid, box) != ""


## 7.3b：双方同时指派、各自保密。已确认的一方在对方确认前，盒内分布对外不揭晓
## （界面按这个钩子把该方的名册封存；规则判定不受影响）。
func secret_assignment() -> bool:
	return true


func units_in(side: String, box: String) -> Array:
	var out: Array = []
	for u in units:
		if str(u.get("side", "")) == side and str(u.get("box", "")) == box:
			out.append(str(u.get("iid", "")))
	return out


func unit_box(iid: String) -> String:
	return str(_find(iid).get("box", ""))


func unit_face(iid: String) -> String:
	return str(_find(iid).get("face", "front"))


func face_role(state, iid: String, face: String) -> String:
	return str(face_info(state, iid, face).get("role", ""))


func face_all_weather(state, iid: String, face: String) -> bool:
	return bool(face_info(state, iid, face).get("all_weather", false))


func face_strike_x2(state, iid: String, face: String) -> bool:
	return bool(face_info(state, iid, face).get("strike_x2", false))


# ---------------------------------------------------------------- 7.3b Air Assignment
## Place a unit into a mission box (or back to Available). Only allowed during
## the assignment stage and before that side has confirmed its assignment.
func assign(state, iid: String, box: String) -> Dictionary:
	if stage != STAGE_ASSIGN:
		return {"ok": false, "error": "not_assign_stage"}
	var u := _find(iid)
	if u.is_empty():
		return {"ok": false, "error": "unknown_unit"}
	var side := str(u.get("side", ""))
	if bool(assigned.get(side, false)):
		return {"ok": false, "error": "side_locked"}
	# 7.3b：只有 Available Box 的飞机能接受新指派（指派阶段内可改到另一个
	# 任务盒或放回 Available）；Recovery / Destroyed / Potential Loss 盒不可指派。
	var cur_box := str(u.get("box", ""))
	if cur_box != BOX_AVAILABLE and cur_box != BOX_SUPERIORITY and cur_box != BOX_STRIKE:
		return {"ok": false, "error": "not_available"}
	if box == BOX_AVAILABLE:
		# 回 Available Box 即翻回正面：本回合未选任务（双面机下一回合重新二选一）。
		u["box"] = BOX_AVAILABLE
		u["face"] = "front"
		return {"ok": true, "face": "front"}
	var face := assign_face_for(state, iid, box)
	if face == "":
		return {"ok": false, "error": "role_or_weather"}
	u["box"] = box
	u["face"] = face
	return {"ok": true, "face": face}


## Confirm a side's assignment. When both sides confirmed -> stage "superiority".
func confirm_assignment(side: String) -> Dictionary:
	if stage != STAGE_ASSIGN:
		return {"ok": false, "error": "not_assign_stage"}
	assigned[side] = true
	if bool(assigned.get("nato", false)) and bool(assigned.get("wp", false)):
		stage = STAGE_SUPERIORITY
	return {"ok": true, "all_done": stage == STAGE_SUPERIORITY}


# ---------------------------------------------------------------- 7.3d Air Superiority Level
func superiority_drm() -> int:
	return units_in("nato", BOX_SUPERIORITY).size() - units_in("wp", BOX_SUPERIORITY).size()


## NATO rolls 2d6 + DRM; the level is restricted to the printed track.
func resolve_superiority(state) -> Dictionary:
	if stage != STAGE_SUPERIORITY:
		return {"ok": false, "error": "not_superiority_stage"}
	var r1: int = state.roll_d6()
	var r2: int = state.roll_d6()
	var roll := r1 + r2
	var drm := superiority_drm()
	var modified := roll + drm
	var idx := int(rules.air_sup_index(modified))
	sup_idx = idx
	var lv := rules.air_sup_level(idx)
	last_superiority = {"dice": [r1, r2], "roll": roll, "drm": drm, "modified": modified,
		"idx": idx, "level": str(lv.get("level", "")),
		"nato_superiority": units_in("nato", BOX_SUPERIORITY).size(),
		"wp_superiority": units_in("wp", BOX_SUPERIORITY).size()}
	stage = STAGE_LOSSES
	return {"ok": true, "detail": last_superiority}


# ---------------------------------------------------------------- 7.3e Potential Loss Check
## Each side rolls 2d6 per air unit in its Superiority / Strike boxes; a roll
## LESS than that side's Potential Loss Value sends the unit to the Potential
## Loss Box. Afterwards every remaining Superiority-box unit goes to Available.
func potential_loss_check(state) -> Array:
	if stage != STAGE_LOSSES:
		return []
	var checks: Array = []
	for side in ["nato", "wp"]:
		var value := int(rules.potential_loss_value(sup_idx, side))
		for u in units:
			if str(u.get("side", "")) != side:
				continue
			var box := str(u.get("box", ""))
			if box != BOX_SUPERIORITY and box != BOX_STRIKE:
				continue
			var r1: int = state.roll_d6()
			var r2: int = state.roll_d6()
			var roll := r1 + r2
			var failed := roll < value
			checks.append({"iid": str(u.get("iid", "")), "side": side, "box": box,
				"dice": [r1, r2], "roll": roll, "value": value, "failed": failed})
			if failed:
				u["box"] = BOX_POTENTIAL
	for u in units:
		if str(u.get("box", "")) == BOX_SUPERIORITY:
			u["box"] = BOX_AVAILABLE
			u["face"] = "front"
	stage = STAGE_RESOLVE
	last_check = checks
	return checks


# ---------------------------------------------------------------- 7.3e Loss Resolution
## One die per unit in the Potential Loss Box: 1-2 Destroyed; 3 Recovery (roll
## one die: returns that many turns later; past the last War Turn = destroyed);
## 4-6 No Effect -> back to the Available Box.
func resolve_losses(state) -> Array:
	if stage != STAGE_RESOLVE:
		return []
	var out: Array = []
	for u in units:
		if str(u.get("box", "")) != BOX_POTENTIAL:
			continue
		out.append(_resolve_loss_one(state, u))
	stage = STAGE_DONE
	last_resolution = out
	return out


func _resolve_loss_one(state, u: Dictionary) -> Dictionary:
	var roll: int = state.roll_d6()
	var result := str(rules.air_loss_result(roll))
	var d := {"iid": str(u.get("iid", "")), "side": str(u.get("side", "")),
		"roll": roll, "result": result}
	if result == "destroyed":
		u["box"] = BOX_DESTROYED
		u["return_turn"] = 0
	elif result == "recovery":
		var delay: int = state.roll_d6()
		d["delay"] = delay
		var back_turn := turn + delay
		var cap := war_turn_cap()
		if cap > 0 and back_turn > cap:
			u["box"] = BOX_DESTROYED
			u["return_turn"] = 0
			d["result"] = "recovery_past_end"
			d["return_turn"] = back_turn
		else:
			u["box"] = BOX_RECOVERY
			u["return_turn"] = back_turn
			d["return_turn"] = back_turn
	else:
		u["box"] = BOX_AVAILABLE
		u["face"] = "front"
		u["return_turn"] = 0
	return d


## 1.2a: every scenario lasts exactly this many War Turns (data: turnStructure.war.warTurnsFixed).
func war_turn_cap() -> int:
	var ts = rules.profile_data.get("turnStructure", {})
	if ts is Dictionary:
		var war = ts.get("war", {})
		if war is Dictionary:
			return int(war.get("warTurnsFixed", 0))
	return 0


# ---------------------------------------------------------------- 7.4 Ground Strike
## Air units still in the side's Strike Box that may fly a Ground Strike.
func striker_ids(side: String) -> Array:
	return units_in(side, BOX_STRIKE)


func strike_active() -> bool:
	return not strike.is_empty()


## Begin a Ground Strike run for one Strike-box air unit (7.4 step 1).
func strike_start(state, iid: String) -> Dictionary:
	if stage != STAGE_DONE:
		return {"ok": false, "error": "air_war_not_done"}
	if not strike.is_empty():
		return {"ok": false, "error": "strike_in_progress"}
	var u := _find(iid)
	if u.is_empty():
		return {"ok": false, "error": "unknown_unit"}
	var side := str(state.active_side)
	if str(u.get("side", "")) != side:
		return {"ok": false, "error": "not_your_air_unit"}
	if str(u.get("box", "")) != BOX_STRIKE:
		return {"ok": false, "error": "not_in_strike_box"}
	var face := str(u.get("face", "front"))
	var info := face_info(state, iid, face)
	if str(info.get("role", "")) != BOX_STRIKE:
		return {"ok": false, "error": "not_strike_role"}
	if weather == "Soup" and not bool(info.get("all_weather", false)):
		return {"ok": false, "error": "soup_no_fly"}
	var x2 := bool(info.get("strike_x2", false))
	strike = {"iid": iid, "side": side, "run": 1, "hex": "", "visited": {},
		"can_continue": false, "await_second": false, "x2": x2, "last": []}
	return {"ok": true, "iid": iid, "run": 1, "x2": x2}


## Legal target hexes for the next strike step: any enemy-occupied hex for a
## fresh run, or fresh adjacent enemy hexes while a successful run continues.
func strike_targets(state) -> Array:
	if stage != STAGE_DONE:
		return []
	var side := str(strike.get("side", state.active_side)) if not strike.is_empty() \
		else str(state.active_side)
	if strike.is_empty() or str(strike.get("hex", "")) == "":
		return state.enemy_hex_set(side).keys()
	return strike_continue_hexes(state)


## 7.4 step 3 fresh-hex test for the current hex: adjacent, not yet used by this
## Strike, and holds at least one enemy unit. Does not look at `can_continue`
## (the caller decides whether continuing is still on the table).
func _fresh_adjacent_enemy_hexes(state) -> Array:
	var out: Array = []
	if strike.is_empty():
		return out
	var cur := str(strike.get("hex", ""))
	var side := str(strike.get("side", ""))
	var visited: Dictionary = strike.get("visited", {})
	var h: Dictionary = state.hexes.get(cur, {})
	for nb in h.get("nb", []):
		var nk := str(nb)
		if nk == "" or not state.hexes.has(nk) or visited.has(nk):
			continue
		if state.enemy_units_at(nk, side).is_empty():
			continue
		if not out.has(nk):
			out.append(nk)
	return out


func strike_continue_hexes(state) -> Array:
	if strike.is_empty() or not bool(strike.get("can_continue", false)):
		return []
	return _fresh_adjacent_enemy_hexes(state)


## Resolve one target hex (7.4 step 2): one die per enemy unit in the hex
## against the in-hex terrain's Air Strike Success Value (hexside ignored).
func strike_hex(state, hx: String) -> Dictionary:
	if strike.is_empty():
		return {"ok": false, "error": "no_active_strike"}
	if bool(strike.get("await_second", false)):
		return {"ok": false, "error": "await_second_strike"}
	var side := str(strike.get("side", ""))
	var cur := str(strike.get("hex", ""))
	if cur == "":
		if state.enemy_units_at(hx, side).is_empty():
			return {"ok": false, "error": "no_enemy_in_hex"}
	elif not strike_continue_hexes(state).has(hx):
		return {"ok": false, "error": "not_continue_target"}
	var enemies: Array = state.enemy_units_at(hx, side)
	if enemies.is_empty():
		return {"ok": false, "error": "no_enemy_in_hex"}
	var era: int = int(state.profile.era()) if state.profile != null else 0
	var need := int(rules.airstrike_success(era, state.terrain_names(hx)))
	if need <= 0:
		# No in-hex terrain carries a TEC Air Strike Success Value (e.g. Ocean):
		# never invent a hit value — refuse the target and leave the run untouched.
		return {"ok": false, "error": "no_airstrike_value"}
	# 7.4 表现层：按出击空军单位的真实型号播动画（型号取自单位印面名）。
	if state.has_signal("fx_event"):
		var d: Dictionary = state.unit_def(base_of(str(strike.get("iid", ""))))
		var model := str(d.get("name", ""))
		if model == "":
			model = state.unit_name(str(strike.get("iid", "")))
		state.fx_event.emit("air_strike", {"target": hx, "side": side,
			"model": model, "era": era})
	var results: Array = []
	var hits := 0
	for uid in enemies:
		var roll: int = state.roll_d6()
		var ok := roll >= need
		var rec := {"uid": str(uid), "name": state.unit_name(str(uid)), "roll": roll,
			"need": need, "success": ok}
		if ok:
			hits += 1
			state._step_loss_unit(str(uid))
			rec["alive"] = state.is_alive(str(uid))
			rec["effect"] = "step" if bool(rec.get("alive", false)) else "eliminated"
		results.append(rec)
	strike["hex"] = hx
	(strike["visited"] as Dictionary)[hx] = true
	# 7.4 step 4: the Strike continues only while a fresh adjacent enemy hex exists.
	# "Runs out of fresh hexes" ends the Strike exactly like a miss does (unit ->
	# Available; x2 run 1 -> await the second-strike decision).
	var fresh: Array = _fresh_adjacent_enemy_hexes(state) if hits > 0 else []
	strike["can_continue"] = not fresh.is_empty()
	strike["last"] = results
	if not bool(strike["can_continue"]):
		_end_run()
	var finished := strike.is_empty()
	return {"ok": true, "hex": hx, "need": need, "results": results, "hits": hits,
		"can_continue": (not finished) and bool(strike.get("can_continue", false)),
		"finished": finished, "await_second": bool(strike.get("await_second", false)),
		"continue_hexes": strike_continue_hexes(state)}


## 7.4a: x2 Unit's second strike. First re-roll Potential Loss with this
## turn's Air Superiority Level; failing it sends the unit to the Potential
## Loss Box and resolves its loss at once (no second run); passing starts a
## fresh Ground Strike run.
func strike_second(state) -> Dictionary:
	if strike.is_empty() or not bool(strike.get("await_second", false)):
		return {"ok": false, "error": "no_second_strike"}
	var iid := str(strike.get("iid", ""))
	var u := _find(iid)
	var side := str(strike.get("side", ""))
	var value := int(rules.potential_loss_value(sup_idx, side))
	var r1: int = state.roll_d6()
	var r2: int = state.roll_d6()
	var roll := r1 + r2
	if roll < value:
		u["box"] = BOX_POTENTIAL
		var loss := _resolve_loss_one(state, u)
		strike.clear()
		return {"ok": true, "passed": false, "dice": [r1, r2], "roll": roll,
			"value": value, "loss": loss, "finished": true}
	strike["run"] = 2
	strike["hex"] = ""
	strike["visited"] = {}
	strike["can_continue"] = false
	strike["await_second"] = false
	strike["last"] = []
	return {"ok": true, "passed": true, "dice": [r1, r2], "roll": roll, "value": value}


## Finish the active unit: decline the second strike / end the last run.
func strike_finish(state) -> Dictionary:
	if strike.is_empty():
		return {"ok": false, "error": "no_active_strike"}
	if bool(strike.get("await_second", false)):
		_to_available(str(strike.get("iid", "")))
		strike.clear()
		return {"ok": true, "finished": true, "await_second": false}
	_end_run()
	return {"ok": true, "finished": strike.is_empty(),
		"await_second": bool(strike.get("await_second", false))}


## 7.4 出击尚未开火（每次出击的第一步还没选目标格）时取消：飞机没起飞，
## 留在 Strike 盒，不触发 x2 的第二击确认；第二击（run 2）未开火就取消则按收尾回 Available。
func strike_cancel() -> Dictionary:
	if strike.is_empty():
		return {"ok": false, "error": "no_active_strike"}
	if str(strike.get("hex", "")) != "" or bool(strike.get("await_second", false)):
		return {"ok": false, "error": "already_struck"}
	var iid := str(strike.get("iid", ""))
	var run_no := int(strike.get("run", 1))
	strike.clear()
	if run_no >= 2:
		_to_available(iid)
	return {"ok": true, "finished": true}


## Called when a hex produced no hit (or the player stops the run).
func _end_run() -> void:
	if strike.is_empty():
		return
	strike["can_continue"] = false
	var run_no := int(strike.get("run", 1))
	if bool(strike.get("x2", false)) and run_no == 1:
		strike["await_second"] = true
		return
	_to_available(str(strike.get("iid", "")))
	strike.clear()


func _to_available(iid: String) -> void:
	var u := _find(iid)
	if not u.is_empty():
		u["box"] = BOX_AVAILABLE
		u["face"] = "front"
		u["return_turn"] = 0