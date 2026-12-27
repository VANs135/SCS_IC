extends SceneTree

## Iron Curtain 5.3b 逐格手动选格增援窗 acceptance（批次 5 收尾 · 增援窗）：
##  - profile.reinforcement_window() = true：增援阶段有批次就停在增援窗，不再当场自动落子；
##  - Run-Up 接手先停在增援阶段；「确认」/「结束阶段」只结算增援段、停在移动阶段开头；
##  - 逐格手动：选中一枚给它的 5.3b 入场池 → 落子 → 回手换格；9.1 钉死的单格只能落那格；
##  - 增援窗不列 6.2b 压住的战争批（Run-Up 里回合号提前也不会漏出来，也不会被自动落子）；
##  - 撤回回到增援阶段时增援窗重新打开；
##  - 战争回合末段：确认后阶段仍是增援（等结束阶段换手）；点结束阶段按全部入场收尾并换手；
##  - refresh_reinforcement_window：阶段钩子里追加的批并进窗里（2.3b 转普通增援不绕开窗）；
##  - SimpleAI 在增援窗里放完自己确认。
## 运行：godot --headless --path . --script tests/test_ic_reinf_window.gd

const WORK_ID := "iron-curtain"
const ENTRY_AREAS := ["A", "B", "C", "D"]

var fails := 0
var passes := 0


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
	if str(got) == str(want):
		passes += 1
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _load(sid: String, dice: Array = []) -> DiceState:
	var gs := DiceState.new()
	gs.dice = dice.duplicate()
	gs.set_seed(20261226)
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _area_of(gs: GameState, hx: String) -> String:
	for letter in ENTRY_AREAS:
		if gs.entry_area_hexes(letter).has(hx):
			return letter
	return ""


## 地图库 live 的 Port 格数（只数可入格；印面在改，测试不写死数字）。
func _port_total(gs: GameState) -> int:
	var n := 0
	for k in gs.hexes:
		var h: Dictionary = gs.hexes[k]
		if int(h.get("port", 0) or 0) == 1 and bool(h.get("playable", true)):
			n += 1
	return n


func _group_idx(groups: Array, formation: String) -> int:
	for g in groups:
		if str(g.get("formation", "")) == formation:
			return int(g.get("index", -1))
	return -1


## 战争回合里的 10.3：只留战争批，直接摆到「战争回合 N · nato 的增援阶段」。
func _war_reinforcement(sid: String, war_turn: int, state_turn: int, side: String) -> DiceState:
	var gs := _load(sid)
	gs.due_reinforcements = gs.due_reinforcements.filter(
		func(b): return str(b.get("period", "")) == "war")
	gs.profile.mode = "war"
	gs.profile.war_turn = war_turn
	gs.turn = state_turn
	gs.active_side = side
	gs.phase = GameState.Phase.REINFORCEMENT
	gs.begin_phase()
	return gs


# ---------------------------------------------------------------- 增援阶段停在窗里
func _test_window_opens_instead_of_auto() -> void:
	var a := _load("10.3")
	check("10.3 opens in Run-Up", str(a.profile.mode), "runup")
	check("10.3 first side is wp", str(a.active_side), "wp")
	check("run-up starts in the reinforcement phase", a.phase_key(), "reinforcement")
	check_true("IC asks for the 5.3b entry window", a.profile.reinforcement_window())
	check_true("state needs the window", a.reinforcement_needs_window())
	check_true("reinforcement phase holds for the window", a.reinforcement_hold_pending)
	check("window lists wp's 1 run-up batch", a.reinforcement_choices.size(), 1)
	var c: Dictionary = a.reinforcement_choices[0] if not a.reinforcement_choices.is_empty() else {}
	check("wp batch is 2 units", int(c.get("count", 0)), 2)
	check("wp batch entry area D", c.get("areas", []), ["D"])
	check_true("wp batch is not shiftable (no 3.3)", not bool(c.get("shiftable", true)))
	check("nothing auto-placed while the window is open", a.unit_state.has("IC5434"), false)
	# 同一回合另一方的批已排在队里，但不是当前方的窗口
	var ng: Array = a.reinforcement_groups_for("nato")
	check("nato has 2 run-up batches queued", ng.size(), 2)
	if ng.size() == 2:
		check("nato batch counts (1 + 3)", [int(ng[0].get("count", 0)), int(ng[1].get("count", 0))], [1, 3])
	check("reinforcement_choices mirrors groups for the active side",
		a.reinforcement_choices.size(), a.reinforcement_groups_for("wp").size())


