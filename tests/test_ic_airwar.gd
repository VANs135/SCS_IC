extends SceneTree

## Iron Curtain Air War (7.3) + Ground Strike (7.4 / 7.4a) rule-engine acceptance.
## Dice are driven through a GameState subclass whose roll_d6() reads a scripted
## list, so every boundary (roll < value fails, roll == value passes, 3 =
## recovery + delay, x2 second-strike re-roll) is checked on the real state.
## 运行：godot --headless --path . --script res://tests/test_ic_airwar.gd

const WORK_ID := "iron-curtain"

var fails := 0


class DiceState extends GameState:
	var dice: Array = []
	var cursor := 0
	func roll_d6() -> int:
		undo_stack.clear()
		if not dice.is_empty():
			var v := int(dice[cursor % dice.size()])
			cursor += 1
			return v
		return super.roll_d6()


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	if cond:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label)


func _ok(label: String, r: Dictionary) -> void:
	check(label + " ok", bool(r.get("ok", false)), true)


func _err(label: String, r: Dictionary, code: String) -> void:
	check(label + " error", str(r.get("error", "")), code)


func _load(sid: String) -> DiceState:
	var gs := DiceState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _dice(gs: DiceState, arr: Array) -> void:
	gs.dice = arr
	gs.cursor = 0


## Start a fresh War Turn through the profile hook with a scripted weather roll
## (4..6 = Fair), returning the turn to the Air Assignment stage.
## 6.0 / 1.2a：1962+ 剧本也从 Run-Up 开局；7.3 空战只在战争回合生效，这里显式切 war。
func _fair_turn(gs: DiceState, turn_no: int = 1) -> void:
	_dice(gs, [5])
	gs.profile.mode = "war"
	gs.profile.war_turn = turn_no
	gs.profile.on_turn_begin(gs)


func _nb_list(gs: GameState, hx: String) -> Array:
	var out: Array = []
	for n in gs.hexes[hx].get("nb", []):
		if str(n) != "":
			out.append(str(n))
	return out


func _has_enemy_nb(gs: GameState, nbs: Array, side: String) -> bool:
	for n in nbs:
		if not gs.enemy_units_at(str(n), side).is_empty():
			return true
	return false


## [h1, h2, h3]: three empty single-terrain Open hexes with h2 next to h1 and
## h3 next to h2, and none of their neighbours holds an enemy before we place
## the targets (so the continuation list after each strike is exact).
func _open_chain(gs: GameState, side: String) -> Array:
	var open := {}
	for hx in gs.hexes:
		var t: Array = gs.terrain_names(str(hx))
		if t.size() == 1 and str(t[0]) == "Open" and gs.hex_units(str(hx)).is_empty():
			open[str(hx)] = true
	for h1 in open:
		var nbs1 := _nb_list(gs, str(h1))
		if _has_enemy_nb(gs, nbs1, side):
			continue
		for h2 in nbs1:
			if not open.has(h2):
				continue
			var nbs2 := _nb_list(gs, str(h2))
			if _has_enemy_nb(gs, nbs2, side):
				continue
			for h3 in nbs2:
				if h3 == h1 or not open.has(h3):
					continue
				if _has_enemy_nb(gs, _nb_list(gs, str(h3)), side):
					continue
				return [str(h1), str(h2), str(h3)]
	return []


func _ground(gs: GameState, side: String, steps: int) -> Array:
	var out: Array = []
	for uid in gs.unit_state:
		if not gs.is_alive(uid):
			continue
		if gs.unit_side(str(uid)) != side:
			continue
		if gs.unit_steps(str(uid)) != steps:
			continue
		out.append(str(uid))
	return out


func _teleport(gs: GameState, uid: String, hx: String) -> void:
	gs.unit_state[uid]["hex"] = hx


