extends SceneTree

## Iron Curtain 作品选项窗验收（批次 5 收尾 · 9.1 / 2.3b UI 入口）：
##  - 底栏「作品选项」按钮只在带选项钩子的作品（IC profile）出现；
##  - 点开 → 9.1 历史 POMCUS 开关按钮在「关 ↔ 开」之间切换 profile.pomcus_enabled；
##  - 2.3b 候选逐枚列在窗里，点按钮在「进盒 ↔ 普通增援」之间切换 profile.special_choice；
##  - 非 IC 作品（FJ）不出现该按钮、窗也不显。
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


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.5"
	app.game_mode = "SOLO"
	app.game_seed = 20261226
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	app._refresh()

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

	# 9.1 开关：关 → 开 → 关
	app.ic_opt_pomcus_btn.pressed.emit()
	check("IC: pressing 9.1 toggle turns pomcus on", prof.pomcus_enabled, true)
	check_true("IC: 9.1 button text flips to 开", app.ic_opt_pomcus_btn.text.contains("开"))
	check("IC: 9.1 on → 194 (IC5709) pinned to Pirmasens 22.30",
		str(prof._pomcus_hexes().get("IC5709", "")), "22.30")
	app.ic_opt_pomcus_btn.pressed.emit()
	check("IC: pressing 9.1 toggle again turns pomcus off", prof.pomcus_enabled, false)

	# 2.3b 候选：列表与候选数一致，点一枚按钮切换预设
	var cands: Array = prof.special_candidates()
	check_true("IC: 10.5 has 2.3b candidates", cands.size() > 0)
	check("IC: options list shows every 2.3b candidate", app.ic_opt_list.get_child_count(), cands.size())
	var first: Dictionary = cands[0]
	var uid := str(first.get("unitId", ""))
	check("2.3b: default choice is box", str(first.get("choice", "")), "box")
	var row: Node = app.ic_opt_list.get_child(0)
	check_true("2.3b: candidate row carries a choice button", row.get_child_count() >= 2)
	var b: Button = row.get_child(1)
	check("2.3b: choice button starts 进盒", b.text, "进盒")
	b.pressed.emit()
	check("2.3b: pressing the choice button sets regular", prof.special_choice_of(uid), "regular")
	check("2.3b: profile preset recorded", str(prof.special_choice.get(uid, "")), "regular")
	check_true("2.3b: button text flips to 普通增援",
		(app.ic_opt_list.get_child(0).get_child(1) as Button).text == "普通增援")
	(app.ic_opt_list.get_child(0).get_child(1) as Button).pressed.emit()
	check("2.3b: pressing it again goes back to box", prof.special_choice_of(uid), "box")
	check("2.3b: preset cleared back to box", str(prof.special_choice.get(uid, "box")), "box")

	# 关窗
	app.ic_opt_btn.pressed.emit()
	check_true("IC: clicking the tool button again hides the window", not app.ic_opt_window.visible)

	# 非 IC 作品（FJ）：按钮不显、窗不显
	root.remove_child(app)
	app.queue_free()
	await process_frame
	var app2 = packed.instantiate()
	app2.work_id = "fallschirmjaeger"
	app2.game_mode = "SOLO"
	app2.game_seed = 20261226
	root.add_child(app2)
	await process_frame
	await process_frame
	await process_frame
	app2._refresh()
	check_true("FJ: '作品选项' button stays hidden", app2.ic_opt_btn != null and not app2.ic_opt_btn.visible)
	check_true("FJ: options window stays hidden", not app2.ic_opt_window.visible)
	check_true("FJ: _ic_opt_mod() is null", app2._ic_opt_mod() == null)

	print("IC OPTIONS UI  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)