# ---------------------------------------------------------------- 逐格手动选格 / 回手 / 确认
func _test_manual_place_in_runup() -> void:
	var a := _load("10.3")
	var g := int(a.reinforcement_choices[0].get("index", -1))
	var entries: Array = a.reinforcement_entry_hexes(g)
	# 入场区范围以 live map_hexes.json 的 entry_letter（用户标注）为准，不写死格数。
	var d_pool: Array = a.entry_area_hexes("D")
	check("wp batch pool = the whole Entry Area D (live entry_letter marks)", entries.size(), d_pool.size())
	check_true("Entry Area D has hexes to enter", d_pool.size() > 0)
	var all_d := true
	for hx in entries:
		if _area_of(a, str(hx)) != "D":
			all_d = false
	check_true("every pool hex is in Entry Area D", all_d)
	if entries.is_empty():
		return
	var place: Array = a.reinforcement_place_hexes(g, ["IC5434"])
	check_true("single-unit legal hexes = its pool", place.size() > 0 and place.size() <= entries.size())
# 池外格放不下：拿一个不在 Area D 的格来试
	var outside := "40.30"
	var bad: Dictionary = a.can_place_reinforcement(g, outside, "IC5434")
	check("outside the 5.3a area is rejected", bool(bad.get("ok", true)), false)
	# 落第一枚
	var hx0 := str(place[0])
	var r1: Dictionary = a.place_reinforcement_units(g, hx0, ["IC5434"])
	check("manual place of IC5434 ok", bool(r1.get("ok", false)), true)
	check("IC5434 lands on the chosen hex", str(a.unit_state.get("IC5434", {}).get("hex", "")), hx0)
	var g1: Array = a.reinforcement_groups_for("wp")
	check("window group now has 1 left", int(g1[0].get("count", -1)) if not g1.is_empty() else -1, 1)
	check("partially placed batch is not marked done", bool(a.due_reinforcements[g].get("done", false)), false)
	# 落第二枚（换一格）
	var place2: Array = a.reinforcement_place_hexes(g, ["IC5432"])
	var hx1 := str(place2[0]) if not place2.is_empty() else ""
	check_true("second unit has a legal hex", hx1 != "")
	var r2: Dictionary = a.place_reinforcement_units(g, hx1, ["IC5432"])
	check("manual place of IC5432 ok", bool(r2.get("ok", false)), true)
	check("IC5432 lands on its chosen hex", str(a.unit_state.get("IC5432", {}).get("hex", "")), hx1)
	var b: Dictionary = a.due_reinforcements[g]
	check_true("fully placed non-shift batch is marked done", bool(b.get("done", false)))
	check("done batch stays in the window with 0 left",
		int(a.reinforcement_groups_for("wp")[0].get("count", -1)), 0)
	# 灰贴图回手：这一枚回待放列表、可换格重放
	var u: Dictionary = a.unplace_reinforcement_unit(g, "IC5432")
	check("unplace ok", bool(u.get("ok", false)), true)
	check("IC5432 off the map after unplace", a.unit_state.has("IC5432"), false)
	check("group back to 1 left", int(a.reinforcement_groups_for("wp")[0].get("count", -1)), 1)
	check("group no longer done", bool(a.due_reinforcements[g].get("done", true)), false)
	var r3: Dictionary = a.place_reinforcement_units(g, hx1, ["IC5432"])
	check("re-place IC5432 ok", bool(r3.get("ok", false)), true)
	# 确认收尾：Run-Up 的增援段结算完自动跳到移动阶段
	a.finish_reinforcement_decisions()
	check_true("confirm clears the hold", not a.reinforcement_hold_pending)
	check("confirm on run-up reinforcement → movement", a.phase_key(), "movement")
	check("still wp's turn (not handed over)", str(a.active_side), "wp")
	check("both wp units are on the map", a.unit_state.has("IC5434") and a.unit_state.has("IC5432"), true)
	check_true("placed on D-area hexes", _area_of(a, hx0) == "D" and _area_of(a, hx1) == "D")
	var left_in_due := 0
	for x in a.due_reinforcements:
		if str(x.get("side", "")) == "wp" and str(x.get("period", "")) == "runup" \
				and int(x.get("periodTurn", 0)) == 1:
			left_in_due += 1
	check("wp's run-up T1 batch left the queue", left_in_due, 0)


