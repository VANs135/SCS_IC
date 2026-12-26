extends SceneTree

## Iron Curtain 勘误 S3 alternateSetup acceptance (10.5 / 10.6 optional setup):
## - 默认关：正式初设原样（27.28 的 IC5722 在，IC5660 不在）；
## - 开：把 IC5660 4-4-8 放到 27.28，与正式初设并存（不替换 IC5722）；
## - 关：移除 IC5660，IC5722 留在原位；
## - 开局行动后锁定（撤回点/单位动作/进入战争回合），不可再改；
## - work_state 快照保存开关状态；无备选初设的剧本不可用。
## 运行：godot --headless --path . --script res://tests/test_ic_alt_setup.gd

const WORK_ID := "iron-curtain"

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _load(sid: String) -> GameState:
	var gs := GameState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _test_105_and_106() -> void:
	for sid in ["10.5", "10.6"]:
		var gs := _load(sid)
		var p = gs.profile
		check_true(sid + " alt setup available", bool(p.alternate_setup_available()))
		check(sid + " alt entries", p.alternate_setup_entries().size(), 1)
		check_true(sid + " summary names IC5660 at 27.28",
			str(p.alternate_setup_summary(gs)).contains("27.28")
			and str(p.alternate_setup_summary(gs)).contains("US 3/4 Mech Bde (1)")
			and str(p.alternate_setup_summary(gs)).contains("4-4-8"))
		check_true(sid + " note non-empty", str(p.alternate_setup_note()) != "")
		# 默认关：正式初设 27.28 的 IC5722 在，备选 IC5660 不在
		check(sid + " alt starts off", p.alternate_setup_enabled, false)
		check(sid + " IC5722 stays at 27.28", gs.hex_units("27.28").has("IC5722"), true)
		check(sid + " IC5660 absent at start", gs.unit_state.has("IC5660"), false)
		var n0: int = gs.unit_state.size()
		check(sid + " unlocked before play", p.alternate_setup_locked(gs), false)
		# 开：加入 IC5660，不替换 IC5722
		var r: Dictionary = p.set_alternate_setup(gs, true)
		check_true(sid + " toggle on ok", bool(r.get("ok", false)))
		check(sid + " toggle on changed 1", int(r.get("changed", 0)), 1)
		check(sid + " alt enabled", p.alternate_setup_enabled, true)
		check(sid + " IC5660 on map", gs.unit_state.has("IC5660"), true)
		check(sid + " IC5660 at 27.28", str(gs.unit_state["IC5660"].get("hex", "")), "27.28")
		check(sid + " IC5660 side nato", gs.unit_side("IC5660"), "nato")
		check(sid + " formal IC5722 kept", gs.hex_units("27.28").has("IC5722"), true)
		check(sid + " unit_state grows by 1", gs.unit_state.size(), n0 + 1)
		check(sid + " capture work_state keeps alt flag", bool(p.capture_work_state().get("alternate_setup_enabled", false)), true)
		# 关：移除 IC5660，IC5722 仍在
		var r2: Dictionary = p.set_alternate_setup(gs, false)
		check_true(sid + " toggle off ok", bool(r2.get("ok", false)))
		check(sid + " alt disabled", p.alternate_setup_enabled, false)
		check(sid + " IC5660 removed", gs.unit_state.has("IC5660"), false)
		check(sid + " formal IC5722 still at 27.28", gs.hex_units("27.28").has("IC5722"), true)
		check(sid + " unit_state back to original size", gs.unit_state.size(), n0)
		# 再开 → 锁：有撤回点后不可再改
		_ok(sid + " toggle on again", p.set_alternate_setup(gs, true))
		gs.push_undo("占位动作")
		check(sid + " locked after undo point", p.alternate_setup_locked(gs), true)
		var r3: Dictionary = p.set_alternate_setup(gs, false)
		check_true(sid + " locked toggle refused", not bool(r3.get("ok", false)))
		check(sid + " locked keeps alt on", p.alternate_setup_enabled, true)
		check(sid + " locked keeps IC5660", gs.unit_state.has("IC5660"), true)
		# 撤回后回到开局前：解锁，可再关掉
		gs.undo()
		check(sid + " undo restores alt flag", p.alternate_setup_enabled, true)
		check(sid + " undo restores IC5660", gs.unit_state.has("IC5660"), true)
		check(sid + " unlocked after undo to pre-game", p.alternate_setup_locked(gs), false)
		var r4: Dictionary = p.set_alternate_setup(gs, false)
		check_true(sid + " toggle off after undo ok", bool(r4.get("ok", false)))
		check(sid + " alt off after undo", p.alternate_setup_enabled, false)


func _ok(label: String, r: Dictionary) -> void:
	check(label, bool(r.get("ok", false)), true)


