extends SceneTree

## IC CRT 按年代选表 + 赔率列/行按印面取：
##   1945（10.1/10.2）：4.3g 传统 2d6 表（6 列，1:3 … 4:1 or more；低于表底自动 A1；r = 撤退 3 格）
##   1962+（10.3–10.8）：7.2 三段骰表（逐行赔率，Shift Only 行只由地形位移进入；突袭同用）
## 运行：godot --headless --path . --script tests/test_ic_crt.gd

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
	# ------------------------------------------------------------ 1945（2d6 表）
	var g45 = GameState.new()
	check_true("load 10.1", g45.load_work(WORK_ID, "10.1"))
	check("1945 era", g45.profile.era(), 1945)
	check("1945 crt is 2d6 grid", g45.crt_is_odds_rows(), false)
	check("1945 col count", (g45.crt.get("columns", []) as Array).size(), 7)
	check("1945 col 0", g45.column_name(0), "1:3")
	check("1945 col 5", g45.column_name(5), "4:1 or more")
	check("1945 col 6 out of range", g45.column_name(6), "")
	check("1945 8:2 -> 4:1 or more", g45.attack_column(8.0, 2.0).get("odds", ""), "4:1 or more")
	check("1945 8:2 idx", g45.attack_column(8.0, 2.0).get("index", -9), 5)
	check("1945 5:2 -> 3:1 (7.4 rounding)", g45.attack_column(5.0, 2.0).get("odds", ""), "3:1")
	check("1945 3:4 -> 1:1", g45.attack_column(3.0, 4.0).get("odds", ""), "1:1")
	check("1945 1:4 below table -> auto", g45.attack_column(1.0, 4.0).get("auto", false), true)
	check("1945 1:5 -> auto", g45.attack_column(1.0, 5.0).get("auto", false), true)
	# 4:1 or more 整列的 2d6 骰段：2 A2 / 3 A1 / 4 A1D1 / 5-7 D1r / 8-11 D2r / 12 D3r
	var spans: Array = g45.combat_outcome_spans(5)
	check("1945 spans count", spans.size(), 6)
	check("1945 span 0", spans[0], {"from": 2, "to": 2, "result": "A2"})
	check("1945 span 1", spans[1], {"from": 3, "to": 3, "result": "A1"})
	check("1945 span 2", spans[2], {"from": 4, "to": 4, "result": "A1D1"})
	check("1945 span 3", spans[3], {"from": 5, "to": 7, "result": "D1r"})
	check("1945 span 4", spans[4], {"from": 8, "to": 11, "result": "D2r"})
	check("1945 span 5", spans[5], {"from": 12, "to": 12, "result": "D3r"})
	# r = 守方撤退 3 格（1945 CRT 图例）；通规 parser 记 1 格，IC 在 retreat_steps 放大
	var parsed: Dictionary = g45.parse_combat_result("D1r")
	check("1945 parse D1r loss", parsed.get("def_loss", 0), 1)
	check("1945 parse D1r retreat", parsed.get("def_retreat", 0), 1)
	check("1945 r -> 3 hexes", g45.profile.retreat_steps("Fair", 1), 3)
	check("1945 ne -> no loss", g45.parse_combat_result("ne").get("def_loss", -1), 0)
	check("1945 ne -> no retreat", g45.parse_combat_result("ne").get("def_retreat", -1), 0)
	# 真实结算：通规 2d6 路径，不报错、列位与预判一致、骰点 2..12
	var pair45 := _attack_pair(g45, "wp")
	if pair45.is_empty():
		pair45 = _attack_pair(g45, "nato")
	check_true("1945 found attack pair", not pair45.is_empty())
	if not pair45.is_empty():
		var pv45: Dictionary = g45.preview_combat(pair45["hx"], [pair45["atk"]])
		check_true("1945 preview ok", not pv45.is_empty())
		check("1945 preview odds name", g45.column_name(clampi(int(pv45.get("column", -1)) + int(pv45.get("shift", 0)), 0, 5)), pv45.get("odds", ""))
		var d45: Dictionary = g45.roll_combat(pair45["hx"], [pair45["atk"]], false)
		check_true("1945 roll ok: %s" % str(d45.get("reason", "")), bool(d45.get("ok", false)))
		if bool(d45.get("ok", false)):
			check_true("1945 not work_resolved", not bool(d45.get("work_resolved", false)))
			var want45 := -1 if bool(pv45.get("auto", false)) else clampi(int(pv45.get("column", -1)) + int(pv45.get("shift", 0)), -1, 5)
			check("1945 preview column == roll column", int(d45.get("column", -9)), want45)
			var roll45 := int(d45.get("roll", 0))
			check_true("1945 2d6 roll in 2..12 (%d)" % roll45, roll45 >= 2 and roll45 <= 12)
			var drm45 := int(d45.get("roll_modifier", 0))
			check_true("1945 DRM in -2..+2 (%d)" % drm45, drm45 >= -2 and drm45 <= 2)
			# 7.2a 的“骰子点名”只属于 1962 程序：1945 仍走通规 8.0，由拥有者指派。
			check("1945 no forced loss list", g45.profile.forced_combat_loss_units(g45, d45, "atk"), [])
			check("1945 no forced loss list (def)", g45.profile.forced_combat_loss_units(g45, d45, "def"), [])

	# ------------------------------------------------------------ 1962+（三段骰表）
	var g62 = GameState.new()
	check_true("load 10.3", g62.load_work(WORK_ID, "10.3"))
	# 1962+ 战斗（含 5.2a 突袭）只在战争阶段发生；Run-Up 的 6.0c 无战斗。
	g62.profile.mode = "war"
	check("1962 era", g62.profile.era(), 1962)
	check("1962 crt is odds rows", g62.crt_is_odds_rows(), true)
	check("1962 rows", (g62.crt.get("rows", []) as Array).size(), 8)
	check("1962 row 0", g62.column_name(0), "4:1 or more")
	check("1962 row 3", g62.column_name(3), "1:1")
	check("1962 row 4 shift only", g62.column_name(4), "1:1 (Shift Only)")
	check("1962 row 7", g62.column_name(7), "1:4 or less")
	check("1962 3:2 -> 2:1", g62.attack_column(3.0, 2.0).get("odds", ""), "2:1")
	check("1962 5:2 -> 3:1", g62.attack_column(5.0, 2.0).get("odds", ""), "3:1")
	check("1962 2:3 -> 1:2", g62.attack_column(2.0, 3.0).get("odds", ""), "1:2")
	check("1962 3:4 -> 1:1", g62.attack_column(3.0, 4.0).get("odds", ""), "1:1")
	check("1962 1:4 -> bottom row", g62.attack_column(1.0, 4.0).get("odds", ""), "1:4 or less")
	check("1962 1:9 -> bottom row", g62.attack_column(1.0, 9.0).get("odds", ""), "1:4 or less")
	check("1962 9:1 -> top row", g62.attack_column(9.0, 1.0).get("odds", ""), "4:1 or more")
	check("1962 never picks Shift Only row", g62.attack_column(1.0, 1.0).get("index", -9), 3)
	check("1962 no 2d6 grid", g62.combat_outcome_spans(3), [])
	check("1962 retreat_steps no scale", g62.profile.retreat_steps("Fair", 1), 1)
	var pair62 := _attack_pair(g62, "wp")
	check_true("1962 found attack pair", not pair62.is_empty())
	if not pair62.is_empty():
		var pv62: Dictionary = g62.preview_combat(pair62["hx"], [pair62["atk"]])
		check_true("1962 preview ok", not pv62.is_empty())
		var pv_row := clampi(int(pv62.get("column", -1)) + int(pv62.get("shift", 0)), -1, 7)
		var d62: Dictionary = g62.roll_combat(pair62["hx"], [pair62["atk"]], false)
		check_true("1962 roll ok: %s" % str(d62.get("reason", "")), bool(d62.get("ok", false)))
		if bool(d62.get("ok", false)):
			check_true("1962 work_resolved", bool(d62.get("work_resolved", false)))
			check("1962 preview row == roll row", int(d62.get("column", -9)), pv_row)
			check("1962 odds label == row", str(d62.get("odds", "")), g62.column_name(int(d62.get("column", 0))))
			check_true("1962 has protect plan", d62.has("ic_protect"))
			check_true("1962 has named loss plan", d62.has("ic_named_atk") and d62.has("ic_named_def"))
			# 7.2a：三骰程序由骰子点名（攻方每攻击堆的参战堆顶、守方逐个单位），
			# 拥有者没有换人余地 → 战损自动落账。名单条数 = 损失点，点名单位都在对应
			# 「未受保护」集合里；攻方点名的是堆顶，故用 ⊆ 而不是 =（同堆其他单位不算）。
			var protect62: Dictionary = d62.get("ic_protect", {})
			var nameless_atk := 0
			for uid in d62.get("attacker_ids", []):
				if not protect62.has(str(uid)):
					nameless_atk += 1
			var nameless_def := 0
			for uid in d62.get("defender_ids", []):
				if not protect62.has(str(uid)):
					nameless_def += 1
			var forced_atk: Array = g62.profile.forced_combat_loss_units(g62, d62, "atk")
			var forced_def: Array = g62.profile.forced_combat_loss_units(g62, d62, "def")
			if d62.has("ic_protect"):
				check("1962 forced atk == atk_loss", forced_atk.size(), int(d62.get("atk_loss", 0)))
				check("1962 forced def == def_loss", forced_def.size(), int(d62.get("def_loss", 0)))
				var atk_named_ok := true
				for uid in forced_atk:
					if not (d62.get("attacker_ids", []) as Array).has(str(uid)) or protect62.has(str(uid)):
						atk_named_ok = false
				var def_named_ok := true
				for uid in forced_def:
					if not (d62.get("defender_ids", []) as Array).has(str(uid)) or protect62.has(str(uid)):
						def_named_ok = false
				check_true("1962 forced atk ⊂ unprotected attackers", atk_named_ok)
				check_true("1962 forced def ⊂ unprotected defenders", def_named_ok)
				check_true("1962 forced atk ≤ 未受保护攻方条数", forced_atk.size() <= nameless_atk)
				check_true("1962 forced def ≤ 未受保护守方条数", forced_def.size() <= nameless_def)
			else:
				check("1962 无保护规划时不下发点名名单（攻方）", forced_atk.size(), 0)
				check("1962 无保护规划时不下发点名名单（守方）", forced_def.size(), 0)
			var forced_clean := true
			for uid in forced_atk:
				if protect62.has(str(uid)):
					forced_clean = false
			for uid in forced_def:
				if protect62.has(str(uid)):
					forced_clean = false
			check_true("1962 forced list never contains a protected unit", forced_clean)
			check_true("1962 result text %s" % str(d62.get("result", "")), str(d62.get("result", "")).contains("D"))
			# 7.2a：攻方点名只能是「该攻击堆实际参战的最强攻击力堆顶」，同堆其他单位
			# 不吃这一骰。这一条要看有攻方损失的战斗，故换几个种子去找一场。
			var named_probe: Dictionary = {}
			for s in range(1, 41):
				g62.set_seed(s * 7919)
				# roll_combat 会把守军记为「本阶段已防过」；这里只是取样本，
				# 每轮先撤掉这个记号，否则第二轮以后一律被挡。
				g62.defended_hexes.clear()
				for du in g62.hex_units(pair62["hx"]):
					g62.unit_state[str(du)]["defended"] = false
				var ds: Dictionary = g62.roll_combat(pair62["hx"], [pair62["atk"]], false)
				if bool(ds.get("ok", false)) and int(ds.get("atk_loss", 0)) > 0:
					named_probe = ds
					break
			if not named_probe.is_empty():
				var probe_named: Array = g62.profile.forced_combat_loss_units(g62, named_probe, "atk")
				check("1962 有攻方损失时点名条数 == atk_loss", probe_named.size(),
					int(named_probe.get("atk_loss", 0)))
				var top_ok := true
				for uid in probe_named:
					var uhx := str(g62.unit_state[str(uid)]["hex"])
					var grp: Array = []
					for a in named_probe.get("attacker_ids", []):
						if str(g62.unit_state[str(a)]["hex"]) == uhx:
							grp.append(str(a))
					if g62.stack_top(grp) != str(uid):
						top_ok = false
				check_true("1962 攻方点名必为该堆参战堆顶", top_ok)
				check_true("1962 守方有损失时也自动落账",
					int(named_probe.get("def_loss", 0)) == 0
					or g62.profile.forced_combat_loss_units(g62, named_probe, "def").size()
						== int(named_probe.get("def_loss", 0)))
			else:
				print("SKIP  1962 攻方点名单测：这 40 个种子都没掷出攻方损失")
		# 突袭（5.2a 只要求 SCS 常规条件，7.2 三段骰程序不排除突袭）
		var d62o: Dictionary = g62.roll_combat(pair62["hx"], [pair62["atk"]], true)
		check_true("1962 overrun ok: %s" % str(d62o.get("reason", "")), bool(d62o.get("ok", false)))
		check_true("1962 overrun uses work resolver", bool(d62o.get("work_resolved", false)))
		check_true("1962 overrun has protect plan", d62o.has("ic_protect"))
		# AI 战斗建议（原先直接读 s.crt.columns.size() 会报错）
		var desk = load("res://scripts/ai/ai_command_desk.gd")
		check_true("ai_command_desk compiles", desk != null)
		if desk != null:
			var dk = desk.new()
			var advice: String = str(dk._advice_combat(g62))
			check_true("1962 ai combat advice: %s" % advice.substr(0, 30), advice != "")

	# 10.2 / 10.8 同口径抽查
	var g452 = GameState.new()
	g452.load_work(WORK_ID, "10.2")
	check("10.2 uses 1945 table", g452.crt_is_odds_rows(), false)
	var g628 = GameState.new()
	g628.load_work(WORK_ID, "10.8")
	check("10.8 uses 1962-89 table", g628.crt_is_odds_rows(), true)
	check("10.8 row 3", g628.column_name(3), "1:1")
	print("IC CRT  fails=%d" % fails)
	quit(0 if fails == 0 else 1)