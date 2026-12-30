extends SceneTree

## Iron Curtain 批次 92 · 指派阶段的战斗预判卡修正清单（战雾口径）：
##  - _combat_modifier_lines()：攻方战力（印刷 → 修正后）、格内地形 + 位移、
##    格边地形 + 位移、不退地形、1945 的 DRM 来源、修正后的表列；
##    fog=true（指派阶段）只写自家战力与「守方顶层」，不写修正后列（战力比开打才知道）；
##  - combat_drm_parts()：1945 拆来源且与 combat_roll_modifier_at() 同一个数，
##    1962-1989 走三段骰表返回空字典（界面据此不写 DRM 行）；
##  - _odds_name_zh() / _shift_paren() / _terrain_zh()：印面赔率名与位移、渡口格号中文化。
## 运行：godot --headless --path . --script tests/test_ic_assign_preview.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _init() -> void:
	call_deferred("_run")


func _boot(packed, work_id: String, scenario_id: String):
	var app = packed.instantiate()
	app.work_id = work_id
	app.scenario_id = scenario_id
	app.game_mode = "SOLO"
	app.game_seed = 20261226
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	app._refresh()
	return app


func _units_of(app, side: String) -> Array:
	var out: Array = []
	for uid in app.state.unit_state.keys():
		if app.state.unit_side(str(uid)) == side:
			out.append(str(uid))
	return out


func _first_hex_held_by(app, side: String) -> String:
	for hx in app.state.hexes.keys():
		var us: Array = app.state.hex_units(str(hx))
		if us.is_empty():
			continue
		if app.state.unit_side(str(us[0])) == side:
			return str(hx)
	return ""


func _has_line(lines: Array, needle: String) -> bool:
	for l in lines:
		if str(l).find(needle) >= 0:
			return true
	return false