func _init() -> void:
	_test_tables()
	_test_assign()
	_test_superiority_losses()
	_test_destroys_and_no_effect()
	_test_recovery_past_end()
	_test_drm_and_superiority_cleanup()
	_test_ground_strike()
	_test_x2_second_strike()
	_test_runup_no_airwar()
	_test_unused_strike_returns_and_assign_guard()
	print("IC AIRWAR  fails=%d" % fails)
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------- tables
func _test_tables() -> void:
	var gs := _load("10.3")
	var p = gs.profile
	var r = p.rules
	# 7.3e Potential Loss Values per Air Superiority Level (WP Sup .. NATO Sup)
	check("PL L0 nato", r.potential_loss_value(0, "nato"), 10)
	check("PL L0 wp", r.potential_loss_value(0, "wp"), 5)
	check("PL L2 nato", r.potential_loss_value(2, "nato"), 7)
	check("PL L2 wp", r.potential_loss_value(2, "wp"), 7)
	check("PL L4 nato", r.potential_loss_value(4, "nato"), 5)
	check("PL L4 wp", r.potential_loss_value(4, "wp"), 10)
	# 3.2 Weather Track
	check("weather 1 soup", r.weather_for(1), "Soup")
	check("weather 2 soup", r.weather_for(2), "Soup")
	check("weather 3 fair", r.weather_for(3), "Fair")
	check("weather 6 fair", r.weather_for(6), "Fair")
	# 7.3e Loss Resolution Table
	check("loss 1 destroyed", r.air_loss_result(1), "destroyed")
	check("loss 2 destroyed", r.air_loss_result(2), "destroyed")
	check("loss 3 recovery", r.air_loss_result(3), "recovery")
	check("loss 4 no_effect", r.air_loss_result(4), "no_effect")
	check("loss 6 no_effect", r.air_loss_result(6), "no_effect")
	# 7.4 Air Strike Success Value (in-hex terrain only; 3.1b(c) hardest value)
	check("air 1962 open", r.airstrike_success(1962, ["Open"]), 4)
	check("air 1962 city", r.airstrike_success(1962, ["City"]), 5)
	check("air 1962 major city", r.airstrike_success(1962, ["Major City"]), 6)
	check("air 1962 city+open", r.airstrike_success(1962, ["City", "Open"]), 5)
	check("air 1962 forest+major", r.airstrike_success(1962, ["Forest", "Major City"]), 6)
	check("air 1945 open", r.airstrike_success(1945, ["Open"]), 5)
	check("air 1945 city", r.airstrike_success(1945, ["City"]), 6)
	check("air 1945 city+open", r.airstrike_success(1945, ["City", "Open"]), 6)
	# 1.2a exactly 10 War Turns
	check("war turn cap", p.airwar.war_turn_cap(), 10)
	# scenario air units start in Available, assignment stage open on turn 1
	check("air units 10.3", p.airwar.units.size(), 20)
	check("nato available", p.airwar.units_in("nato", "available").size(), 10)
	check("wp available", p.airwar.units_in("wp", "available").size(), 10)
	check("stage during the run-up", p.airwar.stage, "")
	_fair_turn(gs, 1)
	check("stage after the war turn begins", p.airwar.stage, "assign")
	check("turn after the war turn begins", p.airwar.turn, 1)
	check_true("weather state synced", p.weather_state == p.airwar.weather)
	check_true("weather is soup or fair", p.weather_state == "Soup" or p.weather_state == "Fair")
	check_true("snapshot carries airwar", p.capture_work_state().has("airwar"))


# ---------------------------------------------------------------- 7.3b assignment + 3.2 soup
func _test_assign() -> void:
	var gs := _load("10.3")
	var p = gs.profile
	var aw = p.airwar
	_fair_turn(gs, 1)
	check("fair turn weather", p.weather_state, "Fair")
	check("fair turn stage", aw.stage, "assign")
	# role mismatch: strike-only counter cannot go to Superiority
	var r: Dictionary = p.air_assign(gs, "IC6001#1", "superiority")
	_err("strike-only to superiority", r, "role_or_weather")
	check("failed assign leaves unit available", aw.unit_box("IC6001#1"), "available")
	# strike-only to Strike
	r = p.air_assign(gs, "IC6001#1", "strike")
	_ok("strike-only to strike", r)
	check("strike-only face", str(r.get("face", "")), "front")
	# 2.2a multi-role counter flips to the chosen role
	r = p.air_assign(gs, "IC5729#1", "superiority")
	_ok("multi-role to superiority", r)
	check("multi-role superiority face", str(r.get("face", "")), "front")
	r = p.air_assign(gs, "IC5729#1", "strike")
	_ok("multi-role to strike", r)
	check("multi-role strike face", str(r.get("face", "")), "back")
	check("multi-role box", aw.unit_box("IC5729#1"), "strike")
	check("multi-role face stored", aw.unit_face("IC5729#1"), "back")
	r = p.air_assign(gs, "IC5729#1", "available")
	_ok("back to available", r)
	check("multi-role back to available", aw.unit_box("IC5729#1"), "available")
	# 7.3b / 3.2: in Soup only "W" air units may be assigned
	aw.weather = "Soup"
	r = p.air_assign(gs, "IC6001#1", "available")
	_ok("soup return to available", r)
	_err("soup non-W to strike", p.air_assign(gs, "IC6001#1", "strike"), "role_or_weather")
	_ok("soup W strike", p.air_assign(gs, "IC5731#1", "strike"))
	_ok("soup W superiority", p.air_assign(gs, "IC5730#1", "superiority"))
	r = p.air_assign(gs, "IC5730#1", "available")
	_ok("soup leave available", r)
	aw.weather = "Fair"
	_err("unknown air unit", p.air_assign(gs, "NOPE#1", "strike"), "unknown_unit")
	# both sides confirm -> locked
	r = p.air_confirm("nato")
	_ok("nato confirm", r)
	check("nato confirm not all done", bool(r.get("all_done", true)), false)
	_err("nato locked", p.air_assign(gs, "IC6001#1", "strike"), "side_locked")
	r = p.air_assign(gs, "IC5553#1", "strike")
	_ok("wp still free before confirm", r)
	r = p.air_confirm("wp")
	_ok("wp confirm", r)
	check("wp confirm all done", bool(r.get("all_done", false)), true)
	check("stage after both confirm", aw.stage, "superiority")
	_err("assign after stage", p.air_assign(gs, "IC6001#1", "strike"), "not_assign_stage")
	_err("confirm after stage", p.air_confirm("nato"), "not_assign_stage")
	_err("strike before air war done", aw.strike_start(gs, "IC5731#1"), "air_war_not_done")


