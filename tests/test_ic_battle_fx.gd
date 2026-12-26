extends SceneTree

## Iron Curtain 战斗特效去四作皮肤验收（第十批 C-1）：
##  - battle_fx.gd 不再按作品切皮（_work_key / heavy / insair / rosair / afbair 已删）；
##  - trigger_air 按 IC 阵营选机种：NATO → typhoon，WP → il2，场景 kind = airstrike；
##  - 拆分空袭（breakdown）只扫射不投弹；普通空袭 1 弹 8 扫；音效线索随拆分子收窄。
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

	fx.trigger_air({"side": "nato", "target": "30.0", "result": {}})
	var s_nato := _scene(fx)
	check("NATO 空袭 kind", str(s_nato.get("kind", "")), "airstrike")
	check("NATO 空袭机种", str(s_nato.get("plane", "")), "typhoon")
	check("NATO 普通空袭时长", float(s_nato.get("dur", 0.0)), 4.4)

	fx.trigger_air({"side": "wp", "target": "30.0", "result": {}})
	var s_wp := _scene(fx)
	check("WP 空袭 kind", str(s_wp.get("kind", "")), "airstrike")
	check("WP 空袭机种", str(s_wp.get("plane", "")), "il2")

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
	check("NATO 引擎音轨", int(c_nato[0].get("n", 0)), 24)
	check("WP 引擎音轨", int(c_wp[0].get("n", 0)), 25)

	fx.reset()
	b.queue_free()
	print("IC BATTLE FX  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)