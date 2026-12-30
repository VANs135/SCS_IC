extends SceneTree

## Iron Curtain 批次 94 · 盘面填色三档（柔和 / 清晰 / 浓显）从四合一搬进来：
##  - AppSettings：fill_style 写进 settings.cfg 的 [board] 段，读回 / 非法值回默认 / 重置回清晰；
##  - Board：FILL_STYLES 数值表 + fill_style 覆盖字段（空串跟随设置），
##    fill_alpha() 基准 × boost 封顶 0.85、fill_edge_alpha()/fill_edge_width()，
##    一档统管可移动范围、可放增援格、撤离格、撤退/推进落点；
##  - 设置页：盘面填色行三档分段按钮 FillStyle_soft/clear/bold，选档落盘，重置文案带填色。
## 运行：godot --headless --path . --script tests/test_ic_fill_style.gd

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


func _run() -> void:
	var old_path := AppSettings.settings_path
	var old_style := AppSettings.fill_style
	var tmp := "user://test_fill_style_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	AppSettings.settings_path = tmp

	# ---------------- 1) AppSettings 落盘 ----------------
	AppSettings.set_fill_style("bold")
	check("saved style", AppSettings.fill_style, "bold")
	var cfg := ConfigFile.new()
	check("cfg load", cfg.load(tmp), OK)
	check("cfg board/fill_style", str(cfg.get_value("board", "fill_style", "")), "bold")
	AppSettings.fill_style = "soft"
	AppSettings.load_settings()
	check("reload keeps bold", AppSettings.fill_style, "bold")
	AppSettings.set_fill_style("没有这一档")
	check("unknown style falls back to clear", AppSettings.fill_style, "clear")
	AppSettings.set_fill_style("soft")
	AppSettings.reset()
	check("reset restores clear", AppSettings.fill_style, "clear")

	# ---------------- 2) Board 档位换算 ----------------
	var board = load("res://scripts/ui/board.gd").new()
	check_true("board has FILL_STYLES table", board.FILL_STYLES.has("clear"))
	check("board follows settings", board.fill_style_key(), "clear")
	# 基准 0.2：soft 1.25 → 0.25；clear 1.9 → 0.38；bold 2.6 → 0.52
	check("clear alpha", snappedf(board.fill_alpha(0.2), 0.01), 0.38)
	check("clear edge", [board.fill_edge_alpha(), board.fill_edge_width()], [0.85, 1.6])
	board.fill_style = "soft"
	check("soft keys off the settings", board.fill_style_key(), "soft")
	check("soft alpha", snappedf(board.fill_alpha(0.2), 0.01), 0.25)
	check("soft draws no edge", [board.fill_edge_alpha(), board.fill_edge_width()], [0.0, 0.0])
	board.fill_style = "bold"
	check("bold alpha", snappedf(board.fill_alpha(0.2), 0.01), 0.52)
	check("bold edge", [board.fill_edge_alpha(), board.fill_edge_width()], [1.0, 2.4])
	check("alpha is capped at 0.85", board.fill_alpha(0.5), 0.85)
	board.fill_style = "乱填"
	check("explicit junk falls back to settings", board.fill_style_key(), "clear")
	board.free()

	# ---------------- 3) 设置页三档分段 ----------------
	AppSettings.settings_path = tmp
	AppSettings.set_fill_style("clear")
	var home = load("res://home.tscn").instantiate()
	root.add_child(home)
	await process_frame
	home._goto("settings")
	await process_frame
	await process_frame
	for key in ["soft", "clear", "bold"]:
		check_true("settings shows FillStyle_%s" % key,
			home.page_root.find_child("FillStyle_" + key, true, false) != null)
	check_true("settings row named 盘面填色",
		_find_text(home.page_root, "盘面填色"))
	check_true("reset note mentions fill style",
		_find_text(home.page_root, "填色回清晰"))
	AppSettings.set_fill_style("bold")
	await process_frame
	home._render()
	await process_frame
	check("settings page survives a style change", home.page, "settings")
	AppSettings.load_settings()
	check("chosen style survives reload", AppSettings.fill_style, "bold")
	home.queue_free()

	# ---------------- 4) 盘面接上 reinf_hexes ----------------
	AppSettings.set_fill_style("clear")
	var app = load("res://main.tscn").instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.1"
	app.game_mode = "SOLO"
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	app._refresh()
	await process_frame
	check_true("board present", app.board != null)
	check_true("board has reinf_hexes", app.board.reinf_hexes is Array)
	check("no reinf selection → no amber hexes", app.board.reinf_hexes.size(), 0)
	check("board fill style keys off settings", app.board.fill_style_key(), "clear")
	AppSettings.set_fill_style("bold")
	check("style change is live on the board", app.board.fill_style_key(), "bold")
	app.queue_free()

	AppSettings.settings_path = old_path
	AppSettings.fill_style = old_style
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	print("TOTAL PASS=%d FAIL=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _find_text(node: Node, needle: String) -> bool:
	if node is Label and str((node as Label).text).find(needle) >= 0:
		return true
	for c in node.get_children():
		if _find_text(c, needle):
			return true
	return false
