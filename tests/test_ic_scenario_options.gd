extends SceneTree

## 批次73/75：可选规则（IC 6.0 全面奇袭 / 9.1 历史 POMCUS / 勘误 S3 备选初设）在**剧本开始前**定。
##  - 作品层给清单：6.0 全面奇袭是所有剧本通用项（跳过整段 Run-Up）；9.1 按年代（1945 两本无站点）；
##    勘误 S3 备选初设只在 1983 两本；目录层把清单透传给剧本页；
##  - 剧本页简报正下方画「可选规则」条：每类一个勾选格，默认不勾（＝不启用），点一下即勾，
##    状态按 work|sid 记住；勾选随开局交给盘面；
##  - 盘面装配完一次性落地：勾 9.1 → US/CA 改在点名格入场；勾备选初设 → 加单位、正式初设保留；
##  - 联机只由房主（裁判）落地，客机不吃本机菜单的勾选。
## 运行：godot --headless --path . --script res://tests/test_ic_scenario_options.gd

const WORK_ID := "iron-curtain"
const HomeScene := "res://home.tscn"
const WorkCatalog = preload("res://scripts/core/work_catalog.gd")
const DirectMatch = preload("res://scripts/net/direct_match.gd")

var passes := 0
var fails := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _collect_labels(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is Label:
			out.append((c as Label).text)
		_collect_labels(c, out)


func _all_text(node: Node) -> String:
	var labels: Array = []
	_collect_labels(node, labels)
	return "\n".join(labels)


func _init() -> void:
	call_deferred("_run")


func _boot(packed, scenario_id: String, options: Dictionary = {}, mode: String = "SOLO"):
	var app = packed.instantiate()
	app.work_id = WORK_ID
	app.scenario_id = scenario_id
	app.game_mode = mode
	app.game_seed = 20261229
	app.scenario_options = options
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	return app


func _ids(sd: Dictionary) -> Array:
	var out: Array = []
	for it in sd.get("optionals", []):
		out.append(str((it as Dictionary).get("id", "")))
	return out


func _run() -> void:
	var packed = load("res://main.tscn")

	# 1) 作品层/目录层：哪本剧本有哪些可选规则
	var work: Dictionary = WorkCatalog.entry(WORK_ID)
	var scens: Array = work.get("scenarios", [])
	check("scenario count", scens.size(), 8)
	var by_id := {}
	for s in scens:
		by_id[str((s as Dictionary).get("id", ""))] = s
	check("1945 · 10.1 offers the universal total surprise", _ids(by_id["10.1"]), ["total_surprise"])
	check("1945 · 10.2 offers the universal total surprise", _ids(by_id["10.2"]), ["total_surprise"])
	check("1962 · 10.3 offers 9.1 + total surprise", _ids(by_id["10.3"]), ["pomcus", "total_surprise"])
	check("1975 · 10.4 offers 9.1 + total surprise", _ids(by_id["10.4"]), ["pomcus", "total_surprise"])
	check("1983 · 10.5 offers 9.1 + alternate setup + total surprise",
		_ids(by_id["10.5"]), ["pomcus", "alt_setup", "total_surprise"])
	check("1983 · 10.6 offers 9.1 + alternate setup + total surprise",
		_ids(by_id["10.6"]), ["pomcus", "alt_setup", "total_surprise"])
	check("1989 · 10.7 offers 9.1 + total surprise", _ids(by_id["10.7"]), ["pomcus", "total_surprise"])
	check("1989 · 10.8 offers 9.1 + total surprise", _ids(by_id["10.8"]), ["pomcus", "total_surprise"])
	var pom_lbl := str((by_id["10.8"].get("optionals", [])[0] as Dictionary).get("label", ""))
	check_true("9.1 label names the era", pom_lbl.contains("9.1") and pom_lbl.contains("1989"))
	var ts_lbl := str((by_id["10.1"].get("optionals", [])[0] as Dictionary).get("label", ""))
	check_true("6.0 chip is named total surprise", ts_lbl.contains("6.0") and ts_lbl.contains("全面奇袭"))
	var all_off := true
	for sid in ["10.1", "10.3", "10.5", "10.7"]:
		for it in by_id[sid].get("optionals", []):
			if bool((it as Dictionary).get("default", true)):
				all_off = false
	check("every optional defaults to off", all_off, true)

	# 2) 剧本页：可选规则条 + 勾选记忆 + 开局交出去的勾选表
	var home = load(HomeScene).instantiate()
	root.add_child(home)
	await process_frame
	await process_frame
	home._select_work(WORK_ID)
	await process_frame
	home._on_scenario_pick("10.8", null)
	await process_frame
	var page_text := _all_text(home.page_root)
	check_true("scenario page draws the 可选规则 bar", page_text.contains("可选规则"))
	check_true("scenario page lists the 9.1 row", page_text.contains("9.1 历史 POMCUS（1989）"))
	check_true("scenario page lists the 6.0 row", page_text.contains("6.0 全面奇袭"))
	check("untouched scenario hands over all-off",
		home._scenario_options_for(WORK_ID, "10.8"), {"pomcus": false, "total_surprise": false})
	home._toggle_scenario_option(by_id["10.8"], "pomcus")
	await process_frame
	check("ticking the box hands over pomcus on",
		home._scenario_options_for(WORK_ID, "10.8"), {"pomcus": true, "total_surprise": false})
	home._on_scenario_pick("10.3", null)
	await process_frame
	check("tick is remembered per scenario",
		home._scenario_options_for(WORK_ID, "10.8"), {"pomcus": true, "total_surprise": false})
	check("another scenario starts untouched",
		home._scenario_options_for(WORK_ID, "10.3"), {"pomcus": false, "total_surprise": false})
	home._on_scenario_pick("10.1", null)
	await process_frame
	check_true("1945 scenario draws the universal 可选规则 chip",
		_all_text(home.page_root).contains("6.0 全面奇袭"))
	check("1945 hands over the universal table", home._scenario_options_for(WORK_ID, "10.1"),
		{"total_surprise": false})
	# 批次75：勾选条在标题栏右侧（y<40），不再占简报下方那一行。
	check_true("option bar host sits in the header band",
		is_instance_valid(home.scenario_option_host)
			and home.scenario_option_host.position.y < 40.0
			and home.scenario_option_host.position.x > 300.0)
	var chip_y := -1.0
	for c in home.scenario_option_host.get_children():
		if c is Panel:
			chip_y = (c as Panel).position.y
	check_true("option chips stay inside the header band", chip_y >= 0.0 and chip_y < 34.0)
	home.queue_free()
	await process_frame

	# 3) 盘面：勾选落地（9.1 → US/CA 点名格；不勾 → 5.3b 原样）
	var app_off = await _boot(packed, "10.8")
	var prof_off = app_off.state.profile
	check("default start keeps 9.1 off", prof_off.pomcus_enabled, false)
	root.remove_child(app_off)
	app_off.queue_free()
	await process_frame
	var app_on = await _boot(packed, "10.8", {"pomcus": true})
	var prof_on = app_on.state.profile
	check("ticked 9.1 lands on the profile at start", prof_on.pomcus_enabled, true)
	check("1989 POMCUS table pins IC5709 to Pirmasens 22.30",
		str(prof_on._pomcus_hexes().get("IC5709", "")), "22.30")
	check("ticked 9.1 leaves 2.3b presets alone", prof_on.special_choice.size(), 0)

	# 4) 联机：客机不吃本机菜单的勾选，只认房主落地
	app_on.scenario_options = {"pomcus": true}
	prof_on.set_pomcus_enabled(false)
	app_on.net_guest = RefCounted.new()
	app_on._apply_scenario_options()
	check("guest does not apply the local menu tick", prof_on.pomcus_enabled, false)
	app_on.net_guest = null
	app_on._apply_scenario_options()
	check("host applies the tick", prof_on.pomcus_enabled, true)
	root.remove_child(app_on)
	app_on.queue_free()
	await process_frame

	# 5) 备选初设：勾 → 加 IC5660 到 27.28（正式初设 IC5722 保留）；不勾 → 不加
	var app_alt = await _boot(packed, "10.5", {"alt_setup": true})
	var prof_alt = app_alt.state.profile
	check("ticked alternate setup lands on the profile", prof_alt.alternate_setup_enabled, true)
	check("alternate unit IC5660 placed at 27.28",
		str(app_alt.state.unit_state.get("IC5660", {}).get("hex", "")), "27.28")
	check_true("formal setup IC5722 kept at 27.28", app_alt.state.hex_units("27.28").has("IC5722"))
	root.remove_child(app_alt)
	app_alt.queue_free()
	await process_frame
	var app_none = await _boot(packed, "10.5")
	check("unticked alternate setup stays off", app_none.state.profile.alternate_setup_enabled, false)
	check("unticked → IC5660 not on the board", app_none.state.unit_state.has("IC5660"), false)
	root.remove_child(app_none)
	app_none.queue_free()
	await process_frame

	# 6) 联机房主建局：勾选在建局那一刻就落地，开局快照（检查点 0）里也是勾定后的值
	var oh: Dictionary = DirectMatch.create_host(WORK_ID, "10.5", 20261229,
		{"a": "nato", "b": "wp"}, 0, "a", "user://net_matches_test73", "",
		{"pomcus": true, "alt_setup": true})
	check("host room is created", bool(oh.get("ok", false)), true)
	if bool(oh.get("ok", false)):
		var seat = oh.get("host")
		var session = seat.session
		check("room host applied 9.1 before snapshot", session.state.profile.pomcus_enabled, true)
		check("room host applied alternate setup before snapshot",
			session.state.profile.alternate_setup_enabled, true)
		var snap: Dictionary = session.snapshot()
		check("room snapshot carries the ticked 9.1 into work_state",
			bool((snap.get("state", {}).get("work_state", {}) as Dictionary)
				.get("pomcus_enabled", false)), true)
		if session.store != null:
			var ck: Dictionary = session.store._read_checkpoint()
			check("checkpoint 0 keeps the ticked 9.1",
				bool((ck.get("snapshot", {}).get("state", {}).get("work_state", {}) as Dictionary)
					.get("pomcus_enabled", false)), true)
		seat.host.stop()
		if seat.client != null and seat.client.has_method("leave"):
			seat.client.leave()
	await process_frame

	# 7) 6.0 全面奇袭：跳过整段 Run-Up，初设所在回合就是战争回合 1
	var app_ts = await _boot(packed, "10.1", {"total_surprise": true})
	var p_ts = app_ts.state.profile
	check("total surprise jumps straight to war", p_ts.mode, "war")
	check("total surprise starts at war turn 1", p_ts.war_turn, 1)
	check("war turn 1 is the setup turn", app_ts.state.turn, 1)
	check("war turns still span the cap",
		int(app_ts.state.scenario.get("lastTurn", 0)), int(p_ts.war_turn_cap()))
	var runup_left := 0
	for b in app_ts.state.due_reinforcements:
		if str((b as Dictionary).get("period", "war")) == "runup":
			runup_left += 1
	check("6.2b: no run-up batch stays queued", runup_left, 0)
	var first_war_turn := 0
	for b in app_ts.state.due_reinforcements:
		if str((b as Dictionary).get("period", "")) == "war":
			first_war_turn = int((b as Dictionary).get("turn", 0))
			break
	var first_war_pt := 0
	var raw_txt := FileAccess.get_file_as_string("res://data/works/ic/scenario_10_1.json")
	var raw_json = JSON.parse_string(raw_txt)
	if raw_json is Dictionary:
		for b in (raw_json as Dictionary).get("reinforcements", []):
			if b is Dictionary and str((b as Dictionary).get("period", "")) == "war":
				first_war_pt = int((b as Dictionary).get("periodTurn", 0))
				break
	check("war batches are retimed from war turn 1", first_war_turn, first_war_pt)
	check("phase list starts at the war sequence",
		app_ts.state.phase, app_ts.state.first_phase(app_ts.state.active_side))
	check("3.2 weather rolled for war turn 1", p_ts.weather_state != "", true)
	check("2.3b arrivals resolved instead of waiting", p_ts.special_pending.size(), 0)
	root.remove_child(app_ts)
	app_ts.queue_free()
	await process_frame
	var app_both = await _boot(packed, "10.7", {"pomcus": true, "total_surprise": true})
	check("ticked 9.1 still lands alongside total surprise",
		app_both.state.profile.pomcus_enabled, true)
	check("total surprise does not block 9.1 on the same start",
		app_both.state.profile.mode, "war")
	root.remove_child(app_both)
	app_both.queue_free()
	await process_frame
	var app_no_ts = await _boot(packed, "10.1")
	check("unticked total surprise keeps the run-up", app_no_ts.state.profile.mode, "runup")
	root.remove_child(app_no_ts)
	app_no_ts.queue_free()
	await process_frame

	print("IC SCENARIO OPTIONS  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