func _run() -> void:
	var packed = load("res://main.tscn")

	# ---------------- 1962-1989（三段骰表，没有 2d6 DRM） ----------------
	var app62 = await _boot(packed, "iron-curtain", "10.5")
	check_true("app booted (IC 10.5)", app62.state != null)
	check("era is 1962+", app62.state.profile.era() > app62.state.profile.era_split(), true)

	check("odds name · 4:1 or more", app62._odds_name_zh("4:1 or more"), "4:1 及以上")
	check("odds name · 1:1 (Shift Only)", app62._odds_name_zh("1:1 (Shift Only)"), "1:1（仅左移）")
	check("odds name · 1:3 or less", app62._odds_name_zh("1:3 or less"), "1:3 及以下")
	check("odds name · plain kept", app62._odds_name_zh("2:1"), "2:1")
	check("shift paren · rows down", app62._shift_paren(1), "（下移 1 行）")
	check("shift paren · rows up", app62._shift_paren(-2), "（上移 2 行）")
	check("shift paren · zero", app62._shift_paren(0), "")
	check("terrain zh · ferry", app62._terrain_zh("Ferry (hex 56.15)"), "渡口（56.15 格）")
	check("terrain zh · river", app62._terrain_zh("River/Canal"), "河流/运河")

	var wp62 := _units_of(app62, "wp")
	var nato_hex62 := _first_hex_held_by(app62, "nato")
	var ids62: Array = [wp62[0]] if not wp62.is_empty() else []
	check_true("62 has WP units", not wp62.is_empty())
	check_true("62 has a NATO-held hex", nato_hex62 != "")
	if not wp62.is_empty() and nato_hex62 != "":
		var parts_empty: Dictionary = app62.state.profile.combat_drm_parts(
			app62.state, nato_hex62, ids62)
		check("62 drm parts empty", parts_empty.is_empty(), true)

	# 合成预判：印刷 0 的 0 战力随攻 + 攻方被修正（印刷 3 → 修正后 1.5）
	var pv62 := {"attack": 1.5, "defense": 6.0, "shift": 0, "column": 1}
	# 把该单位硬改成攻 3 的印刷值不方便，这里只校验行文案与顺序。
	var lines62: Array = app62._combat_modifier_lines(nato_hex62, ids62, pv62, true)
	check_true("62 lines non-empty", not lines62.is_empty())
	check_true("62 first line = attacker strength", str(lines62[0]).begins_with("攻方战力"))
	check("62 no DRM line", _has_line(lines62, "DRM "), false)
	check_true("62 ends with final column", str(lines62[lines62.size() - 1]).begins_with("修正后"))
	check("62 empty target → no lines",
		app62._combat_modifier_lines("", ids62, pv62, true).size(), 0)
	check("62 empty preview → no lines",
		app62._combat_modifier_lines(nato_hex62, ids62, {}, true).size(), 0)

	# 位移拆段：任一有格内位移的格，格内地形行必须出现
	var hex_shift62 := ""
	for hx in app62.state.hexes.keys():
		if int(app62.state.defender_shift(str(hx))) != 0:
			hex_shift62 = str(hx)
			break
	check_true("62 finds a hex with in-hex shift", hex_shift62 != "")
	if hex_shift62 != "":
		var sh := int(app62.state.defender_shift(hex_shift62))
		var lines_shift: Array = app62._combat_modifier_lines(
			hex_shift62, ids62, {"attack": 4.0, "shift": sh, "column": 2}, true)
		check_true("62 in-hex terrain line", _has_line(lines_shift, "格内地形 · "))
		check_true("62 in-hex terrain line carries shift word",
			_has_line(lines_shift, app62._shift_paren(sh)))
		# 还没勾单位时的地形卡：表位不空着，先报格内地形；勾上单位后由完整预判接管。
		app62._show_assign_terrain_card(hex_shift62)
		await process_frame
		check_true("assign-only card visible", app62.preview_card.visible)
		check("assign-only atk placeholder", app62.preview_atk.text, "—")
		# 战雾：指派阶段不给战力比，只给守方顶层那一个单位。
		check("assign-only odds is fog", app62.preview_odds.text, "战雾")
		check_true("assign-only def placeholder", app62.preview_def.text == "—")
		check_true("assign-only body lists terrain",
			str(app62.preview_body.text).find("格内地形 · ") >= 0)
		check_true("assign-only body names defender top",
			str(app62.preview_body.text).find("守方顶层 · ") >= 0)
		check_true("assign-only note asks to pick units",
			app62.preview_crt_note.text.find("勾选单位") >= 0)
		# 战雾清单：地形/格边/不退/DRM 照写，战力比（修正后列）不写。
		var fog_lines: Array = app62._combat_modifier_lines(
			hex_shift62, ids62, {"attack": 4.0, "shift": sh, "column": 2}, true, true)
		check_true("fog first line = defender top",
			str(fog_lines[0]).begins_with("守方顶层 · "))
		check("fog hides final column", _has_line(fog_lines, "修正后"), false)
		check_true("fog keeps terrain lines", _has_line(fog_lines, "格内地形 · "))
		var fog_card_pv := {"attack": 4.0, "defense": 9.0, "shift": sh, "column": 2}
		app62._show_assign_fog_card(hex_shift62, fog_card_pv, ids62)
		await process_frame
		check("assign fog card · ratio hidden", app62.preview_odds.text, "战雾")
		check("assign fog card · defender strength hidden", app62.preview_def.text, "—")
		check("assign fog card · grid hidden", app62.preview_crt_grid.visible, false)
		check_true("assign fog card · note explains fog",
			app62.preview_crt_note.text.find("战雾") >= 0)
		check_true("assign fog card · no ratio in body",
			str(app62.preview_body.text).find("修正后") < 0)
		check_true("assign fog card · own strength kept",
			str(app62.preview_body.text).find("攻方战力 4.0") >= 0)

	# ---------------- 1945（2d6 传统 CRT，带 DRM） ----------------
	var app45 = await _boot(packed, "iron-curtain", "10.1")
	check_true("app booted (IC 10.1)", app45.state != null)
	check("era is 1945", app45.state.profile.era() <= app45.state.profile.era_split(), true)
	check("shift paren · 1945 left", app45._shift_paren(-1), "（左移 1）")

	var wp45 := _units_of(app45, "wp")
	var nato_hex45 := _first_hex_held_by(app45, "nato")
	var ids45: Array = [wp45[0]] if not wp45.is_empty() else []
	check_true("45 has WP units", not wp45.is_empty())
	check_true("45 has a NATO-held hex", nato_hex45 != "")
	if not wp45.is_empty() and nato_hex45 != "":
		var parts: Dictionary = app45.state.profile.combat_drm_parts(
			app45.state, nato_hex45, ids45)
		check_true("45 drm parts not empty", not parts.is_empty())
		check_true("45 drm parts has drm", parts.has("drm"))
		check_true("45 drm parts has defender_oos", parts.has("defender_oos"))
		check_true("45 drm parts has attacker_oos", parts.has("attacker_oos"))
		check("45 drm parts == combat_roll_modifier_at",
			int(parts.get("drm", 0)),
			int(app45.state.profile.combat_roll_modifier_at(app45.state, nato_hex45, ids45)))
		var lines45: Array = app45._combat_modifier_lines(
			nato_hex45, ids45, {"attack": 6.0, "defense": 4.0, "shift": 0, "column": 2}, true)
		check_true("45 has DRM line", _has_line(lines45, "DRM "))
		check_true("45 DRM line names supply", _has_line(lines45, "补给"))
		# 印刷远小于合成 attack → 走「印刷 → 修正后」那一支
		check_true("45 shows printed → effective", _has_line(lines45, " → 修正后 "))

	print("TOTAL PASS=%d FAIL=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)