func _test_other_scenarios_and_lock() -> void:
	for sid in ["10.1", "10.2", "10.3", "10.4", "10.7", "10.8"]:
		var gs := _load(sid)
		var p = gs.profile
		check(sid + " no alternate setup", p.alternate_setup_available(), false)
		var r: Dictionary = p.set_alternate_setup(gs, true)
		check_true(sid + " toggle refused", not bool(r.get("ok", false)))
	# 单位一旦动过 / 进入战争回合 → 锁定
	var g2 := _load("10.5")
	var p2 = g2.profile
	for uid in g2.unit_state:
		if g2.unit_side(str(uid)) == "nato":
			g2.unit_state[str(uid)]["moved"] = true
			break
	check("locked after a unit moved", p2.alternate_setup_locked(g2), true)
	var g3 := _load("10.5")
	g3.profile.mode = "war"
	check("locked in war mode", g3.profile.alternate_setup_locked(g3), true)
	# 新局同一 profile（重新 load_work）开关归零
	var g4 := _load("10.5")
	_ok("on before reload", g4.profile.set_alternate_setup(g4, true))
	check("precondition alt on", g4.profile.alternate_setup_enabled, true)
	var good: bool = g4.load_work(WORK_ID, "10.5")
	check_true("reload ok", good)
	check("reload resets alt flag", g4.profile.alternate_setup_enabled, false)
	check("reload drops IC5660", g4.unit_state.has("IC5660"), false)


## 勘误 S3 的单位（IC5660）本来是 1983 OOA 战争第 4 回合 4 US Inf Div 的增援；
## 备选初设把它提前放到 27.28 后，该批不能再把它当待入场算子列出/入场/覆盖盘面。
func _test_scheduled_reinforcement_skips_alt_unit() -> void:
	for sid in ["10.5", "10.6"]:
		var gs := _load(sid)
		var p = gs.profile
		_ok(sid + " alt on for arrival check", p.set_alternate_setup(gs, true))
		gs.profile.mode = "war"
		gs.profile.war_turn = 4
		gs.turn = 12
		gs.active_side = "nato"
		gs.phase = GameState.Phase.REINFORCEMENT
		gs._prepare_reinforcements()
		var idx := -1
		for g in gs.reinforcement_groups_for("nato"):
			if str(g.get("formation", "")) == "4 US Inf Div":
				idx = int(g.get("index", -1))
				check(sid + " 4 US Inf Div pending count excludes IC5660", int(g.get("count", 0)), 3)
		check_true(sid + " 4 US Inf Div group found", idx >= 0)
		if idx >= 0:
			var others := ["IC5658", "IC5659", "IC5664"]
			var hexes: Array = gs.reinforcement_place_hexes(idx, others)
			check_true(sid + " 4 US Inf Div has entry hex for the other 3", not hexes.is_empty())
			if not hexes.is_empty():
				var hx := str(hexes[0])
				var chk: Dictionary = gs.can_place_reinforcement(idx, hx, "IC5660")
				check_true(sid + " can_place_reinforcement rejects IC5660 already on map",
					not bool(chk.get("ok", true)))
				check_true(sid + " rejection says already on map",
					str(chk.get("reason", "")).contains("已在图上"))
				gs.unit_state["IC5660"]["dg"] = true
				var r: Dictionary = gs.place_reinforcement_units(idx, hx, others)
				check_true(sid + " other 3 members place ok", bool(r.get("ok", false)))
				check(sid + " placed 3 remaining", int(r.get("placed", 0)), 3)
				check(sid + " IC5660 stays at 27.28",
					str(gs.unit_state.get("IC5660", {}).get("hex", "")), "27.28")
				check(sid + " IC5660 dg untouched",
					bool(gs.unit_state.get("IC5660", {}).get("dg", false)), true)
				check(sid + " IC5660 not duplicated at entry hex",
					gs.hex_units(hx).has("IC5660"), false)
				var done_c := -1
				for g in gs.reinforcement_groups_for("nato"):
					if int(g.get("index", -1)) == idx:
						done_c = int(g.get("count", -1))
				check(sid + " batch done after placing 3, count 0", done_c, 0)
		# 自动入场路径同样只落 3 枚，不覆盖 27.28 的 IC5660
		var gs2 := _load(sid)
		_ok(sid + " alt on for auto arrival", gs2.profile.set_alternate_setup(gs2, true))
		gs2.profile.mode = "war"
		gs2.turn = 12
		gs2._prepare_reinforcements()
		var idx2 := -1
		for i in range(gs2.due_reinforcements.size()):
			for u in gs2.due_reinforcements[i].get("units", []):
				if str(u.get("unitId", "")) == "IC5660":
					idx2 = i
					break
			if idx2 >= 0:
				break
		check_true(sid + " auto batch found", idx2 >= 0)
		if idx2 >= 0:
			var r2: Dictionary = gs2._place_batch(gs2.due_reinforcements[idx2], "nato")
			check(sid + " auto arrival places only 3", int(r2.get("placed", 0)), 3)
			check(sid + " IC5660 stays at 27.28 after auto arrival",
				str(gs2.unit_state.get("IC5660", {}).get("hex", "")), "27.28")
	# 关闭备选初设的局：该批照旧 4 枚，IC5660 不在开局盘面
	var g0 := _load("10.5")
	g0.profile.mode = "war"
	g0.turn = 12
	g0._prepare_reinforcements()
	var count0 := -1
	for g in g0.reinforcement_groups_for("nato"):
		if str(g.get("formation", "")) == "4 US Inf Div":
			count0 = int(g.get("count", 0))
	check("alt off: 4 US Inf Div keeps all 4 units", count0, 4)
	check("alt off: IC5660 absent before arrival", g0.unit_state.has("IC5660"), false)


func _init() -> void:
	_test_105_and_106()
	_test_other_scenarios_and_lock()
	_test_scheduled_reinforcement_skips_alt_unit()
	print("IC ALT SETUP  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)