# ---------------------------------------------------------------- 7.3d + 7.3e full flow
func _test_superiority_losses() -> void:
	var gs := _load("10.3")
	var p = gs.profile
	var aw = p.airwar
	_fair_turn(gs, 1)
	_ok("assign W strike", p.air_assign(gs, "IC5731#1", "strike"))
	_ok("assign wp strike", p.air_assign(gs, "IC5553#1", "strike"))
	p.air_confirm("nato")
	p.air_confirm("wp")
	# 7.3d: 2d6=7, DRM 0 -> Entirely Contested (index 2)
	_dice(gs, [3, 4])
	var r: Dictionary = p.air_resolve_superiority(gs)
	_ok("superiority", r)
	var d: Dictionary = r.get("detail", {})
	check("superiority roll", int(d.get("roll", 0)), 7)
	check("superiority drm", int(d.get("drm", 0)), 0)
	check("superiority modified", int(d.get("modified", 0)), 7)
	check("superiority idx", int(d.get("idx", -1)), 2)
	check("superiority level", str(d.get("level", "")), "Entirely Contested")
	check("profile air_sup_idx synced", p.air_sup_idx, 2)
	check("dice used by superiority", gs.cursor, 2)
	check("stage after superiority", aw.stage, "losses")
	# 7.3e: value 7 for both sides. NATO rolls 7 (== value -> pass);
	# WP rolls 6 (< value -> Potential Loss Box).
	_dice(gs, [6, 1, 2, 4])
	var checks: Array = p.air_potential_loss_check(gs)
	check("potential checks", checks.size(), 2)
	check("check0 iid", str(checks[0].get("iid", "")), "IC5731#1")
	check("check0 roll", int(checks[0].get("roll", 0)), 7)
	check("check0 pass on equal", bool(checks[0].get("failed", true)), false)
	check("check1 iid", str(checks[1].get("iid", "")), "IC5553#1")
	check("check1 roll", int(checks[1].get("roll", 0)), 6)
	check("check1 fail below value", bool(checks[1].get("failed", false)), true)
	check("check1 value", int(checks[1].get("value", 0)), 7)
	check("passed strike stays", aw.unit_box("IC5731#1"), "strike")
	check("failed goes to potential", aw.unit_box("IC5553#1"), "potential")
	check("wp strike box emptied", aw.units_in("wp", "strike"), [])
	check("stage after check", aw.stage, "resolve")
	# 7.3e Loss Resolution: 3 Recovery -> one more die (2) -> returns turn 1+2
	_dice(gs, [3, 2])
	var out: Array = p.air_resolve_losses(gs)
	check("loss rows", out.size(), 1)
	check("loss iid", str(out[0].get("iid", "")), "IC5553#1")
	check("loss result", str(out[0].get("result", "")), "recovery")
	check("loss delay", int(out[0].get("delay", 0)), 2)
	check("loss return turn", int(out[0].get("return_turn", 0)), 3)
	check("recovery box", aw.unit_box("IC5553#1"), "recovery")
	check("stage after losses", aw.stage, "done")
	_err("superiority only once", p.air_resolve_superiority(gs), "not_superiority_stage")
	# turn 2: not yet back
	_fair_turn(gs, 2)
	check("turn 2 still recovering", aw.unit_box("IC5553#1"), "recovery")
	check("turn 2 airwar turn", aw.turn, 2)
	# turn 3: 7.3e returns in that turn's Air & Special Assets Reinforcement Phase
	_fair_turn(gs, 3)
	check("turn 3 back in available", aw.unit_box("IC5553#1"), "available")
	check("turn 3 airwar turn", aw.turn, 3)
	check("turn 3 stage assign", aw.stage, "assign")


