extends SceneTree

## Iron Curtain 8 本剧本整局流程验收（Run-Up → 开战 6.3 → 10 个战争回合 → 终局）。
## 驱动真实 GameState 的 end_phase() 相位链：Run-Up 增援/移动（6.0f 宣告结束）、
## 开战/紧张度骰（6.1/6.3）、空战 7.3 四步、特种弹药 7.5 双方收尾、战争增援 5.3b/2.3b、
## 超堆叠检查与 8.1 崩溃检查，直到 lastTurn 后 game_over。
## 不移动/战斗/登陆/核袭（这些由各自定向测试覆盖）；本测试专门保证整局骨架不卡死。
## 运行：godot --headless --path . --script tests/test_ic_full_game.gd

const WORK_ID := "iron-curtain"
const SIDS := ["10.1", "10.2", "10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]
const SEEDS := [20261226, 7]

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if got == want:
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


## 完成当前相位里作品层自己的必办事项，让 end_phase() 能往前推进。
func _clear_phase(state: GameState, mode: String) -> String:
	# 2.3b：准备阶段的到货由玩家（AI 由 simple_ai、联机由裁判）定去向；本测试没有窗口，
	# 按默认「入盒」落账，只为把整局骨架推下去（去向本身由 test_ic_entry / options_ui 覆盖）。
	if state.profile != null and state.profile.has_method("special_pending_for"):
		for sd in ["nato", "wp"]:
			var uids: Array = []
			for u in state.profile.special_pending_units(sd):
				uids.append(str((u as Dictionary).get("unitId", "")))
			if not uids.is_empty():
				state.profile.resolve_special_pending(state, sd, uids, "box")
	if state.phase == GameState.Phase.AIR_WAR:
		var aw = state.profile.airwar
		if aw.stage == aw.STAGE_ASSIGN:
			var a1: Dictionary = state.profile.air_confirm("nato")
			var a2: Dictionary = state.profile.air_confirm("wp")
			if not bool(a1.get("ok", false)) or not bool(a2.get("ok", false)):
				return "air_confirm rejected"
		if aw.stage == aw.STAGE_SUPERIORITY:
			var r: Dictionary = state.profile.air_resolve_superiority(state)
			if not bool(r.get("ok", false)):
				return "air superiority rejected"
		if aw.stage == aw.STAGE_LOSSES:
			state.profile.air_potential_loss_check(state)
		if aw.stage == aw.STAGE_RESOLVE:
			state.profile.air_resolve_losses(state)
		if aw.stage != aw.STAGE_DONE:
			return "air stage unfinished: " + str(aw.stage)
	elif state.phase == GameState.Phase.SPECIAL_MUNITIONS:
		var mu = state.profile.munitions
		if mu.stage == "active":
			for i in 2:
				if mu.stage != "active":
					break
				var r2: Dictionary = mu.finish_side(mu.cur_side())
				if not bool(r2.get("ok", false)):
					return "munitions finish rejected: " + str(r2.get("error", ""))
		if mu.stage != "done":
			return "munitions stage unfinished: " + str(mu.stage)
	if mode == "runup" and state.phase == GameState.Phase.MOVEMENT:
		var rd: Dictionary = state.profile.runup_declare_done(state)
		if not bool(rd.get("ok", false)):
			return "runup declare_done rejected: " + str(rd.get("error", ""))
	return ""


func _drive(sid: String, seed_value: int) -> void:
	var tag := "%s@%d" % [sid, seed_value]
	var gs := GameState.new()
	var loaded: bool = gs.load_work(WORK_ID, sid, seed_value)
	check_true(tag + " load", loaded)
	if not loaded:
		return
	var initial_alive: int = gs.unit_state.size()
	check(tag + " opens in Run-Up reinforcement", [
		str(gs.profile.get("mode")), gs.phase_key(), 0 if gs.setup_active else 1],
		["runup", "reinforcement", 1])
	var first_side := str(gs.scenario.get("firstSide", "nato"))
	check(tag + " first active side = scenario firstSide", gs.active_side, first_side)
	var seen_war := false
	var runup_turns := 0
	var air_phases := 0
	var mun_phases := 0
	var reinf_phases := 0
	var max_war_turn := 0
	var iter := 0
	var problem := ""
	while not gs.game_over and iter < 800:
		iter += 1
		var mode := str(gs.profile.get("mode"))
		if mode == "war" and not seen_war:
			seen_war = true
		if gs.phase == GameState.Phase.AIR_WAR:
			air_phases += 1
		elif gs.phase == GameState.Phase.SPECIAL_MUNITIONS:
			mun_phases += 1
		elif gs.phase == GameState.Phase.REINFORCEMENT:
			reinf_phases += 1
		problem = _clear_phase(gs, mode)
		if problem != "":
			break
		if gs.has_overstack_pending(gs.active_side):
			problem = "overstack pending at turn %d %s" % [gs.turn, gs.phase_key()]
			break
		var before := [gs.turn, gs.active_side, gs.phase]
		gs.end_phase()
		if not gs.game_over and [gs.turn, gs.active_side, gs.phase] == before:
			problem = "stuck at turn %d %s %s: %s" % [
				gs.turn, gs.active_side, gs.phase_key(), str(gs.notice)]
			break
		if seen_war:
			max_war_turn = maxi(max_war_turn, int(gs.profile.get("war_turn")))
	if not seen_war and str(gs.profile.get("mode")) == "war":
		seen_war = true
	runup_turns = int(gs.profile.get("runup_turn"))
	check(tag + " no phase blocker", problem, "")
	check_true(tag + " reaches game_over", gs.game_over)
	check(tag + " reaches war", seen_war, true)
	check(tag + " ends in war mode", str(gs.profile.get("mode")), "war")
	check(tag + " completes exactly 10 war turns", int(gs.profile.get("war_turn")), 11)
	check(tag + " max war_turn seen = 11", max_war_turn, 11)
	check(tag + " 10 Air War phases", air_phases, 10)
	check(tag + " 10 Special Munitions phases", mun_phases, 10)
	check_true(tag + " run-up ran at least 1 turn (last " + str(runup_turns) + ")", runup_turns >= 1)
	check_true(tag + " run-up reinforcement phases ran", reinf_phases > 10)
	check(tag + " ends after lastTurn", gs.turn, int(gs.scenario.get("lastTurn", 0)) + 1)
	check(tag + " no due reinforcements left", gs.due_reinforcements.size(), 0)
	check_true(tag + " map units grew with reinforcements", gs.unit_state.size() > initial_alive)
	check(tag + " no overstack pending at end", gs.has_overstack_pending(gs.active_side), false)
	check_true(tag + " vp_summary non-empty", gs.vp_summary() != "")
	# 仅流程验收，未移动单位：崩溃剧本不应自行触发 8.1 崩溃。
	check(tag + " ends by lastTurn, not collapse", gs.game_over, true)


func _init() -> void:
	for sid in SIDS:
		for seed_value in SEEDS:
			_drive(sid, seed_value)
	print("IC FULL GAME  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)