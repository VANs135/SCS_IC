extends SceneTree

## Iron Curtain 印面盒/轨标记联动验收（6.0b / 6.1 / 3.2 / 7.3d）：
##  - map_boxes.json 四轨槽位 + markers.json 贴图 → profile.map_box_marks(state)；
##  - 回合标记按 Run-Up / War 面与 runup_turn / war_turn 落格（不用引擎回合号）；
##  - 开战（紧张度骰到 5）→ 紧张度标记落 War Outbreak 格、回合标记翻 War 面回 Turn 1；
##  - 天气骰 / 空优判定后标记落对应格；
##  - 盘面 counter_textures 装到标记贴图，board 重算标记，点回合格命中印面真实格位。
## 运行：godot --headless --path . --script tests/test_ic_map_tracks.gd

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
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _load(sid: String, dice: Array = []) -> DiceState:
	var gs := DiceState.new()
	gs.dice = dice.duplicate()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _mark(marks: Array, box: String) -> Dictionary:
	for m in marks:
		if m is Dictionary and str(m.get("box", "")) == box:
			return m
	return {}


func _centers(d: Dictionary) -> String:
	var c = d.get("center", Vector2.ZERO)
	return "%d,%d" % [int(round(c.x)), int(round(c.y))]


func _rects(d: Dictionary) -> String:
	var r: Rect2 = d.get("rect", Rect2())
	return "%d,%d,%d,%d" % [int(round(r.position.x)), int(round(r.position.y)),
		int(round(r.end.x)), int(round(r.end.y))]


func _markers_json() -> Dictionary:
	var raw := FileAccess.get_file_as_string("res://data/works/ic/markers.json")
	var data = JSON.parse_string(raw)
	return data if data is Dictionary else {}


## 期望贴图从 markers.json（pieces / faces）取，免得测试里手抄文件名。
func _face_of(entry: String, face: String) -> String:
	for p in _markers_json().get("pieces", []):
		if not (p is Dictionary) or str(p.get("marker_type", "")) != "turn":
			continue
		if str(p.get("entry", "")) != entry:
			continue
		var faces = p.get("faces", {})
		return str(faces.get(face, "")) if faces is Dictionary else ""
	return ""


func _piece_image(mtype: String) -> String:
	for p in _markers_json().get("pieces", []):
		if p is Dictionary and str(p.get("marker_type", "")) == mtype:
			return str(p.get("image", ""))
	return ""


func _init() -> void:
	call_deferred("_run")


func _check_invariants(tag: String, marks: Array) -> void:
	# 四轨都在；贴图文件在库；标记中心在槽框内、边长不溢出槽框。
	check(tag + " 四轨标记齐全", marks.size(), 4)
	for box in ["TURN", "TENSION", "WEATHER", "AIRSUP"]:
		var m := _mark(marks, box)
		check_true(tag + " " + box + " 存在", not m.is_empty())
		if m.is_empty():
			continue
		var img := str(m.get("image", ""))
		check_true(tag + " " + box + " 贴图在库 " + img,
			img != "" and FileAccess.file_exists("res://assets/counters/ic/markers/" + img))
		var r: Rect2 = m.get("rect", Rect2())
		var c: Vector2 = m.get("center", Vector2(-1, -1))
		check_true(tag + " " + box + " 中心在槽框内", r.has_point(c))
		var side := float(m.get("size", 0.0))
		check_true(tag + " " + box + " 标记不溢出槽框",
			side > 40.0 and side <= minf(r.size.x, r.size.y) + 0.01)