# ---------------------------------------------------------------- destroyed / no effect / cleanup
func _test_destroys_and_no_effect() -> void:
	var gs := _load("10.3")
	var p = gs.profile
	var aw = p.airwar
	_fair_turn(gs, 1)
	_ok("assign sup", p.air_assign(gs, "IC5730#1", "superiority"))
	_ok("assign s1", p.air_assign(gs, "IC6001#1", "strike"))
	_ok("assign s2", p.air_assign(gs, "IC6015#1", "strike"))
	_ok("assign wp sup", p.air_assign(gs, "IC5551#1", "superiority"))
	p.air_confirm("nato")
	p.air_confirm("wp")
	# DRM = 1 - 1 = 0, 2d6 = 9 -> NATO Control (idx 3): NATO 6 / WP 8
	_dice(gs, [4, 5])
	var r: Dictionary = p.air_resolve_superiority(gs)
	_ok("superiority 9", r)
	check("idx 9-11", int(r.get("detail", {}).get("idx", -1)), 3)
	check("level nato control", str(r.get("detail", {}).get("level", "")), "NATO Control")
	_dice(gs, [1, 2, 3, 3, 1, 4, 4, 4])
	var checks: Array = p.air_potential_loss_check(gs)
	check("4 checks", checks.size(), 4)
	check("failed flags", [bool(checks[0].failed), bool(checks[1].failed),
		bool(checks[2].failed), bool(checks[3].failed)], [true, false, true, false])
	check("nato sup abandons to potential", aw.unit_box("IC5730#1"), "potential")
	check("equal to value passes (nato strike)", aw.unit_box("IC6001#1"), "strike")
	check("below value fails (nato strike)", aw.unit_box("IC6015#1"), "potential")
	check("wp superiority moves to available", aw.unit_box("IC5551#1"), "available")
	check("nato superiority box emptied", aw.units_in("nato", "superiority"), [])
	check("wp superiority box emptied", aw.units_in("wp", "superiority"), [])
	check("nato strike kept", aw.units_in("nato", "strike"), ["IC6001#1"])
	# Loss Resolution: IC5730#1 roll 1 -> Destroyed; IC6015#1 roll 4 -> No Effect
	_dice(gs, [1, 4])
	var out: Array = p.air_resolve_losses(gs)
	check("two loss rows", out.size(), 2)
	check("destroyed iid", str(out[0].get("iid", "")), "IC5730#1")
	check("destroyed result", str(out[0].get("result", "")), "destroyed")
	check("no effect iid", str(out[1].get("iid", "")), "IC6015#1")
	check("no effect result", str(out[1].get("result", "")), "no_effect")
	check("destroyed box", aw.unit_box("IC5730#1"), "destroyed")
	check("no effect box", aw.unit_box("IC6015#1"), "available")
	# snapshot / restore (undo + save/load through JSON)
	var snap: Dictionary = p.capture_work_state()
	check("snap airwar stage", str(snap.get("airwar", {}).get("stage", "")), "done")
	check("snap air_sup_idx", int(snap.get("air_sup_idx", -1)), 3)
	aw.stage = "assign"
	aw.weather = "Soup"
	aw._find("IC5730#1")["box"] = "available"
	p.air_sup_idx = 0
	p.weather_state = "Soup"
	p.restore_work_state(snap)
	check("restore stage", aw.stage, "done")
	check("restore box", aw.unit_box("IC5730#1"), "destroyed")
	check("restore strike box", aw.unit_box("IC6001#1"), "strike")
	check("restore air_sup_idx", p.air_sup_idx, 3)
	check("restore weather", p.weather_state, "Fair")
	check("restore airwar weather", aw.weather, "Fair")
	var snap2 = JSON.parse_string(JSON.stringify(snap))
	var gs2 := _load("10.3")
	gs2.profile.restore_work_state(snap2)
	check("json restore box", gs2.profile.airwar.unit_box("IC5730#1"), "destroyed")
	check("json restore stage", gs2.profile.airwar.stage, "done")
	check("json restore sup_idx", gs2.profile.air_sup_idx, 3)
	check("json restore last check", gs2.profile.airwar.last_check.size(), 4)


