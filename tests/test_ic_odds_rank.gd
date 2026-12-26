extends SceneTree

## IC 赔率档位（odds_rank）跨表统一尺 + 逐行掷骰表的 AI 消费方向：
##   1945（2d6 表）：列号 0=1:3 … 5=4:1+，rank 与原列号一致；
##   1962+（逐行掷骰表）：印面行号 0=4:1+ … 7=1:4-，方向相反，rank 统一成 0..5 尺；
##   ai_command_desk / combat_expected / shift_text 按新口径读。
## 运行：godot --headless --path . --script tests/test_ic_odds_rank.gd

const WORK_ID := "iron-curtain"

var fails := 0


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


func _attack_pair(gs, atk_side: String) -> Dictionary:
	for uid in gs.unit_state:
		if not gs.is_alive(uid):
			continue
		var d: Dictionary = gs.unit_def(uid)
		if str(d.get("side", "")) != atk_side:
			continue
		if gs.is_artillery(uid) or gs.printed_attack(uid) <= 0:
			continue
		for hx in gs.hexes:
			var defs: Array = gs.hex_units(str(hx))
			if defs.is_empty():
				continue
			var has_enemy := false
			for du in defs:
				if gs.unit_side(str(du)) != atk_side:
					has_enemy = true
			if not has_enemy:
				continue
			for nb in gs.hexes[hx]["nb"]:
				var nk := str(nb)
				if nk == "" or not gs.hexes.has(nk):
					continue
				gs.unit_state[uid]["hex"] = nk
				if gs.can_attack_from(str(uid), str(hx)):
					return {"atk": str(uid), "hx": str(hx), "from": nk}
	return {}