# ---------------------------------------------------------------- 「结束阶段」只结算增援段
func _test_end_phase_stops_at_next_phase() -> void:
	var b := _load("10.3")
	check_true("precondition: window open for wp", b.reinforcement_hold_pending)
	b.end_phase()
	check("end while window open settles only the reinforcement phase", b.phase_key(), "movement")
	check("the next phase (movement) is not ended by the same click", str(b.active_side), "wp")
	check("turn did not advance", b.turn, 1)
	check_true("hold cleared", not b.reinforcement_hold_pending)
	check_true("end = enter all: both wp units placed",
		b.unit_state.has("IC5434") and b.unit_state.has("IC5432"))
	check_true("auto-placed in Entry Area D",
		_area_of(b, str(b.unit_state.get("IC5434", {}).get("hex", ""))) == "D")
	# 再点一次结束阶段才结束移动段换手
	b.end_phase()
	check("next end_phase hands over to nato", str(b.active_side), "nato")


# ---------------------------------------------------------------- 6.2b 压住的战争批不进窗
func _test_held_war_batches_hidden() -> void:
	var c := _load("10.3")
	# Run-Up 拖到很后面：战争批的 turn 早已 <= 当前回合，但仍在 6.2b 压住期
	c.turn = 9
	var expect := 0
	var has_war_due := false
	for b in c.due_reinforcements:
		if str(b.get("side", "")) != "wp":
			continue
		if int(b.get("turn", 1)) <= c.turn:
			if str(b.get("period", "war")) == "war":
				has_war_due = true
			elif not (b.get("units", []) as Array).is_empty():
				expect += 1
	check_true("10.3 wp has war batches with turn <= 9", has_war_due)
	check("10.3 wp has 3 run-up batches due by turn 9", expect, 3)
	var wg: Array = c.reinforcement_groups_for("wp")
	check("run-up window lists only run-up batches", wg.size(), expect)
	var leaked := 0
	for g in wg:
		var bb: Dictionary = c.due_reinforcements[int(g.get("index", -1))]
		if str(bb.get("period", "war")) == "war":
			leaked += 1
	check("no 6.2b-held war batch leaks into the run-up window", leaked, 0)
	# 结束阶段自动入场也不会把战争批提前放下来
	c.end_phase()
	check("end settles the run-up reinforcement into movement", c.phase_key(), "movement")
	var early := 0
	for bb in c.due_reinforcements:
		if str(bb.get("period", "")) != "war":
			continue
		for u in bb.get("units", []):
			if c.unit_state.has(str(u.get("unitId", ""))):
				early += 1
	check("war batches stay unplaced in run-up after auto-enter", early, 0)
	# 战争批仍在队里（等 6.3 重排），没被丢掉
	var war_left := 0
	for bb in c.due_reinforcements:
		if str(bb.get("period", "")) == "war":
			war_left += 1
	check_true("war batches stay queued for 6.3", war_left > 0)


# ---------------------------------------------------------------- 撤回回到增援阶段：窗重新打开
func _test_undo_reopens_window() -> void:
	var d := _load("10.3")
	d.end_phase()
	check("precondition: advanced to movement", d.phase_key(), "movement")
	check_true("precondition: wp units placed", d.unit_state.has("IC5434"))
	check_true("undo succeeds", d.undo())
	check("undo returns to the reinforcement phase", d.phase_key(), "reinforcement")
	check_true("undo re-opens the window (decision asked again)", d.reinforcement_hold_pending)
	check("choices re-filled", d.reinforcement_choices.size(), 1)
	check("placement rolled back", d.unit_state.has("IC5434"), false)
	d.end_phase()
	check("window can be settled again after undo", d.phase_key(), "movement")
	check_true("units placed again", d.unit_state.has("IC5434"))


