extends SceneTree

## Iron Curtain 作品选项窗验收（批次 5 收尾 · 9.1 / 2.3b UI 入口）：
##  - 底栏「作品选项」按钮只在带选项钩子的作品（IC profile）出现；
##  - 点开 → 9.1 历史 POMCUS 开关按钮在「关 ↔ 开」之间切换 profile.pomcus_enabled；
##  - 2.3b 候选逐枚列在窗里，点按钮在「进盒 ↔ 普通增援」之间切换 profile.special_choice；
##  - 仅含 IC 一本，不再有「非 IC 作品不出现按钮」的跨作品用例。
##  - review 修正：撤回不回滚选项；1945（无站点）禁用 9.1；已到达候选置灰；
##    PVE 过滤对手方候选；联机客席无入口；选项窗与回合援军窗互斥；标题通用。
## 运行：godot --headless --path . --script tests/test_ic_options_ui.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


## 候选行的切换按钮：行内控件顺序不再固定（批次60 在按钮前插了算子图缩略），按类型找。
func _row_btn(row: Node) -> Button:
	for c in row.get_children():
		if c is Button:
			return c
	return null


## 候选格本身就是算子图（PanelContainer + TextureRect），点图即切换。
func _row_tile(cell: Node) -> Control:
	if cell.get_child_count() < 1:
		return null
	var c: Node = cell.get_child(0)
	return c as Control if c is PanelContainer else null


## 候选格里的算子图缩略有真图，不是空格子。
func _row_has_art(cell: Node) -> bool:
	var tile := _row_tile(cell)
	if tile == null:
		return false
	for c in tile.get_children():
		if c is TextureRect and (c as TextureRect).texture != null:
			return true
	return false


## 模拟左键点击算子图格（走真实的 gui_input 通道）。
func _click(tile: Control) -> void:
	if tile == null:
		return
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	tile.gui_input.emit(ev)


## 候选格数：清单里只有一个 GridContainer，候选是它的子格。
func _cand_count(app) -> int:
	var list: Node = app.ic_opt_list
	if list.get_child_count() < 1:
		return 0
	var grid: Node = list.get_child(0)
	if grid is GridContainer:
		return grid.get_child_count()
	return 0


func _init() -> void:
	call_deferred("_run")