# ---------------------------------------------------------------- recovery past the last War Turn
func _test_recovery_past_end() -> void:
	var gs := _load("10.3")
	var p = gs.profile
	var aw = p.airwar
	aw.stage = "resolve"
	aw.turn = 10
	aw._find("IC5730#1")["box"] = "potential"
	_dice(gs, [3, 5])
	var out: Array = p.air_resolve_losses(gs)
	check("past end row", out.size(), 1)
	check("past end result", str(out[0].get("result", "")), "recovery_past_end")
	check("past end return turn", int(out[0].get("return_turn", 0)), 15)
	check("past end destroyed", aw.unit_box("IC5730#1"), "destroyed")
	# boundary: turn 9 + delay 1 = turn 10 is still inside the game
	var gs2 := _load("10.3")
	var p2 = gs2.profile
	var aw2 = p2.airwar
	aw2.stage = "resolve"
	aw2.turn = 9
	aw2._find("IC5730#1")["box"] = "potential"
	_dice(gs2, [3, 1])
	var out2: Array = p2.air_resolve_losses(gs2)
	check("boundary result", str(out2[0].get("result", "")), "recovery")
	check("boundary return turn", int(out2[0].get("return_turn", 0)), 10)
	check("boundary box", aw2.unit_box("IC5730#1"), "recovery")
	var back: Array = aw2.reinforce(10)
	check("boundary returns on turn 10", back, ["IC5730#1"])
	check("boundary available", aw2.unit_box("IC5730#1"), "available")
	check_true("reinforce unknown turn is no-op", aw2.reinforce(4).is_empty())


# ---------------------------------------------------------------- DRM counts Superiority only
func _test_drm_and_superiority_cleanup() -> void:
	var gs := _load("10.3")
	var p = gs.profile
	var aw = p.airwar
	_fair_turn(gs, 1)
	_ok("drm nato 1", p.air_assign(gs, "IC5730#1", "superiority"))
	_ok("drm nato 2", p.air_assign(gs, "IC6003#1", "superiority"))
	_ok("drm wp 1", p.air_assign(gs, "IC5551#1", "superiority"))
	_ok("drm strike not counted", p.air_assign(gs, "IC6001#1", "strike"))
	check("drm 2-1", aw.superiority_drm(), 1)
	p.air_confirm("nato")
	p.air_confirm("wp")
	_dice(gs, [5, 5])
	var r: Dictionary = p.air_resolve_superiority(gs)
	_ok("superiority drm", r)
	check("modified 10+1", int(r.get("detail", {}).get("modified", 0)), 11)
	check("idx 9-11", int(r.get("detail", {}).get("idx", -1)), 3)
	_dice(gs, [6, 6, 2, 4, 6, 6, 4, 4])
	var checks: Array = p.air_potential_loss_check(gs)
	check("drm checks include strike box", checks.size(), 4)
	check("drm all passed", [bool(checks[0].failed), bool(checks[1].failed),
		bool(checks[2].failed), bool(checks[3].failed)], [false, false, false, false])
	check("superiority box cleared", aw.units_in("nato", "superiority"), [])
	check("wp superiority cleared", aw.units_in("wp", "superiority"), [])
	check("wp sup unit available", aw.unit_box("IC5551#1"), "available")
	check("strike untouched", aw.unit_box("IC6001#1"), "strike")
	_dice(gs, [])
	check("no losses pending", p.air_resolve_losses(gs), [])
	check("done", aw.stage, "done")