# ---------------------------------------------------------------- 战争回合末段增援窗（1.4）
func _test_war_turn_window() -> void:
	var e := _war_reinforcement("10.3", 2, 5, "nato")
	check("war turn 2 nato reinforcement phase open", e.phase_key(), "reinforcement")
	check_true("war-turn window holds", e.reinforcement_hold_pending)
	var gs: Array = e.reinforcement_choices
	check("war turn 2 nato has 2 batches due (3 UK Div + 5 NL Div)", gs.size(), 2)
	check("each batch is 3 units",
		[int(gs[0].get("count", 0)), int(gs[1].get("count", 0))] if gs.size() == 2 else [],
		[3, 3])
	check("nothing auto-placed", e.unit_state.has("IC5735"), false)
	var uk := _group_idx(gs, "3 UK Div")
	var nl := _group_idx(gs, "5 NL Div")
	check_true("found 3 UK Div group", uk >= 0)
	check_true("found 5 NL Div group", nl >= 0)
	if uk < 0 or nl < 0:
		return
	# UK 批：British → Port hex（5.3b）
	var uk_entries: Array = e.reinforcement_entry_hexes(uk)
	check("3 UK Div pool = every playable Port hex (5.3b British)", uk_entries.size(), _port_total(e))
	var uk_ids: Array = []
	for u in e.due_reinforcements[uk].get("units", []):
		uk_ids.append(str(u.get("unitId", "")))
	var uk_hx: Array = e.reinforcement_place_hexes(uk, [uk_ids[0]])
	check_true("UK unit has legal port hexes", not uk_hx.is_empty())
	# 手动放 UK 第一枚到港口；其余留到「确认」自动入场
	var uk0 := str(uk_hx[0])
	var p1: Dictionary = e.place_reinforcement_units(uk, uk0, [uk_ids[0]])
	check("manual place UK first unit ok", bool(p1.get("ok", false)), true)
	check("UK unit sits on its port hex", str(e.unit_state.get(uk_ids[0], {}).get("hex", "")), uk0)
	# NL 批：分两格手动放（堆叠上限 2，别在一格叠 3 枚），不触发 4.0a 超堆叠待选
	var nl_ids: Array = []
	for u in e.due_reinforcements[nl].get("units", []):
		nl_ids.append(str(u.get("unitId", "")))
	var nl_hx: Array = e.reinforcement_place_hexes(nl, nl_ids)
	nl_hx.sort()
	check_true("NL batch has at least 2 legal hexes", nl_hx.size() >= 2)
	if nl_hx.size() >= 2:
		var p2: Dictionary = e.place_reinforcement_units(nl, str(nl_hx[0]), [nl_ids[0], nl_ids[1]])
		check("manual place 2 NL units on one hex ok", bool(p2.get("ok", false)), true)
		var p3: Dictionary = e.place_reinforcement_units(nl, str(nl_hx[1]), [nl_ids[2]])
		check("manual place last NL unit on another hex ok", bool(p3.get("ok", false)), true)
		var nl_left := -1
		for g2 in e.reinforcement_groups_for("nato"):
			if int(g2.get("index", -1)) == nl:
				nl_left = int(g2.get("count", -1))
		check("NL batch done", nl_left, 0)
	# 确认：剩下一半 UK 批自动入场；阶段仍是增援（战争回合末段）
	e.finish_reinforcement_decisions()
	check_true("confirm clears the hold", not e.reinforcement_hold_pending)
	check("war-turn reinforcement is the last phase → stays in reinforcement", e.phase_key(), "reinforcement")
	var placed := 0
	for uid in uk_ids + nl_ids:
		if e.unit_state.has(uid):
			placed += 1
	check("all 6 reinforcement units are on the map", placed, 6)
	# 再点「结束阶段」正常换手
	e.end_phase()
	check("ending the last phase advances the turn", e.turn, 6)
	check_true("no game over on turn hand-over", not e.game_over)


func _test_war_turn_end_while_window_open() -> void:
	var f := _war_reinforcement("10.3", 2, 5, "nato")
	check_true("precondition: window open", f.reinforcement_hold_pending)
	check("precondition: 2 groups", f.reinforcement_choices.size(), 2)
	# 不点确认，直接点结束阶段：按全部入场收尾，末段照常收尾换手
	f.end_phase()
	check_true("hold cleared", not f.reinforcement_hold_pending)
	check("turn ends in the same click (last-phase reinforcement)", f.turn, 6)
	var on_map := 0
	for uid in ["IC5735", "IC5737", "IC5739", "IC5942", "IC5944", "IC5946"]:
		if f.unit_state.has(uid):
			on_map += 1
	check("end = enter all: 6 units placed", on_map, 6)


# ---------------------------------------------------------------- 9.1 钉死单格只能落那一格
func _test_pomcus_pinned_single_hex() -> void:
	var g := _load("10.3")
	g.profile.set_pomcus_enabled(true)
	g.due_reinforcements = g.due_reinforcements.filter(
		func(b): return str(b.get("period", "")) == "war")
	g.profile.mode = "war"
	g.profile.war_turn = 3
	g.turn = 6
	g.active_side = "nato"
	g.phase = GameState.Phase.REINFORCEMENT
	g.begin_phase()
	check_true("war turn 3 window holds", g.reinforcement_hold_pending)
	var idx := _group_idx(g.reinforcement_choices, "4 US Inf Div")
	check_true("found 4 US Inf Div group", idx >= 0)
	if idx < 0:
		return
	var entries: Array = g.reinforcement_entry_hexes(idx)
	check("9.1 on: US group pool collapses to the single pinned hex", entries, ["23.30"])
	check_true("US units not placed yet", not g.unit_state.has("IC5654"))
	var off: Dictionary = g.place_reinforcement_units(idx, "40.30", ["IC5654"])
	check("US batch rejects hexes off the pinned site", bool(off.get("ok", true)), false)
	check("off-site rejection comes from the entry pool", str(off.get("reason", "")), "不在本组入场格")
	var p: Dictionary = g.place_reinforcement_units(idx, "23.30", ["IC5654", "IC5657"])
	check("9.1 on: manual place at the pinned hex ok", bool(p.get("ok", false)), true)
	check("IC5654 at Kaiserslautern 23.30", str(g.unit_state.get("IC5654", {}).get("hex", "")), "23.30")
	g.finish_reinforcement_decisions()
	check("after confirm still in reinforcement (war last phase)", g.phase_key(), "reinforcement")


