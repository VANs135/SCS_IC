extends SceneTree

## 盘面格号小窗：第一行 格号 + 地名，第二行 最不利地形名；中文地形名表；
## IC 的取数口径（格内二值防御方地形，按年代选战斗表）；悬停跟随、离开收起。

const HexTip = preload("res://scripts/ui/hex_tip.gd")
const TerrainNames = preload("res://scripts/core/terrain_names.gd")

var fails := 0
var passes := 0


func check(label: String, ok: bool) -> void:
	if ok:
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label)


func _init() -> void:
	call_deferred("_run")


func _settle(n := 6) -> void:
	for i in n:
		await process_frame


func _json(path: String):
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	return JSON.parse_string(f.get_as_text())


func _load(sid: String) -> GameState:
	var gs := GameState.new()
	gs.load_work("iron-curtain", sid)
	return gs


func _run() -> void:
	# ---------------------------------------------------------------- 中文地形名
	var map: Dictionary = _json("res://data/works/ic/map.json")
	var hexes: Dictionary = map.get("hexes", {})
	var missing: Array = []
	var seen := {}
	for key in hexes.keys():
		var cell: Dictionary = hexes.get(key, {})
		for t in cell.get("terrains", []):
			var name := str(t)
			if seen.has(name):
				continue
			seen[name] = true
			if TerrainNames.zh(name) == name:
				missing.append(name)
	check("IC 地图地形名都有中文（漏 %s）" % ",".join(missing), missing.is_empty())
	check("开阔地统一叫法", TerrainNames.zh("Open") == "开阔地" and TerrainNames.zh("Clear") == "开阔地")
	check("未收录地形名原样返回", TerrainNames.zh("Bogus") == "Bogus")

	# ---------------------------------------------------------------- 取最不利地形（作品口径）
	var open_city := ""
	for hx in hexes.keys():
		var names: Array = hexes[hx].get("terrains", [])
		if names == ["Open", "City"] and bool(hexes[hx].get("playable", false)):
			open_city = str(hx)
			break
	check("找到 开阔+城市 格", open_city != "")
	var gs45 := _load("10.1")
	var gs62 := _load("10.7")
	if open_city != "":
		check("1945 本 Open+City 取城市", TerrainNames.zh(gs45.hex_worst_terrain(open_city)) == "城市")
		check("62-89 本 Open+City 取城市", TerrainNames.zh(gs62.hex_worst_terrain(open_city)) == "城市")
	check("柏林（森林+开阔+主要城市）取主要城市",
		TerrainNames.zh(gs45.hex_worst_terrain("39.10")) == "主要城市")
	# 纯开阔地
	var pure_open := ""
	for hx in gs62.hexes.keys():
		var names: Array = gs62.terrain_names(hx)
		if names.size() == 1 and str(names[0]) == "Open" and bool(gs62.hexes[hx].get("playable", false)):
			pure_open = str(hx)
			break
	check("找到纯开阔地格", pure_open != "")
	if pure_open != "":
		check("纯开阔地取开阔地", TerrainNames.zh(gs62.hex_worst_terrain(pure_open)) == "开阔地")
	# 一格多地形并列时取更具体的（地图库把 settle 排在 natural 之后）
	var forest_city := ""
	for hx in gs62.hexes.keys():
		var names: Array = gs62.terrain_names(hx)
		if names.has("Forest") and names.has("City"):
			forest_city = str(hx)
			break
	check("找到 森林+城市 格", forest_city != "")
	if forest_city != "":
		check("森林+城市 取城市", TerrainNames.zh(gs62.hex_worst_terrain(forest_city)) == "城市")

	# ---------------------------------------------------------------- 小窗布局
	var tip = HexTip.new()
	root.add_child(tip)
	await _settle(2)
	tip.set_content("39.10", "Berlin", "主要城市")
	await _settle(2)
	check("格号在前", tip._coord_label.text == "39.10" and tip._row.get_child(0) == tip._coord_label)
	check("地名在后", tip._name_label.text == "Berlin" and tip._row.get_child(1) == tip._name_label)
	check("地形行在第二行", tip._terrain_label.text == "主要城市" and tip._box.get_child(1) == tip._terrain_label)
	var two_line_h: float = tip.size.y
	check("两行有正高度", two_line_h > 0.0)

	tip.set_content("39.10", "Berlin", "")
	await _settle(2)
	check("无地形时收起地形行", not tip._terrain_label.visible)
	check("无地形时小窗变矮", tip.size.y < two_line_h)

	tip.set_content("39.10", "", "开阔地")
	await _settle(2)
	check("没有地名时只留格号与地形", not tip._name_label.visible and tip._terrain_label.visible)
	check("紧凑：单行内容不留大边距", tip.size.x <= 120.0 and tip.size.y <= 40.0)
	tip.queue_free()
	await _settle(2)

	# ---------------------------------------------------------------- 接到真实盘面
	var a = load("res://main.tscn").instantiate()
	a.work_id = "iron-curtain"
	a.scenario_id = "10.1"
	a.game_mode = "SOLO"
	a.player_side = "nato"
	a.game_seed = 1945
	root.add_child(a)
	await _settle(8)
	if a.state != null:
		a._set_hex_tip_text("39.10")
		await _settle(1)
		check("盘面柏林小窗写「主要城市」", a._hex_tip._terrain_label.text == "主要城市")
		check("盘面小窗第一行是格号", a._hex_tip._coord_label.text == "39.10")
		check("盘面小窗地名在后", a._hex_tip._name_label.text == "Berlin")
		a._hide_hex_tip()
		a._on_hex_hovered("39.10")
		await _settle(1)
		check("悬停不弹小窗（仍然只在点击时弹）", not a._hex_tip.visible)
		a._on_hex_clicked_tip("39.10")
		await _settle(1)
		check("点击后弹出小窗", a._hex_tip.visible)
		check("点击小窗写地形名", a._hex_tip._terrain_label.text == "主要城市")
		a._hide_hex_tip()
		await _settle(1)
		check("收起后小窗不可见", not a._hex_tip.visible)
	else:
		check("盘面已装配", false)
	a.queue_free()
	await _settle(2)

	print("IC HEX TIP  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