func _run() -> void:
	# ---------------- 1) 开局（10.1 · era 1945）：Run-Up 第 1 回合，四轨初始位
	var gs := _load("10.1")
	var prof = gs.profile
	check("10.1 mode=runup", str(prof.get("mode")), "runup")
	var marks: Array = prof.map_box_marks(gs)
	_check_invariants("开局", marks)
	check("开局 TURN 槽=1", str(_mark(marks, "TURN").get("slot", "")), "1")
	check("开局 TURN 面=Run-Up", str(_mark(marks, "TURN").get("image", "")), _face_of("1945", "runUp"))
	check("开局 TURN 中心", _centers(_mark(marks, "TURN")), "97,5484")
	check("开局 TENSION 槽=0", str(_mark(marks, "TENSION").get("slot", "")), "0")
	check("开局 TENSION 中心", _centers(_mark(marks, "TENSION")), "2904,183")
	check("开局 TENSION 贴图", str(_mark(marks, "TENSION").get("image", "")), _piece_image("tension"))
	check("开局 WEATHER 槽=FAIR", str(_mark(marks, "WEATHER").get("slot", "")), "FAIR")
	check("开局 WEATHER 中心", _centers(_mark(marks, "WEATHER")), "3483,591")
	check("开局 WEATHER 贴图", str(_mark(marks, "WEATHER").get("image", "")), _piece_image("weather"))
	check("开局 AIRSUP 槽=ENTIRELY CONTESTED", str(_mark(marks, "AIRSUP").get("slot", "")), "ENTIRELY CONTESTED")
	check("开局 AIRSUP 中心", _centers(_mark(marks, "AIRSUP")), "731,1005")
	check("开局 AIRSUP 贴图", str(_mark(marks, "AIRSUP").get("image", "")), _piece_image("air_superiority"))
	for box in ["TURN", "TENSION", "WEATHER", "AIRSUP"]:
		check("开局 " + box + " 高亮当前槽", bool(_mark(marks, box).get("highlight", false)), true)

	# ---------------- 2) 状态变化 → 标记跟到新槽位（纯状态映射）
	prof.runup_turn = 4
	marks = prof.map_box_marks(gs)
	check("Run-Up 4 TURN 槽=4", str(_mark(marks, "TURN").get("slot", "")), "4")
	check("Run-Up 4 TURN 中心", _centers(_mark(marks, "TURN")), "475,5484")
	check("Run-Up 4 仍 Run-Up 面", str(_mark(marks, "TURN").get("image", "")), _face_of("1945", "runUp"))
	prof.runup_turn = 1

	prof.tension = 3
	marks = prof.map_box_marks(gs)
	check("紧张度 3 TENSION 槽=3", str(_mark(marks, "TENSION").get("slot", "")), "3")
	check("紧张度 3 TENSION 中心", _centers(_mark(marks, "TENSION")), "3244,183")
	check("紧张度 3 TENSION 框", _rects(_mark(marks, "TENSION")), "3197,150,3292,216")
	prof.tension = 5
	marks = prof.map_box_marks(gs)
	check("紧张度 5 TENSION 槽=5", str(_mark(marks, "TENSION").get("slot", "")), "5")
	check("紧张度 5 TENSION 中心", _centers(_mark(marks, "TENSION")), "3496,179")
	check("紧张度 5 框=War Outbreak", _rects(_mark(marks, "TENSION")), "3421,105,3572,253")
	prof.tension = 0

	prof.weather_state = "Soup"
	check("Soup WEATHER 槽=SOUP", str(_mark(prof.map_box_marks(gs), "WEATHER").get("slot", "")), "SOUP")
	check("Soup WEATHER 中心", _centers(_mark(prof.map_box_marks(gs), "WEATHER")), "3370,591")
	prof.weather_state = "Fair"

	var air_want := {
		0: ["WP SUPERIORITY", "444,1005"],
		1: ["WP CONTROL", "589,1005"],
		2: ["ENTIRELY CONTESTED", "731,1005"],
		3: ["NATO CONTROL", "875,1005"],
		4: ["NATO SUPERIORITY", "1020,1005"],
	}
	for i in air_want:
		prof.air_sup_idx = int(i)
		var am := _mark(prof.map_box_marks(gs), "AIRSUP")
		check("空优 %d 槽" % int(i), str(am.get("slot", "")), air_want[i][0])
		check("空优 %d 中心" % int(i), _centers(am), air_want[i][1])
	prof.air_sup_idx = 2

	# ---------------- 3) 6.3 开战：紧张度骰把紧张度推到 5 → 立刻转 War（10.3 · era 1962）
	var gs3 := _load("10.3", [2])
	var prof3 = gs3.profile
	check("10.3 era=1962", prof3.era(), 1962)
	prof3.tension = 4
	var first_side := str(gs3.scenario.get("firstSide", "nato"))
	var second_side := "wp" if first_side == "nato" else "nato"
	prof3.on_player_turn_end(gs3, second_side)
	check("开战 mode=war", str(prof3.get("mode")), "war")
	check("开战 tension=5", int(prof3.tension), 5)
	check("开战 war_turn=1", int(prof3.war_turn), 1)
	marks = prof3.map_box_marks(gs3)
	_check_invariants("开战", marks)
	check("开战回合标记翻 War 面", str(_mark(marks, "TURN").get("image", "")), _face_of("1962", "war"))
	check("开战回合格回 1", str(_mark(marks, "TURN").get("slot", "")), "1")
	check("开战紧张度标记落 War Outbreak", str(_mark(marks, "TENSION").get("slot", "")), "5")

	# 战争回合落格用 war_turn（不是引擎 state.turn）
	prof3.war_turn = 5
	gs3.turn = 2
	marks = prof3.map_box_marks(gs3)
	check("战争回合 5 用 war_turn 落格", str(_mark(marks, "TURN").get("slot", "")), "5")
	check("战争回合 5 中心", _centers(_mark(marks, "TURN")), "601,5484")
	# 轨上只印 1..10 格（1.2a 战争回合固定 10 格）：超过夹在末格
	prof3.war_turn = 14
	check("战争回合超 10 夹到 10", str(_mark(prof3.map_box_marks(gs3), "TURN").get("slot", "")), "10")

	# 回合格号 → 引擎回合号（点回合格看援军）
	prof3.mode = "war"
	prof3.war_turn = 3
	gs3.turn = 5  # epoch = 5 - 3 + 1 = 3
	check("回合格 1 → 引擎回合 3", int(prof3.engine_turn_for_record_slot(1, gs3)), 3)
	check("回合格 4 → 引擎回合 6", int(prof3.engine_turn_for_record_slot(4, gs3)), 6)
	prof3.mode = "runup"
	check("Run-Up 格号=引擎回合", int(prof3.engine_turn_for_record_slot(2, gs3)), 2)

	# ---------------- 4) 3.2 天气骰 → 天气标记
	prof3.mode = "war"
	prof3.war_turn = 1
	prof3.tension = 5
	gs3.dice = [1]
	gs3.cursor = 0
	prof3.on_turn_begin(gs3)
	check("天气骰 1 → Soup", str(prof3.weather_state), "Soup")
	check("Soup 落 SOUP 格", str(_mark(prof3.map_box_marks(gs3), "WEATHER").get("slot", "")), "SOUP")
	gs3.dice = [5]
	gs3.cursor = 0
	prof3.on_turn_begin(gs3)
	check("天气骰 5 → Fair", str(prof3.weather_state), "Fair")
	check("Fair 落 FAIR 格", str(_mark(prof3.map_box_marks(gs3), "WEATHER").get("slot", "")), "FAIR")

	# ---------------- 5) 7.3d 空优判定 → 空优标记
	prof3.airwar.stage = prof3.airwar.STAGE_SUPERIORITY
	gs3.dice = [6, 6]
	gs3.cursor = 0
	var res: Dictionary = prof3.air_resolve_superiority(gs3)
	check_true("空优判定 ok", bool(res.get("ok", false)))
	check("2d6=12 → NATO SUPERIORITY", str(_mark(prof3.map_box_marks(gs3), "AIRSUP").get("slot", "")), "NATO SUPERIORITY")
	check("空优 NATO SUPERIORITY 中心", _centers(_mark(prof3.map_box_marks(gs3), "AIRSUP")), "1020,1005")
	prof3.airwar.stage = prof3.airwar.STAGE_SUPERIORITY
	gs3.dice = [1, 1]
	gs3.cursor = 0
	prof3.air_resolve_superiority(gs3)
	check("2d6=2 → WP SUPERIORITY", str(_mark(prof3.map_box_marks(gs3), "AIRSUP").get("slot", "")), "WP SUPERIORITY")

	# ---------------- 6) 盘面：贴图装载 + 同步四轨 + 回合格命中印面真实格位
	var app = load("res://main.tscn").instantiate()
	app.work_id = WORK_ID
	app.scenario_id = "10.3"
	app.game_mode = "SOLO"
	app.game_seed = 20261226
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	check_true("app loaded", app.state != null and app.board != null)
	if app.state == null:
		print("IC MAP TRACKS  passes=%d  fails=%d" % [passes, fails])
		quit(1)
		return
	var b = app.board
	for img in [_piece_image("tension"), _piece_image("weather"), _piece_image("air_superiority"),
			_face_of("1962", "war"), _face_of("1962", "runUp")]:
		check_true("盘面贴图已装 " + img, b.counter_textures.has(img.get_basename()))
	app._refresh()
	check("盘面同步四轨标记", b.map_box_marks.size(), 4)
	check_true("盘面登记 TURN 盒标", b.has_map_box_mark("TURN"))
	check_true("不再回落旧阵营回合标记", app.turn_markers.is_empty())
	# 联动：改 state → board 重算 → 标记落新槽
	app.state.profile.tension = 4
	app.state.profile.weather_state = "Soup"
	app.state.profile.runup_turn = 2
	app._refresh()
	var bm: Array = b.map_box_marks
	check("盘面 TENSION 跟到 4", str(_mark(bm, "TENSION").get("slot", "")), "4")
	check("盘面 WEATHER 跟到 SOUP", str(_mark(bm, "WEATHER").get("slot", "")), "SOUP")
	check("盘面 TURN 跟到 2", str(_mark(bm, "TURN").get("slot", "")), "2")
	# 点 TURN 轨第 3 格：几何与印面标定一致（113×160、格距 126，不盖印面原数字）
	var tt: Dictionary = app.state.profile.turn_track()
	check("turn_track x=41", float(tt.get("x", 0)), 41.0)
	check("turn_track y=5404", float(tt.get("y", 0)), 5404.0)
	check("turn_track 格宽 113", float(tt.get("cell_w", 0)), 113.0)
	check("turn_track 格高 160", float(tt.get("cell_h", 0)), 160.0)
	check("turn_track 不盖原印刷", bool(tt.get("reinf_band", true)), false)
	check("点印面第 3 格命中 3", int(b.pick_track_turn(b.map_to_screen(Vector2(349, 5484)))), 3)
	check("点印面第 10 格命中 10", int(b.pick_track_turn(b.map_to_screen(Vector2(1232, 5484)))), 10)
	app.queue_free()
	await process_frame
	print("IC MAP TRACKS  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)