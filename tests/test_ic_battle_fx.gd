extends SceneTree

## Iron Curtain 战斗特效去四作皮肤验收（第十批 C-1）：
##  - battle_fx.gd 不再按作品切皮（_work_key / heavy / insair / rosair / afbair 已删）；
##  - trigger_air 按 IC 阵营选机种：NATO → typhoon，WP → il2，场景 kind = airstrike；
##  - 拆分空袭（breakdown）只扫射不投弹；普通空袭 1 弹 8 扫；音效线索随拆分子收窄。
##  - 第十二批 C-3：trigger_aa / _fj_* / _draw_aa 等 FJ·INS 残壳已删，DUR / AIR_TEX 只留 IC 项。
##  - 两栖登陆：DUR["landing"]=6.4，trigger_landing 为 IC 活入口（登陆艇抢滩 + 算子下船）。
## 运行：godot --headless --path . --script tests/test_ic_battle_fx.gd

var fails := 0
var passes := 0


class StubBoard extends Control:
	var state = null


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _scene(fx: BattleFx) -> Dictionary:
	return fx._scenes[fx._scenes.size() - 1] if fx._scenes.size() > 0 else {}


func _initialize() -> void:
	var b := StubBoard.new()
	root.add_child(b)
	var fx := BattleFx.new()
	b.add_child(fx)
	fx.setup(b)
	check_true("不再有 _work_key()", not fx.has_method("_work_key"))
	check_true("不再有 trigger_air_batch_fj()", not fx.has_method("trigger_air_batch_fj"))
	check_true("不再有 _draw_heavy()", not fx.has_method("_draw_heavy"))
	check_true("DUR 无四作皮肤项", not BattleFx.DUR.has("heavy") and not BattleFx.DUR.has("insair") \
		and not BattleFx.DUR.has("rosair") and not BattleFx.DUR.has("afbair"))
	check("DUR airstrike 4.4", float(BattleFx.DUR.get("airstrike", 0.0)), 4.4)

	# 第十二批 C-3：FJ/INS 残壳清理后，DUR / AIR_TEX 只留 IC 用到的项，死入口不再存在。
	var want_dur := ["fire", "arty", "rocket", "airstrike", "shipgun", "shatter", "advance",
		"offmap_arty", "nuke", "chem", "landing"]
	var dur_ok: bool = BattleFx.DUR.size() == want_dur.size()
	for k in want_dur:
		dur_ok = dur_ok and BattleFx.DUR.has(k)
	check_true("DUR 含 IC 十一项（含核/化打击与两栖登陆）", dur_ok)
	check("DUR landing 6.4", float(BattleFx.DUR.get("landing", 0.0)), 6.4)
	for gone in ["para", "glider", "stuka", "he111", "ju88", "ju52land", "seaplane",
			"fokker_cv", "fokker_cx", "fokker_tv", "blenheim", "fokker_dxxi",
			"aa1", "aa2", "aa3", "shipaa", "arrive"]:
		if BattleFx.DUR.has(gone):
			fails += 1
			print("FAIL  DUR 仍有残项 ", gone)
		else:
			passes += 1
	check("AIR_TEX 只剩 il2/typhoon", BattleFx.AIR_TEX.keys().size() == 2 \
		and BattleFx.AIR_TEX.has("il2") and BattleFx.AIR_TEX.has("typhoon"), true)
	for dead in ["trigger_aa", "_fj_fx_kind", "_fj_plane_kind", "_fj_cfg",
			"_fj_impact_t", "_fj_cues", "_fj_air_geom", "_draw_fj_strafe", "_draw_fj_bomber",
			"_draw_aa", "_aa_spec", "_aa_target_at", "_aa_plane_pos", "_air_self_fly_at",
			"_marker_slot", "_make_para_drop", "_para_state", "_draw_para", "_draw_glider",
			"_draw_ju52land", "_draw_seaplane", "_draw_stuka", "_draw_level_bomber",
			"_draw_arrive", "is_para_marker_hidden"]:
		check_true("不再有 %s()" % dead, not fx.has_method(dead))
	check_true("空袭/炮击/交火/挺进/行军/登陆走活入口", fx.has_method("trigger_combat") \
		and fx.has_method("trigger_barrage") and fx.has_method("trigger_air") \
		and fx.has_method("trigger_eliminated") and fx.has_method("trigger_advance") \
		and fx.has_method("trigger_landing") \
		and fx.has_method("on_march_start") and fx.has_method("on_march_end"))

	fx.trigger_air({"side": "nato", "target": "30.0", "result": {}})
	var s_nato := _scene(fx)
	check("NATO 空袭 kind", str(s_nato.get("kind", "")), "airstrike")
	check("NATO 无型号时按喷气默认机", str(s_nato.get("plane", "")), "ic:f4")
	check("NATO 普通空袭时长", float(s_nato.get("dur", 0.0)), 4.4)

	fx.trigger_air({"side": "wp", "target": "30.0", "result": {}})
	var s_wp := _scene(fx)
	check("WP 空袭 kind", str(s_wp.get("kind", "")), "airstrike")
	check("WP 无型号时按喷气默认机", str(s_wp.get("plane", "")), "ic:mig21")

	# 带型号时按型号出机模（喷气走 IcAirArt，1945 活塞机走既有贴图）
	fx.trigger_air({"side": "wp", "target": "30.0", "model": "Su-25"})
	check("型号 Su-25", str(_scene(fx).get("plane", "")), "ic:su25")
	fx.trigger_air({"side": "nato", "target": "30.0", "model": "A-10"})
	check("型号 A-10", str(_scene(fx).get("plane", "")), "ic:a10")
	fx.trigger_air({"side": "nato", "target": "30.0", "model": "P-47", "era": 1945})
	check("1945 活塞机也走统一矢量机模", str(_scene(fx).get("plane", "")), "ic:p47")

	fx.trigger_air({"side": "wp", "target": "30.0", "result": {"breakdown": true}})
	var s_bd := _scene(fx)
	check_true("拆分空袭标 breakdown", bool(s_bd.get("breakdown", false)))

	# 普通空袭：1 弹 + 8 扫；拆分空袭：不投弹 + 12 扫
	fx._build_air(s_nato)
	check("普通空袭投弹数", (s_nato.get("bombs", []) as Array).size(), 1)
	check("普通空袭扫射数", (s_nato.get("strafes", []) as Array).size(), 8)
	check_true("普通空袭有命中时刻", fx._impact_at(s_nato) > 0.0)
	fx._build_air(s_bd)
	check("拆分空袭不投弹", (s_bd.get("bombs", []) as Array).size(), 0)
	check("拆分空袭扫射数", (s_bd.get("strafes", []) as Array).size(), 12)
	check_true("拆分空袭有命中时刻", fx._impact_at(s_bd) > 0.0)

	# 音效线索：普通 4 条（含炸弹命中），拆分 2 条；引擎音轨随 il2 / 台风区分。
	var c_nato: Array = fx._cues_for("airstrike", s_nato)
	var c_wp: Array = fx._cues_for("airstrike", s_wp)
	var c_bd: Array = fx._cues_for("airstrike", s_bd)
	check("NATO 线索条数", c_nato.size(), 4)
	check("WP 线索条数", c_wp.size(), 4)
	check("拆分线索条数", c_bd.size(), 2)
	check("NATO 引擎音轨", int(c_nato[0].get("n", 0)), 41)
	check("WP 引擎音轨", int(c_wp[0].get("n", 0)), 41)
	fx.trigger_air({"side": "wp", "target": "30.0", "model": "IL-2", "era": 1945})
	var c_prop: Array = fx._cues_for("airstrike", _scene(fx))
	check("活塞机仍用二战引擎音轨", int(c_prop[0].get("n", 0)), 25)

	fx.reset()
	b.queue_free()
	print("IC BATTLE FX  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)