# ---------------------------------------------------------------- 7.4 ground strike (1962 TEC, Open = 4)
func _test_ground_strike() -> void:
	var gs := _load("10.3")
	var p = gs.profile
	var aw = p.airwar
	_fair_turn(gs, 1)
	_ok("gs s1", p.air_assign(gs, "IC5731#1", "strike"))
	_ok("gs s2", p.air_assign(gs, "IC6001#1", "strike"))
	_ok("gs s3", p.air_assign(gs, "IC6015#1", "strike"))
	p.air_confirm("nato")
	p.air_confirm("wp")
	# 2d6 = 12, DRM 0 -> NATO Superiority (idx 4): NATO 5 / WP 10
	_dice(gs, [6, 6])
	var r: Dictionary = p.air_resolve_superiority(gs)
	_ok("gs superiority", r)
	check("gs idx 4", int(r.get("detail", {}).get("idx", -1)), 4)
	_dice(gs, [6, 6, 1, 4, 2, 3])
	var checks: Array = p.air_potential_loss_check(gs)
	check("gs 3 checks", checks.size(), 3)
	check("gs strikes survive", aw.units_in("nato", "strike"),
		["IC5731#1", "IC6001#1", "IC6015#1"])
	_dice(gs, [])
	check("gs no losses", p.air_resolve_losses(gs), [])
	check("gs stage done", aw.stage, "done")
	gs.active_side = "nato"
	# targets: WP 2-step units w1..w5 + a WP 1-step unit
	var wp2 := _ground(gs, "wp", 2)
	var wp1 := _ground(gs, "wp", 1)
	check_true("10.3 has wp 2-step units", wp2.size() >= 6)
	check_true("10.3 has wp 1-step units", wp1.size() >= 1)
	var chain := _open_chain(gs, "nato")
	check_true("open chain found", chain.size() == 3)
	if chain.size() != 3 or wp2.size() < 6 or wp1.is_empty():
		return
	var ocean := ""
	for hk in gs.hexes:
		var ot: Array = gs.terrain_names(str(hk))
		if ot.size() == 1 and str(ot[0]) == "Ocean":
			ocean = str(hk)
			break
	check_true("ocean hex exists", ocean != "")
	var h1 := str(chain[0])
	var h2 := str(chain[1])
	var h3 := str(chain[2])
	var w1 := str(wp2[0])
	var w2 := str(wp2[1])
	var w3 := str(wp2[2])
	var w4 := str(wp2[3])
	var w5 := str(wp2[4])
	var w_o := str(wp2[5])
	var w1s := str(wp1[0])
	_teleport(gs, w1, h1)
	_teleport(gs, w4, h1)
	_teleport(gs, w2, h2)
	_teleport(gs, w1s, h2)
	_teleport(gs, w3, h3)
	# --- Case A: hit two units in one hex, refused repeat, then miss ends the run
	r = aw.strike_start(gs, "IC5731#1")
	_ok("A start", r)
	check("A x2 false", bool(r.get("x2", true)), false)
	check_true("A strike active", aw.strike_active())
	var targets: Array = aw.strike_targets(gs)
	check_true("A targets include h1", targets.has(h1))
	check("A targets = all enemy hexes", targets.size(), gs.enemy_hex_set("nato").size())
	_dice(gs, [5, 5])
	r = aw.strike_hex(gs, h1)
	_ok("A strike h1", r)
	check("A need open 1962", int(r.get("need", 0)), 4)
	check("A hits", int(r.get("hits", 0)), 2)
	check("A roll rows", (r.get("results", []) as Array).size(), 2)
	check_true("A both success", bool(r.results[0].get("success", false))
		and bool(r.results[1].get("success", false)))
	check("A can continue", bool(r.get("can_continue", false)), true)
	check("A continue hexes", r.get("continue_hexes", []), [h2])
	check("A w1 step loss", gs.is_step_lost(w1), true)
	check("A w4 step loss", gs.is_step_lost(w4), true)
	check_true("A w1 survives first hit", gs.is_alive(w1))
	check("A striker still in strike box", aw.unit_box("IC5731#1"), "strike")
	_err("A repeat hex", aw.strike_hex(gs, h1), "not_continue_target")
	_err("A non adjacent hex", aw.strike_hex(gs, h3), "not_continue_target")
	_dice(gs, [3, 3])
	r = aw.strike_hex(gs, h2)
	_ok("A strike h2 miss", r)
	check("A miss hits", int(r.get("hits", 0)), 0)
	check("A miss finished", bool(r.get("finished", false)), true)
	check("A miss no continue", bool(r.get("can_continue", true)), false)
	check("A miss no continue hexes", r.get("continue_hexes", []), [])
	check("A striker available", aw.unit_box("IC5731#1"), "available")
	check_true("A strike cleared", not aw.strike_active())
	check("A w2 untouched", gs.is_step_lost(w2), false)
	check("A w1s untouched", gs.is_alive(w1s), true)
	# --- Case B: elimination, visited-hex exclusion, stop after success
	_teleport(gs, w5, h1)
	_ok("B start", aw.strike_start(gs, "IC6001#1"))
	_dice(gs, [6, 4, 6])
	r = aw.strike_hex(gs, h1)
	_ok("B strike h1", r)
	check("B hits", int(r.get("hits", 0)), 3)
	check("B w1 eliminated", gs.is_alive(w1), false)
	check("B w4 eliminated", gs.is_alive(w4), false)
	check_true("B w5 alive", gs.is_alive(w5))
	check("B w5 step loss", gs.is_step_lost(w5), true)
	check("B continue hexes", r.get("continue_hexes", []), [h2])
	_dice(gs, [5, 5])
	r = aw.strike_hex(gs, h2)
	_ok("B strike h2", r)
	check("B h2 hits", int(r.get("hits", 0)), 2)
	check("B w1s eliminated", gs.is_alive(w1s), false)
	check("B w2 step loss", gs.is_step_lost(w2), true)
	var cont: Array = r.get("continue_hexes", [])
	check("B only fresh h3", cont, [h3])
	check_true("B visited h1 excluded even with enemy", not cont.has(h1))
	_dice(gs, [5])
	r = aw.strike_hex(gs, h3)
	_ok("B strike h3", r)
	check("B h3 hits", int(r.get("hits", 0)), 1)
	check("B w3 step loss", gs.is_step_lost(w3), true)
	check("B no fresh hexes", r.get("continue_hexes", []), [])
	check("B no fresh hexes → can_continue false (7.4 step 4)", bool(r.get("can_continue", true)), false)
	check("B auto finished", bool(r.get("finished", false)), true)
	check_true("B strike cleared", not aw.strike_active())
	check("B auto back to available", aw.unit_box("IC6001#1"), "available")
	# --- Case C: guards
	aw.weather = "Soup"
	_err("C soup non-W cannot fly", aw.strike_start(gs, "IC6015#1"), "soup_no_fly")
	aw.weather = "Fair"
	gs.active_side = "wp"
	_err("C not your air unit", aw.strike_start(gs, "IC6015#1"), "not_your_air_unit")
	gs.active_side = "nato"
	_err("C not in strike box", aw.strike_start(gs, "IC5731#1"), "not_in_strike_box")
	_err("C unknown unit", aw.strike_start(gs, "NOPE#1"), "unknown_unit")
	_ok("C start", aw.strike_start(gs, "IC6015#1"))
	_err("C one strike at a time", aw.strike_start(gs, "IC6015#1"), "strike_in_progress")
	# a hex with no TEC Air Strike Success Value (Ocean) is refused, no die, no state change
	_teleport(gs, w_o, ocean)
	_dice(gs, [6])
	r = aw.strike_hex(gs, ocean)
	_err("C ocean no airstrike value", r, "no_airstrike_value")
	check("C ocean consumes no die", gs.cursor, 0)
	check("C ocean unit untouched", gs.is_step_lost(w_o), false)
	check("C ocean run still fresh", str(aw.strike.get("hex", "x")), "")
	r = aw.strike_finish(gs)
	_ok("C finish", r)
	check("C finished", bool(r.get("finished", false)), true)
	check("C back to available", aw.unit_box("IC6015#1"), "available")
	_err("C hex with no strike", aw.strike_hex(gs, h1), "no_active_strike")
	_err("C second with no strike", aw.strike_second(gs), "no_second_strike")


