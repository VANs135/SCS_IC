extends SceneTree

## Iron Curtain 批次 1 · review 修复验收：PVE 的 AI 也会走 7.3 空战与 7.4 地面打击。
## 用 SimpleAI 直接驱动（几十步的确定性单元测试，脚本骰；不是内置 AI 对打回归）。
## 流程：AI 指派 wp 并确认 → 等玩家确认（waiting）→ 玩家确认 → AI 掷空优 → 潜在损失检定 →
##       损失结算 → airWar 收尾 → groundStrikes：AI 从 Strike 盒起飞点格打到收尾 → movement。
## 运行：godot --headless --path . --script res://tests/test_ic_ai_airwar.gd

const WORK_ID := "iron-curtain"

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

	print("IC AI AIRWAR  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _end_ground(gs) -> String:
	gs.notice = ""
	gs.end_phase()
	return gs.phase_key()