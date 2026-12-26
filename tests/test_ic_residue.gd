extends SceneTree

## 第十二批残壳防回潮：旧空中阶段 air_planner / 防空窗 / FJ·INS 战斗特效残壳不得再出现。
## 只反射脚本方法表，不启动盘面。
## 运行：godot --headless --path . --script tests/test_ic_residue.gd

var fails := 0
var passes := 0


func _methods(path: String) -> Dictionary:
	var scr = load(path)
	var out := {}
	if scr == null:
		return out
	for m in scr.get_script_method_list():
		out[str(m.get("name", ""))] = true
	return out


func _check_absent(tag: String, methods: Dictionary, names: Array) -> void:
	for n in names:
		if methods.has(str(n)):
			fails += 1
			print("FAIL  %s 仍有死方法 %s" % [tag, str(n)])
		else:
			passes += 1


func _check_present(tag: String, methods: Dictionary, names: Array) -> void:
	for n in names:
		if methods.has(str(n)):
			passes += 1
		else:
			fails += 1
			print("FAIL  %s 缺活方法 %s" % [tag, str(n)])


func _initialize() -> void:
	var app := _methods("res://scripts/app.gd")
	_check_absent("app.gd", app, [
		"_planned_air_controller", "_staff_auto_air_pending", "_staff_auto_answer_air",
		"_build_air_aa_window", "_queue_ai_aa_answer", "_answer_ai_aa", "_aa_points_line",
		"_refresh_air_aa_window", "_aa_place_window", "_aa_gun_tile", "_aa_tile_style",
		"_aa_pending_controls", "_on_aa_gun_hex", "_aa_toggle_gun", "_aa_update_fire",
		"_sync_aa_highlight"])
	_check_present("app.gd", app, [
		"_build_track_links", "_build_air_pick", "_build_air_split", "_build_airbox_window",
		"_build_spec_window", "_build_land_window", "_on_fx_event"])

	var sai := _methods("res://scripts/ai/simple_ai.gd")
	_check_absent("simple_ai.gd", sai, [
		"_air_planner", "_air_phase_owned", "_step_planned_air", "_answer_air_pending",
		"_pick_aa_hex", "_planned_air_target_pool"])
	_check_present("simple_ai.gd", sai, ["_step_air", "_step_air_war", "_step_barrage", "_step_special_munitions"])

	var tai := _methods("res://scripts/ai/tactical_ai.gd")
	_check_absent("tactical_ai.gd", tai, [
		"_planned_air_target_pool", "_answer_air_pending", "_pick_terrain_loss_unit", "_pick_drop_option"])
	_check_present("tactical_ai.gd", tai, ["_step_air", "_air_target_hex"])

	var cmd := _methods("res://scripts/ai/ai_commander.gd")
	_check_absent("ai_commander.gd", cmd, ["answer_air_pending"])
	_check_present("ai_commander.gd", cmd, ["choose_advance_units", "step", "report"])

	var desk := _methods("res://scripts/ai/ai_command_desk.gd")
	_check_absent("ai_command_desk.gd", desk, ["_advice_airdrop", "_air_planner_of"])
	_check_present("ai_command_desk.gd", desk, ["_advice_barrage", "_advice_reinforcement"])

	var ms := _methods("res://scripts/net/match_session.gd")
	_check_absent("match_session.gd", ms, ["_ai_air_pending_beat"])
	_check_present("match_session.gd", ms, ["_ai_setup_beat", "_ai_answer_beat"])

	var board := _methods("res://scripts/ui/board.gd")
	_check_absent("board.gd", board, ["_draw_para_markers", "_draw_aa_markers"])
	_check_present("board.gd", board, ["_draw_work_markers", "_draw_edge_image_markers"])

	var fx := _methods("res://scripts/ui/battle_fx.gd")
	# trigger_landing 已是 IC 两栖登陆活入口（app.gd _on_fx_event "landing" → trigger_landing），不再列为死方法。
	_check_absent("battle_fx.gd", fx, [
		"trigger_aa", "_fj_fx_kind", "_fj_plane_kind", "_fj_cfg",
		"_fj_impact_t", "_fj_cues", "_fj_air_geom", "_draw_fj_strafe", "_draw_fj_bomber",
		"_draw_aa", "_aa_spec", "_aa_target_at", "_aa_plane_pos", "_air_self_fly_at",
		"_marker_slot", "_make_para_drop", "_para_state", "_draw_para", "_draw_glider",
		"_draw_ju52land", "_draw_seaplane", "_draw_stuka", "_draw_level_bomber",
		"_draw_arrive", "is_para_marker_hidden"])
	_check_present("battle_fx.gd", fx, [
		"trigger_combat", "trigger_barrage", "trigger_air", "trigger_eliminated",
		"trigger_advance", "on_march_start", "on_march_end", "_draw_fire", "_draw_arty",
		"_draw_rocket", "_draw_shipgun", "_draw_shatter", "_draw_advance", "_build_air",
		"_cues_for"])

	print("IC RESIDUE  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)