# ---------------------------------------------------------------- 7.4a x2 second strike (10.7, WP)
func _prep_107() -> DiceState:
	var gs := _load("10.7")
	var p = gs.profile
	_fair_turn(gs, 1)
	_ok("x2 assign", p.air_assign(gs, "IC5562#1", "strike"))
	check("x2 face front", p.airwar.unit_face("IC5562#1"), "front")
	p.air_confirm("nato")
	p.air_confirm("wp")
	_dice(gs, [6, 6])
	p.air_resolve_superiority(gs)
	_dice(gs, [6, 6])
	p.air_potential_loss_check(gs)
	_dice(gs, [])
	p.air_resolve_losses(gs)
	check("x2 stage done", p.airwar.stage, "done")
	check("x2 striker in box", p.airwar.units_in("wp", "strike"), ["IC5562#1"])
	return gs


func _test_x2_second_strike() -> void:
	var gs := _prep_107()
	var aw = gs.profile.airwar
	check("10.7 active side wp", gs.active_side, "wp")
	var chain := _open_chain(gs, "wp")
	check_true("x2 open chain found", chain.size() == 3)
	var nato2 := _ground(gs, "nato", 2)
	check_true("10.7 has nato 2-step units", nato2.size() >= 1)
	if chain.size() != 3 or nato2.is_empty():
		return
	var h1 := str(chain[0])
	var n1 := str(nato2[0])
	_teleport(gs, n1, h1)
	# --- Case 1: first run misses -> second-strike attempt fails Potential Loss
	var r: Dictionary = aw.strike_start(gs, "IC5562#1")
	_ok("x1 start", r)
	check("x1 is x2", bool(r.get("x2", false)), true)
	check("x1 run 1", int(r.get("run", 0)), 1)
	_dice(gs, [3])
	r = aw.strike_hex(gs, h1)
	_ok("x1 miss h1", r)
	check("x1 miss hits", int(r.get("hits", 0)), 0)
	check("x1 awaits second strike", bool(r.get("await_second", false)), true)
	check("x1 not finished yet", bool(r.get("finished", true)), false)
	check("x1 still in strike box", aw.unit_box("IC5562#1"), "strike")
	_err("x1 no hex while awaiting second", aw.strike_hex(gs, h1), "await_second_strike")
	# 2d6 = 5 < WP Potential Loss Value 10 -> Potential Loss Box + immediate Loss roll (2 = Destroyed)
	_dice(gs, [2, 3, 2])
	r = aw.strike_second(gs)
	_ok("x1 second strike roll", r)
	check("x1 failed roll", bool(r.get("passed", true)), false)
	check("x1 roll total", int(r.get("roll", 0)), 5)
	check("x1 value", int(r.get("value", 0)), 10)
	check("x1 loss destroyed", str(r.get("loss", {}).get("result", "")), "destroyed")
	check("x1 finished", bool(r.get("finished", false)), true)
	check("x1 unit destroyed", aw.unit_box("IC5562#1"), "destroyed")
	check_true("x1 strike cleared", not aw.strike_active())
	# --- Case 2: first run hits and has no fresh hex → auto await second → passes → fresh run → available
	var gs2 := _prep_107()
	var p2 = gs2.profile
	var aw2 = p2.airwar
	var chain2 := _open_chain(gs2, "wp")
	if chain2.size() != 3:
		check_true("x2 chain 2", false)
		return
	var g1 := str(chain2[0])
	var n2 := str(_ground(gs2, "nato", 2)[0])
	_teleport(gs2, n2, g1)
	_ok("x2 start", aw2.strike_start(gs2, "IC5562#1"))
	_dice(gs2, [5])
	r = aw2.strike_hex(gs2, g1)
	_ok("x2 first run hit", r)
	check("x2 first run hits", int(r.get("hits", 0)), 1)
	check("x2 n2 step loss", gs2.is_step_lost(n2), true)
	check_true("x2 n2 alive", gs2.is_alive(n2))
	# 7.4 step 4: no fresh adjacent enemy hex → the run ends by itself and the x2
	# unit asks whether to take the second strike (7.4a).
	check("x2 first run no fresh hex", r.get("continue_hexes", []), [])
	check("x2 first run no continue", bool(r.get("can_continue", true)), false)
	check("x2 run 1 awaits second", bool(r.get("await_second", false)), true)
	check("x2 still strike box", aw2.unit_box("IC5562#1"), "strike")
	# 2d6 = 11 >= 10 -> passes; second run starts from scratch (may hit h1 again)
	_dice(gs2, [5, 6])
	r = aw2.strike_second(gs2)
	_ok("x2 second strike roll", r)
	check("x2 passed", bool(r.get("passed", false)), true)
	check("x2 run 2", int(aw2.strike.get("run", 0)), 2)
	check("x2 awaiting cleared", bool(aw2.strike.get("await_second", true)), false)
	var targets: Array = aw2.strike_targets(gs2)
	check_true("x2 fresh targets include h1 again", targets.has(g1))
	_dice(gs2, [6])
	r = aw2.strike_hex(gs2, g1)
	_ok("x2 second run hit", r)
	check("x2 second run hits", int(r.get("hits", 0)), 1)
	check("x2 n2 eliminated", gs2.is_alive(n2), false)
	# second run also has no fresh hex → runs out and the x2 unit is THEN finished (7.4a).
	check("x2 second run auto finished", bool(r.get("finished", false)), true)
	check("x2 no await", bool(r.get("await_second", true)), false)
	check("x2 available after second run", aw2.unit_box("IC5562#1"), "available")
	check_true("x2 strike cleared", not aw2.strike_active())


