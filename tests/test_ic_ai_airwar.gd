extends SceneTree

## Iron Curtain 批次 1 · review 修复验收：PVE 的 AI 也会走 7.3 空战与 7.4 地面打击。
## 用 SimpleAI 直接驱动（几十步的确定性单元测试，脚本骰；不是内置 AI 对打回归）。
## 流程：AI 指派 wp 并确认 → 等玩家确认（waiting）→ 玩家确认 → AI 掷空优 → 潜在损失检定 →
##       损失结算 → airWar 收尾 → groundStrikes：AI 从 Strike 盒起飞点格打到收尾 → movement。
## 运行：godot --headless --path . --script res://tests/test_ic_ai_airwar.gd

const WORK_ID := "iron-curtain"
const SCENARIOS := ["10.1", "10.2", "10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]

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
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL  %s" % label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var gs := DiceState.new()
	check_true("load 10.3", gs.load_work(WORK_ID, "10.3", 1))
	var p = gs.profile
	# 6.0 / 1.2a：10.3 也从 Run-Up 开局；本用例验战争回合的空战/地面打击 AI，先切 war 重开回合一。
	p.mode = "war"
	p.war_turn = 1
	gs._begin_turn()
	var aw = p.airwar
	check("starts in airWar", gs.phase_key(), "airWar")
	check("active side wp", gs.active_side, "wp")
	# load 时的天气骰是真实随机；本用例钉成 Fair，天气不影响下面任何断言。
	aw.weather = "Fair"
	var ai = SimpleAI.new()
	ai.setup(gs, "wp")
	ai.begin_half_turn()

	# ---------- 7.3b assign：AI 指派 wp 全部可用机并确认，然后等玩家（nato）确认
	var assignable := 0
	for raw in aw.units_in("wp", "available"):
		if bool(aw.can_assign(gs, str(raw), "superiority")) or bool(aw.can_assign(gs, str(raw), "strike")):
			assignable += 1
	var r: Dictionary = ai.step()
	check_true("ai assign acted", bool(r.get("acted", false)))
	check("ai confirmed wp", bool(aw.assigned.get("wp", false)), true)
	check_true("ai flew wp planes into boxes",
		aw.units_in("wp", "superiority").size() + aw.units_in("wp", "strike").size() > 0)
	check("ai assigned every assignable wp plane",
		aw.units_in("wp", "superiority").size() + aw.units_in("wp", "strike").size(), assignable + aw.units_in("wp", "available").size())
	check("stage still assign until the human confirms", str(aw.stage), "assign")
	r = ai.step()
	check("ai waits for the human side", bool(r.get("waiting", false)), true)
	# 玩家（nato）在空战窗里自己指派并确认
	for raw in aw.units_in("nato", "available"):
		var iid := str(raw)
		for box in ["superiority", "strike"]:
			if bool(aw.can_assign(gs, iid, box)):
				p.air_assign(gs, iid, box)
				break
	p.air_confirm("nato")
	check("both confirmed → superiority stage", str(aw.stage), "superiority")

	# ---------- 7.3d 掷空优（脚本骰 6,6 → 12 + DRM）
	gs.dice = [6, 6]; gs.cursor = 0
	r = ai.step()
	check_true("ai rolls superiority", bool(r.get("acted", false)))
	check("stage → losses", str(aw.stage), "losses")
	check_true("superiority level recorded", str(aw.last_superiority.get("level", "")) != "")

	# ---------- 7.3e 潜在损失检定（脚本骰全 6 → 每机 2d6=12 ≥ 任何潜在损失值 → 全过）
	gs.dice = [6]; gs.cursor = 0
	r = ai.step()
	check_true("ai runs potential loss check", bool(r.get("acted", false)))
	check("stage → resolve", str(aw.stage), "resolve")
	check_true("no plane fell into Potential Loss", aw.units_in("wp", "potential").is_empty()
		and aw.units_in("nato", "potential").is_empty())
	check_true("superiority boxes emptied after the check",
		aw.units_in("wp", "superiority").is_empty() and aw.units_in("nato", "superiority").is_empty())

	# ---------- 7.3e 损失结算（没有在 Potential Loss 盒里的机）
	gs.dice = []
	r = ai.step()
	check_true("ai resolves losses", bool(r.get("acted", false)))
	check("stage → done", str(aw.stage), "done")
	check("ai has no more air step when done", bool(ai.step().get("acted", false)), false)
	check_true("wp still has strikers", not aw.striker_ids("wp").is_empty())

	# ---------- 结束空战 → specialMunitions（1.4：空战后、地面打击前）→ groundStrikes
	gs.end_phase()
	check("end airWar → specialMunitions", gs.phase_key(), "specialMunitions")
	# AI 先手（wp）：收尾自己的特种弹药时段（简单 AI 不释放核/化武），再等玩家（nato）时段
	var smod = gs.profile.special_module()
	var s1: Dictionary = ai.step()
	check_true("ai finishes wp special slot", bool(s1.get("acted", false)))
	check("wp special slot done", bool(smod.done.get("wp", false)), true)
	check("ai released no WMD", smod.is_released("wp", "nuclear") or smod.is_released("wp", "chemical"), false)
	var s2: Dictionary = ai.step()
	check("ai waits on player special slot", bool(s2.get("waiting", false)), true)
	var fin: Dictionary = gs.profile.special_finish_side(gs, "nato")
	check_true("player finishes nato slot", bool(fin.get("ok", false)))
	check("ai no action once special done", bool(ai.step().get("acted", true)), false)
	gs.notice = ""
	gs.end_phase()
	check("specialMunitions → landings", gs.phase_key(), "landings")
	# 7.6 AI：能落就落（先两栖，不受天气/空优限制），落不下就搁置让阶段自然结束。
	var lmod = gs.profile.landing_module()
	var pool_before: int = lmod.pool_for("wp").size()
	var land_steps := 0
	while land_steps < 40:
		land_steps += 1
		var lr: Dictionary = ai.step()
		if not bool(lr.get("acted", false)):
			break
	var pool_after: int = lmod.pool_for("wp").size()
	check("ai landing count matches the pool", int(ai.counts.get("landing", 0)), pool_before - pool_after)
	check("ai stops when the box yields nothing legal", bool(ai.step().get("acted", true)), false)
	gs.notice = ""
	gs.end_phase()
	check("landings → groundStrikes", gs.phase_key(), "groundStrikes")

	# ---------- 7.4 地面打击：脚本骰全 6 → 每格都命中 → 续击到无可续格（自动收尾）
	gs.dice = [6]; gs.cursor = 0
	var steps := 0
	while steps < 600:
		steps += 1
		var sr: Dictionary = ai.step()
		if not bool(sr.get("acted", false)):
			break
	var strike_lines := 0
	for ln in ai.log_lines:
		if str(ln).contains("空袭"):
			strike_lines += 1
	check_true("ai executed ground strikes", strike_lines > 0)
	check_true("no active strike left", not aw.strike_active())
	check_true("wp strike box emptied", aw.striker_ids("wp").is_empty())
	check("ground: end → movement", _end_ground(gs), "movement")

	# ---------- 批次72：8 本剧本 × 两个席位（AI 当先手 / AI 当后手）都要能把名册封存
	for sid in SCENARIOS:
		_check_round(sid, true)
		_check_round(sid, false)

	print("IC AI AIRWAR  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


## AI 先手：指派并确认 → 等玩家 → 玩家确认 → 空优/潜损/结算。
## AI 后手：玩家（先手）先确认，AI 必须在自己不是 active_side 的情况下补上指派，
## 之后空战四步照旧走完。两席都核「可指派数 == 落盒数」「面角色 == 所在盒」。
func _check_round(sid: String, ai_first: bool) -> void:
	var gs := DiceState.new()
	if not gs.load_work(WORK_ID, sid, 20261229):
		check("load %s" % sid, false, true)
		return
	var p = gs.profile
	p.mode = "war"
	p.war_turn = 1
	gs._begin_turn()
	var aw = p.airwar
	aw.weather = "Fair"
	var first := str(p._first_side())
	var other := "nato" if first == "wp" else "wp"
	var ai_side := first if ai_first else other
	var human_side := other if ai_first else first
	check("%s airWar on entry" % sid, gs.phase_key(), "airWar")
	var ai = SimpleAI.new()
	ai.setup(gs, ai_side)
	ai.begin_half_turn()
	var assignable := _assignable(gs, aw, ai_side)
	if ai_first:
		check_true("%s AI(先手 %s) 指派 acted" % [sid, ai_side], bool(ai.step().get("acted", false)))
		check("%s AI(先手) 已确认" % sid, bool(aw.assigned.get(ai_side, false)), true)
		check("%s AI(先手) 全机落盒" % sid, _boxed(aw, ai_side), assignable)
		check("%s 等玩家确认" % sid, bool(ai.step().get("waiting", false)), true)
		_human_assign(p, gs, aw, human_side)
		check("%s 双方确认 → superiority" % sid, str(aw.stage), "superiority")
		var guard := 0
		while str(aw.stage) != "done" and guard < 6:
			guard += 1
			gs.dice = [6, 6] if str(aw.stage) == "superiority" else ([6] if str(aw.stage) == "losses" else [])
			gs.cursor = 0
			check_true("%s AI 推进 %s" % [sid, str(aw.stage)], bool(ai.step().get("acted", false)))
		check("%s AI(先手) 四步走完" % sid, str(aw.stage), "done")
	else:
		_human_assign(p, gs, aw, human_side)
		check("%s 玩家确认后仍等 AI 那一半" % sid, str(aw.stage), "assign")
		check("%s AI 还没确认" % sid, bool(aw.assigned.get(ai_side, false)), false)
		# 关键：active_side 是玩家那侧，AI 仍要能补上自己那一半（批次72 的修复点）
		check("%s AI(后手 %s) 在对方半回合内指派" % [sid, ai_side], bool(ai.step().get("acted", false)), true)
		check("%s AI(后手) 已确认" % sid, bool(aw.assigned.get(ai_side, false)), true)
		check("%s AI(后手) 全机落盒" % sid, _boxed(aw, ai_side), assignable)
		check("%s 双方确认 → superiority" % sid, str(aw.stage), "superiority")
		# AI 只做指派这一件事：空优之后不再越界出手（由先手方玩家掷）
		check("%s AI(后手) 不在空优段出手" % sid, bool(ai.step().get("acted", true)), false)
		gs.dice = [6, 6]; gs.cursor = 0
		check_true("%s 玩家掷空优" % sid, bool(p.air_resolve_superiority(gs).get("ok", false)))
		gs.dice = [6]; gs.cursor = 0
		p.air_potential_loss_check(gs)
		p.air_resolve_losses(gs)
		check("%s 后手路径四步走完" % sid, str(aw.stage), "done")
	# 面角色必须等于所在盒（单面机不进错盒）
	var wrong: Array = []
	for side in ["wp", "nato"]:
		for box in ["superiority", "strike"]:
			for raw in aw.units_in(side, box):
				var iid := str(raw)
				if str(aw.face_role(gs, iid, str(aw.unit_face(iid)))) != box:
					wrong.append(iid)
	check("%s 面角色与盒不符的机" % sid, ",".join(wrong), "")


func _assignable(gs, aw, side: String) -> int:
	var n := 0
	for raw in aw.units_in(side, "available"):
		var iid := str(raw)
		if bool(aw.can_assign(gs, iid, "superiority")) or bool(aw.can_assign(gs, iid, "strike")):
			n += 1
	return n


func _boxed(aw, side: String) -> int:
	return aw.units_in(side, "superiority").size() + aw.units_in(side, "strike").size()


func _human_assign(p, gs, aw, side: String) -> void:
	for raw in aw.units_in(side, "available"):
		var iid := str(raw)
		for box in ["superiority", "strike"]:
			if bool(aw.can_assign(gs, iid, box)):
				p.air_assign(gs, iid, box)
				break
	p.air_confirm(side)


func _end_ground(gs) -> String:
	gs.notice = ""
	gs.end_phase()
	return gs.phase_key()