func _boot(packed, work_id: String, scenario_id: String, game_mode: String = "SOLO"):
	var app = packed.instantiate()
	app.work_id = work_id
	if scenario_id != "":
		app.scenario_id = scenario_id
	app.game_mode = game_mode
	app.game_seed = 20261226
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	app._refresh()
	return app


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = await _boot(packed, "iron-curtain", "10.5")

	var gs = app.state
	var prof = gs.profile if gs != null else null
	check_true("app: 10.5 loaded (IC profile)", prof != null and prof.has_method("special_candidates"))
	check_true("IC: bottom-bar '作品选项' button is shown", app.ic_opt_btn != null and app.ic_opt_btn.visible)
	check_true("IC: options window starts hidden", app.ic_opt_window != null and not app.ic_opt_window.visible)

	# 点底栏按钮 → 窗开
	app.ic_opt_btn.pressed.emit()
	check_true("IC: clicking the tool button opens the options window", app.ic_opt_window.visible)
	check("IC: 9.1 toggle starts off", prof.pomcus_enabled, false)
	check_true("IC: 9.1 button text reads 关",
		app.ic_opt_pomcus_btn.text.contains("9.1") and app.ic_opt_pomcus_btn.text.contains("关"))
	check("IC: 1983 has POMCUS stations → 9.1 enabled", app.ic_opt_pomcus_btn.disabled, false)
	check("IC: window title is the generic 作品选项（含备选初设）", app.ic_opt_title.text, "作品选项（9.1 · 2.3b · 备选初设）")

	# 9.1 开关：关 → 开 → 关
	app.ic_opt_pomcus_btn.pressed.emit()
	check("IC: pressing 9.1 toggle turns pomcus on", prof.pomcus_enabled, true)
	check_true("IC: 9.1 button text flips to 开", app.ic_opt_pomcus_btn.text.contains("开"))
	check("IC: 9.1 on → 194 (IC5709) pinned to Pirmasens 22.30",
		str(prof._pomcus_hexes().get("IC5709", "")), "22.30")
	app.ic_opt_pomcus_btn.pressed.emit()
	check("IC: pressing 9.1 toggle again turns pomcus off", prof.pomcus_enabled, false)

	# 勘误 S3 备选初设：10.5 有，默认关，点一下加 IC5660 到 27.28（与正式初设并存）
	check_true("alt setup: button shown on 10.5", app.ic_opt_alt_btn.visible)
	check_true("alt setup: button starts 关", app.ic_opt_alt_btn.text.contains("勘误 S3") and app.ic_opt_alt_btn.text.contains("关"))
	check("alt setup: unlocked at start", app.ic_opt_alt_btn.disabled, false)
	check("alt setup: starts off", prof.alternate_setup_enabled, false)
	app.ic_opt_alt_btn.pressed.emit()
	check("alt setup: click turns on", prof.alternate_setup_enabled, true)
	check("alt setup: IC5660 placed at 27.28", str(gs.unit_state.get("IC5660", {}).get("hex", "")), "27.28")
	check_true("alt setup: formal IC5722 kept", gs.hex_units("27.28").has("IC5722"))
	check_true("alt setup: button text flips to 开", app.ic_opt_alt_btn.text.contains("开"))
	app.ic_opt_alt_btn.pressed.emit()
	check("alt setup: click again turns off", prof.alternate_setup_enabled, false)
	check("alt setup: IC5660 removed", gs.unit_state.has("IC5660"), false)
	check_true("alt setup: formal IC5722 still at 27.28", gs.hex_units("27.28").has("IC5722"))

	# 2.3b 候选：平铺成算子图格，点算子即切换预设
	var cands: Array = prof.special_candidates()
	check_true("IC: 10.5 has 2.3b candidates", cands.size() > 0)
	var grid: Node = app.ic_opt_list.get_child(0)
	check("IC: options list shows every 2.3b candidate", grid.get_child_count(), cands.size())
	var first: Dictionary = cands[0]
	var uid := str(first.get("unitId", ""))
	check("2.3b: default choice is box", str(first.get("choice", "")), "box")
	check("2.3b: nobody has arrived yet at game start", bool(first.get("arrived", true)), false)
	var cell: Node = grid.get_child(0)
	var tile: Control = _row_tile(cell)
	check_true("2.3b: candidate cell carries a counter tile", tile != null)
	check_true("2.3b: candidate tile shows counter art", tile != null and _row_has_art(cell))
	check_true("2.3b: default reads 进盒", tile != null and tile.tooltip_text.contains("进盒"))
	_click(tile)
	check("2.3b: clicking the tile sets regular", prof.special_choice_of(uid), "regular")
	check("2.3b: profile preset recorded", str(prof.special_choice.get(uid, "")), "regular")
	check_true("2.3b: tile reads 普通增援 after the switch",
		_row_tile(app.ic_opt_list.get_child(0).get_child(0)).tooltip_text.contains("普通增援"))
	_click(_row_tile(app.ic_opt_list.get_child(0).get_child(0)))
	check("2.3b: clicking it again goes back to box", prof.special_choice_of(uid), "box")
	check("2.3b: preset cleared back to box", str(prof.special_choice.get(uid, "box")), "box")

	# review P2：撤回不能把刚设的选项一起回滚
	gs.push_undo("占位动作")
	app.ic_opt_sig = ""
	app._refresh()
	check("alt setup: button locked once an action happened", app.ic_opt_alt_btn.disabled, true)
	check_true("alt setup: locked label shown", app.ic_opt_alt_btn.text.contains("锁定"))
	app.ic_opt_alt_btn.pressed.emit()
	check("alt setup: pressing locked button does not enable it", prof.alternate_setup_enabled, false)
	app.ic_opt_pomcus_btn.pressed.emit()
	_click(_row_tile(app.ic_opt_list.get_child(0).get_child(0)))
	check("undo: precondition — 9.1 on", prof.pomcus_enabled, true)
	check("undo: precondition — first candidate regular", prof.special_choice_of(uid), "regular")
	gs.undo()
	app.ic_opt_sig = ""
	app._refresh()
	check("undo: 9.1 toggle survives undo (not rolled back by snapshot)", prof.pomcus_enabled, true)
	check("undo: 2.3b preset survives undo", prof.special_choice_of(uid), "regular")
	check_true("undo: 9.1 button text stays 开 after undo", app.ic_opt_pomcus_btn.text.contains("开"))
	check_true("undo: alt setup button unlocked again after undo to pre-game", not app.ic_opt_alt_btn.disabled)
	# 复位：关 9.1、候选回进盒
	app.ic_opt_pomcus_btn.pressed.emit()
	_click(_row_tile(app.ic_opt_list.get_child(0).get_child(0)))
	check("undo: reset back to off/box", "%s/%s" % [prof.pomcus_enabled, prof.special_choice_of(uid)], "false/box")

	# review P3-2：已到达的候选置灰、点了也不再改预设
	prof.arrival_done["war|2|nato"] = true
	app.ic_opt_sig = ""
	app._refresh()
	var ab: Control = _row_tile(app.ic_opt_list.get_child(0).get_child(0))
	check_true("arrived: tile reads 已到达", ab.tooltip_text.contains("已到达"))
	_click(ab)
	check("arrived: clicking it does not change the preset", prof.special_choice_of(uid), "box")
	prof.arrival_done.erase("war|2|nato")
	app.ic_opt_sig = ""
	app._refresh()
	var ab2: Control = _row_tile(app.ic_opt_list.get_child(0).get_child(0))
	check_true("arrived: tile back to 进盒", ab2.tooltip_text.contains("进盒"))

	# review P3-3a：PVE 下对手方（AI）的候选不列入
	var n_all: int = cands.size()
	var n_nato := 0
	for c in cands:
		if str(c.get("side", "")) == "nato":
			n_nato += 1
	app.game_mode = "PVE"
	app.ai_side = "wp"
	check("PVE: _ic_opt_candidates keeps own side only", app._ic_opt_candidates(prof).size(), n_nato)
	check("PVE: human NATO still sees alt setup (AI is WP)", app._ic_opt_alt_visible(prof), true)
	app.ai_side = "nato"
	check("PVE: alt setup hidden when AI is NATO", app._ic_opt_alt_visible(prof), false)
	app.ai_side = "wp"
	app.ic_opt_sig = ""
	app._refresh_ic_opt_window()
	check("PVE: options list drops the AI side's candidates", _cand_count(app), n_nato)
	app.game_mode = "SOLO"
	app.ai_side = ""
	app.ic_opt_sig = ""
	app._refresh_ic_opt_window()
	check("SOLO: options list shows both sides again", _cand_count(app), n_all)

	# 联机：选项由裁判校验下发，各席在联机下保留入口但只能看/改本方候选。
	app.net_guest = RefCounted.new()
	app.local_side = "nato"
	check_true("NET guest: _ic_opt_mod() keeps options hook", app._ic_opt_mod() != null)
	var net_cands: Array = app._ic_opt_candidates(prof)
	var net_all_nato := true
	for c in net_cands:
		if str((c as Dictionary).get("side", "")) != "nato":
			net_all_nato = false
	check("NET: options list only shows own side candidates", net_all_nato, true)
	app.local_side = "wp"
	check("NET: alt setup hidden when local seat is WP and alt is NATO", app._ic_opt_alt_visible(prof), false)
	# 联机 UI 同单机：POMCUS 按钮对非北约席位保留但置灰，直接调用无效
	app._fill_ic_opt_window(prof)
	check("NET: WP seat sees POMCUS button disabled", app.ic_opt_pomcus_btn.disabled, true)
	var pomcus_before := bool(prof.pomcus_enabled)
	app._ic_opt_toggle_pomcus()
	check("NET: WP direct POMCUS call no-op", bool(prof.pomcus_enabled), pomcus_before)
	app.local_side = "nato"
	app._fill_ic_opt_window(prof)
	check("NET: NATO seat sees POMCUS button enabled", app.ic_opt_pomcus_btn.disabled, false)
	app.local_side = "wp"
	app.net_guest = null
	app.local_side = ""
	check_true("NET guest: host/solo still has the options hook", app._ic_opt_mod() != null)

	# 关窗
	app.ic_opt_btn.pressed.emit()
	check_true("IC: clicking the tool button again hides the window", not app.ic_opt_window.visible)

	# review P3-4：选项窗与回合援军窗同占右上，互斥显示
	app.track_window.visible = true
	app.ic_opt_btn.pressed.emit()
	check_true("overlap: opening options closes the track window", not app.track_window.visible)
	check_true("overlap: options window is open", app.ic_opt_window.visible)
	app._open_track_window(1, {"nato_units": ["IC5761"]})
	check_true("overlap: opening the track window closes options", not app.ic_opt_window.visible)
	check_true("overlap: track window is shown", app.track_window.visible)
	app.track_window.visible = false

	# review P3-1：1945 剧本（10.1）无 POMCUS 站点 → 9.1 按钮禁用、点了也不生效
	root.remove_child(app)
	app.queue_free()
	await process_frame
	var app3 = await _boot(packed, "iron-curtain", "10.1")
	var prof3 = app3.state.profile
	check("1945: pomcus_available() is false", prof3.pomcus_available(), false)
	check_true("1945: 作品选项 button still shown (title + 2.3b note)", app3.ic_opt_btn.visible)
	app3.ic_opt_btn.pressed.emit()
	check("1945: options window opens", app3.ic_opt_window.visible, true)
	check("1945: 9.1 button disabled (no POMCUS stations this era)", app3.ic_opt_pomcus_btn.disabled, true)
	check_true("1945: 9.1 button text reads 不适用", app3.ic_opt_pomcus_btn.text.contains("不适用"))
	check("1945: no alternate setup button", app3.ic_opt_alt_btn.visible, false)
	check("1945: title keeps the plain options title", app3.ic_opt_title.text, "作品选项（9.1 · 2.3b）")
	app3.ic_opt_pomcus_btn.pressed.emit()
	check("1945: pressing the disabled 9.1 button keeps pomcus off", prof3.pomcus_enabled, false)
	check("1945: 10.1 has no 2.3b candidates → single note label", app3.ic_opt_list.get_child_count(), 1)

	print("IC OPTIONS UI  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)