# ---------------------------------------------------------------- Run-Up turns run no Air War
func _test_runup_no_airwar() -> void:
	var gs := _load("10.1")
	var p = gs.profile
	check("10.1 mode runup", p.mode, "runup")
	check("10.1 air units", p.airwar.units.size(), 18)
	check("10.1 stage untouched", p.airwar.stage, "")
	check("10.1 turn untouched", p.airwar.turn, 0)
	_dice(gs, [1])
	p.war_turn = 4
	p.on_turn_begin(gs)
	check("10.1 on_turn_begin no-op", p.airwar.stage, "")
	check("10.1 airwar turn still 0", p.airwar.turn, 0)
	check("10.1 weather state untouched", p.weather_state, "Fair")


## 7.4 / 7.3b：Ground Strikes 阶段结束时未出击的 Strike Box 飞机必须回 Available；
## 新 War Turn 开场兜底清掉滞留任务盒；Recovery/Destroyed 盒不可再指派。
func _test_unused_strike_returns_and_assign_guard() -> void:
	var gs := _prep_107()
	var p = gs.profile
	var aw = p.airwar
	check("unused striker starts in Strike Box", aw.unit_box("IC5562#1"), "strike")
	p.on_phase_begin(gs, "wp", "movement")
	check("7.4 unused striker returns Available when Ground Strikes ends",
		aw.unit_box("IC5562#1"), "available")
	# 次回合开场兜底：即使旧状态里还留在 Strike Box，也必须回 Available 才能重新指派。
	var lu: Dictionary = aw._find("IC5562#1")
	lu["box"] = aw.BOX_STRIKE
	aw.begin_turn(2)
	check("7.3b lingering Strike Box unit cleared at new War Turn",
		aw.unit_box("IC5562#1"), "available")
	# 只有 Available（或本回合已指派任务盒）能重新指派；Recovery 盒必须拒绝。
	lu["box"] = aw.BOX_RECOVERY
	check("7.3b recovery aircraft not offered for assignment",
		aw.can_assign(gs, "IC5562#1", "strike"), false)
	var r: Dictionary = p.air_assign(gs, "IC5562#1", "strike")
	check("7.3b recovery aircraft cannot be assigned",
		str(r.get("error", "")), "not_available")