func _init() -> void:
	# ------------------------------------------------------------ 10.3（1962 逐行掷骰表）
	var g62 = GameState.new()
	check_true("load 10.3", g62.load_work(WORK_ID, "10.3"))
	check("10.3 crt is odds rows", g62.crt_is_odds_rows(), true)
	# 印面行号 0..7 → 统一档位 5,4,3,2,2,1,0,-1（1:1 (Shift Only) 也属 1:1 档）
	var want62 := [5, 4, 3, 2, 2, 1, 0, -1]
	for i in want62.size():
		check("10.3 odds_rank(%d,0)" % i, g62.odds_rank(i, 0), want62[i])
	check("10.3 odds_rank(-1,0) auto", g62.odds_rank(-1, 0), -1)
	# 地形位移：逐行表 shift=+1 是下移一行（变差）
	check("10.3 column_after_shift(2,1) == 3", g62.column_after_shift(2, 1), 3)
	check("10.3 odds_rank(2,1) == 2 (1:1)", g62.odds_rank(2, 1), 2)
	check("10.3 odds_rank(1,1) == 3 (2:1)", g62.odds_rank(1, 1), 3)
	check("10.3 odds_rank(0,1) == 4 (3:1)", g62.odds_rank(0, 1), 4)
	check("10.3 odds_rank(6,1) == -1 (1:4)", g62.odds_rank(6, 1), -1)
	check("10.3 column_after_shift(7,2) clamps", g62.column_after_shift(7, 2), 7)
	check("10.3 column_after_shift(-1,0) auto", g62.column_after_shift(-1, 0), -1)
	# 位移文案：逐行表按「行」
	check("10.3 shift_text(1)", g62.shift_text(1), " · 下移 1 行")
	check("10.3 shift_text(-1)", g62.shift_text(-1), " · 上移 1 行")
	check("10.3 shift_text(0)", g62.shift_text(0), "")

	# 预判/结算带 rank：逐行表的 rank 与 odds_rank 一致
	var pair62 := _attack_pair(g62, "wp")
	check_true("10.3 found attack pair", not pair62.is_empty())
	if not pair62.is_empty():
		var pv62: Dictionary = g62.preview_combat(pair62["hx"], [pair62["atk"]])
		check_true("10.3 preview has rank", pv62.has("rank"))
		check("10.3 preview rank == odds_rank", int(pv62.get("rank", -99)),
			g62.odds_rank(int(pv62.get("column", -1)), int(pv62.get("shift", 0))))
		var fc62: Dictionary = g62.forecast_combat(pair62["hx"], [pair62["atk"]])
		check("10.3 forecast rank == preview rank", int(fc62.get("rank", -99)), int(pv62.get("rank", -100)))
		# combat_expected：逐行表不套 2d6 全分布，返回空字典（调用方退回 rank 比较）
		var ev62 = AiEvaluator.new()
		ev62.setup(g62, "wp")
		var ex62: Dictionary = ev62.combat_expected(pair62["hx"], [pair62["atk"]])
		check("10.3 combat_expected empty", ex62.is_empty(), true)
		# 参谋战斗建议：按 rank 计数与择优（原先把行号当列号 → 挑 1:2/1:4 还报不足 1:1）
		var desk = load("res://scripts/ai/ai_command_desk.gd").new()
		var advice: String = str(desk._advice_combat(g62))
		var good := 0
		var best_h := ""
		var best_rank := -99
		var best_p: Dictionary = {}
		for hx in g62.enemy_hex_set(g62.active_side):
			var h := str(hx)
			var ids: Array = g62.attackers_for(h, g62.active_side)
			if ids.is_empty():
				continue
			var p: Dictionary = g62.forecast_combat(h, ids)
			if p.is_empty():
				continue
			var rk := int(p.get("rank", -1))
			if rk >= 2:
				good += 1
			if rk > best_rank or (rk == best_rank and h < best_h):
				best_rank = rk
				best_h = h
				best_p = p
		check_true("10.3 rank-ordered best exists", best_h != "" and best_rank >= 0)
		check_true("10.3 advice non-empty", advice != "")
		if best_rank >= 2:
			check_true("10.3 advice counts %d good hexes" % good,
				advice.contains("有 %d 处可以组织战斗" % good))
			check_true("10.3 advice recommends attack: %s" % advice.substr(0, 40),
				advice.contains("建议优先攻击"))
			check_true("10.3 advice not '不足 1:1'", not advice.contains("不足 1:1"))
			var label := g62.column_name(g62.column_after_shift(
				int(best_p.get("column", -1)), int(best_p.get("shift", 0))))
			check_true("10.3 advice odds label '%s'" % label,
				label != "" and advice.contains("约 %s）" % label))
		else:
			check_true("10.3 advice says below 1:1 / none", advice.contains("不足 1:1") or advice.contains("没有可发起"))

	# ------------------------------------------------------------ 10.1（1945 2d6 表）
	var g45 = GameState.new()
	check_true("load 10.1", g45.load_work(WORK_ID, "10.1"))
	check("10.1 crt is 2d6", g45.crt_is_odds_rows(), false)
	for i in 6:
		check("10.1 odds_rank(%d,0) == col" % i, g45.odds_rank(i, 0), i)
	check("10.1 odds_rank(-1,0)", g45.odds_rank(-1, 0), -1)
	check("10.1 odds_rank(5,0) == 5", g45.odds_rank(5, 0), 5)
	check("10.1 odds_rank(0,-1) auto", g45.odds_rank(0, -1), -1)
	check("10.1 odds_rank(2,-1) == 1", g45.odds_rank(2, -1), 1)
	check("10.1 column_after_shift(2,-1) == 1", g45.column_after_shift(2, -1), 1)
	check("10.1 column_after_shift(0,-1) == -1", g45.column_after_shift(0, -1), -1)
	check("10.1 column_after_shift(5,1) clamps", g45.column_after_shift(5, 1), 5)
	check("10.1 shift_text(-1)", g45.shift_text(-1), " · 左移 1")
	check("10.1 shift_text(1)", g45.shift_text(1), " · 右移 1")
	var pair45 := _attack_pair(g45, "wp")
	if pair45.is_empty():
		pair45 = _attack_pair(g45, "nato")
	check_true("10.1 found attack pair", not pair45.is_empty())
	if not pair45.is_empty():
		var pv45: Dictionary = g45.preview_combat(pair45["hx"], [pair45["atk"]])
		check("10.1 preview rank == odds_rank", int(pv45.get("rank", -99)),
			g45.odds_rank(int(pv45.get("column", -1)), int(pv45.get("shift", 0))))
		check("10.1 2d6 rank == clamped column+shift", int(pv45.get("rank", -99)),
			clampi(int(pv45.get("column", -1)) + int(pv45.get("shift", 0)), -1, 5))
		var atk_side := "wp" if g45.unit_side(str(pair45["atk"])) == "wp" else "nato"
		var ev45 = AiEvaluator.new()
		ev45.setup(g45, atk_side)
		var ex45: Dictionary = ev45.combat_expected(pair45["hx"], [pair45["atk"]])
		check_true("10.1 combat_expected non-empty", not ex45.is_empty())
		check_true("10.1 combat_expected has ev", ex45.has("ev"))
		check_true("10.1 combat_expected col == 2d6 col", int(ex45.get("col", -99)) ==
			clampi(int(pv45.get("column", -1)) + int(pv45.get("shift", 0)), -1, 5))
	print("IC odds_rank  fails=%d" % fails)
	quit(0 if fails == 0 else 1)