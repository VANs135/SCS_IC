extends SceneTree

## UI-ISO-1（批次43 窗口隔离）：本机固定席位不随 active_side 切视角；PVE/联机/热座三条路径分开。
## SOLO/同机热座也按视角方隔离：窗口/控件只给当前行动方，对手方的不画也不可操作。

var fails := 0


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	check("shell loaded", app.state != null, true)

	app.state.active_side = "soviet"

	# SOLO：没有固定席位，跟随行动方；窗口也只给视角方（同联机席位口径）。
	app.game_mode = "SOLO"
	app.local_side = ""
	check("solo follows the active side", app._viewer_side(), "soviet")
	check("solo sees own side", app._side_can_see("soviet"), true)
	check("solo cannot see the opponent side", app._side_can_see("axis"), false)
	check("solo operates own side", app._ic_side_operable("soviet"), true)
	check("solo cannot operate the opponent side", app._ic_side_operable("axis"), false)
	check("undeclared side stays hidden", app._side_can_see(""), false)

	# 同机 PVP：也是热座，仍跟随行动方，同样按视角方隔离。
	app.game_mode = "PVP"
	app.local_side = ""
	check("hot-seat PVP follows the active side", app._viewer_side(), "soviet")
	check("hot-seat PVP sees own side", app._side_can_see("soviet"), true)
	check("hot-seat PVP cannot see the opponent side", app._side_can_see("axis"), false)

	# 联机固定席位：行动方推进时，本机席仍看本机席。
	app.local_side = "axis"
	check("networked seat keeps its own view", app._viewer_side(), "axis")
	check("networked seat can see its own side", app._side_can_see("axis"), true)
	check("networked seat cannot see the opponent side", app._side_can_see("soviet"), false)
	check("networked seat operates only its own side", app._ic_side_operable("soviet"), false)

	# PVE：local_side 不覆盖玩家席，观察方始终是玩家。
	app.game_mode = "PVE"
	app.player_side = "soviet"
	app.ai_side = "axis"
	check("PVE keeps the human viewer", app._viewer_side(), "soviet")
	check("PVE human side is visible", app._side_can_see("soviet"), true)
	check("PVE AI side stays private", app._side_can_see("axis"), false)

	print("UI SIDE ISOLATION fails=%d" % fails)
	quit(1 if fails > 0 else 0)