# ---------------------------------------------------------------- 阶段钩子追加批：不绕开窗
func _test_refresh_after_append() -> void:
	# 窗已开着：追加一批后组表里多出这一批
	var h := _load("10.3")
	var before: int = h.reinforcement_choices.size()
	h.due_reinforcements.append({
		"turn": 1, "side": "wp", "period": "runup", "periodTurn": 1,
		"formation": "2.3b 普通增援", "source": "2.3b",
		"units": [{"unitId": "IC5278", "stepLoss": false}],
	})
	h.refresh_reinforcement_window()
	check("refresh keeps the window open", h.reinforcement_hold_pending, true)
	check("refresh adds the appended batch to the window", h.reinforcement_choices.size(), before + 1)
	var idx_new := h.due_reinforcements.size() - 1
	var found := false
	for c in h.reinforcement_choices:
		if int(c.get("index", -1)) == idx_new:
			found = true
	check_true("appended batch is listed", found)
	check("appended unit not auto-placed", h.unit_state.has("IC5278"), false)
	# 窗没开（本回合原本没有批次）：追加后重新停在窗里
	var i := _load("10.3")
	i.due_reinforcements.clear()
	i.reinforcement_hold_pending = false
	i.reinforcement_choices.clear()
	check_true("precondition: no window", not i.reinforcement_hold_pending)
	i.due_reinforcements.append({
		"turn": int(i.turn), "side": "wp", "period": "runup", "periodTurn": 1,
		"formation": "2.3b 普通增援", "source": "2.3b",
		"units": [{"unitId": "IC5278", "stepLoss": false}],
	})
	i.refresh_reinforcement_window()
	check("refresh opens the window when a batch shows up after phase begin", i.reinforcement_hold_pending, true)
	check("refresh lists that batch", i.reinforcement_choices.size(), 1)
	check("unit not placed by refresh", i.unit_state.has("IC5278"), false)
	# 没批可放：什么都不做
	var j := _load("10.3")
	j.due_reinforcements.clear()
	j.reinforcement_hold_pending = false
	j.reinforcement_choices.clear()
	j.refresh_reinforcement_window()
	check("refresh with no groups keeps the window closed", j.reinforcement_hold_pending, false)


# ---------------------------------------------------------------- SimpleAI 在窗里放完确认
func _test_ai_places_through_window() -> void:
	var gs := _load("10.3", [3])
	check_true("precondition: window holds for wp", gs.reinforcement_hold_pending)
	var ai := SimpleAI.new()
	ai.setup(gs, "wp")
	ai.begin_half_turn()
	var steps := 0
	while steps < 60:
		steps += 1
		var r: Dictionary = ai.step()
		if not bool(r.get("acted", false)):
			break
		if gs.phase_key() != "reinforcement":
			break
	check("AI settles the reinforcement window", gs.phase_key(), "movement")
	check_true("AI placed both wp units", gs.unit_state.has("IC5434") and gs.unit_state.has("IC5432"))
	check_true("AI units in Entry Area D",
		_area_of(gs, str(gs.unit_state.get("IC5434", {}).get("hex", ""))) == "D")
	check_true("AI confirmation clears the hold", not gs.reinforcement_hold_pending)


func _init() -> void:
	_test_window_opens_instead_of_auto()
	_test_manual_place_in_runup()
	_test_end_phase_stops_at_next_phase()
	_test_held_war_batches_hidden()
	_test_undo_reopens_window()
	_test_war_turn_window()
	_test_war_turn_end_while_window_open()
	_test_pomcus_pinned_single_hex()
	_test_refresh_after_append()
	_test_ai_places_through_window()
	print("IC REINF WINDOW  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)