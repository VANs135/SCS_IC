class_name IcProfile
extends WorkProfile

## Iron Curtain (SCS #23) work profile. Two eras (early postwar / 1962-1989) share one map
## and unit library but use different combat TEC/CRT. Only values and hooks that
## really differ from the SCS 1.8 baseline live here; scenario numbers and years
## come from the data pack, never hardcoded.
##
## IC-specific executors/windows: air war (7.3/7.4), nuclear/chemical (7.5),
## amphibious/airborne landings (7.6/2.3b), Run-Up (6.0e/f), category entry (5.3) and 9.1 POMCUS.

const WORK_ID := "iron-curtain"
const STACK_LIMIT := 2
## 3.1j：Elbe-Seitenkanal 在 1975 年及以后才存在（印面编码 Yellow）；此前整条运河不生效。
const ELBE_SEITENKANAL_MIN_YEAR := 1975
## 3.1j 运河格边（取自印刷地图黄色运河线，按格边对规范键）。
const ELBE_SEITENKANAL_EDGES := [
	"39.19|40.18", "40.18|40.19", "40.18|41.19",
	"41.19|42.18", "42.18|42.19", "42.18|43.19",
	"43.18|43.19", "43.19|44.18", "44.18|44.19",
]
const HexGridScript = preload("res://scripts/core/hexgrid.gd")
const IcTablesScript = preload("res://scripts/works/ic/tables.gd")
const IcRulesScript = preload("res://scripts/works/ic/rules.gd")
const IcAirWarScript = preload("res://scripts/works/ic/airwar.gd")
const IcMunitionsScript = preload("res://scripts/works/ic/munitions.gd")
const IcLandingsScript = preload("res://scripts/works/ic/landings.gd")
const IcRunUpScript = preload("res://scripts/works/ic/runup.gd")

var rules: IcRules
var airwar: RefCounted
var munitions: RefCounted
var landings: RefCounted
var runup: RefCounted
var tem: Dictionary = {}
var crt_box: Dictionary = {}
## 9.1 Historical POMCUS（可选）：pomcus.json 的内容 + 是否启用 + (uid → 指定 POMCUS 格) 缓存。
var pomcus: Dictionary = {}
var pomcus_enabled := false
var _pomcus_era := ""
var _pomcus_by_unit: Dictionary = {}
## 勘误 S3 备选初设（scenario.alternateSetup）：是否已启用；开局行动后锁定。
var alternate_setup_enabled := false
## 8.0 终局记账：NATO 崩溃是否发生、当次骰点/理由数/回合（work_state 快照，撤回同步）。
var collapsed := false
var collapse_turn := 0
var collapse_roll := 0
var collapse_reasons := 0
## Run-Up vs War mode and the four map tracks (work state, snapshotted).
var mode := "war"
var tension := 0
var air_sup_idx := 2
var weather_state := "Fair"
var runup_turn := 1
var war_turn := 0
## 印面盒/轨标定（data/works/ic/map_boxes.json，图像像素 3630×5610）：
## box_id → [{"slot", "rect": Rect2, "center": Vector2}]（按印面顺序）。
var map_boxes: Dictionary = {}
var _box_slots: Dictionary = {}
## 印面轨标记贴图（markers.json 的 pieces）：marker_type → image 文件名。
var _track_images: Dictionary = {}
## 回合标记：剧本年份 → {"war": 文件, "runUp": 文件}（5.0a 每年一枚，正反面分 Run-Up / War）。
var _turn_images: Dictionary = {}
## Forced per-unit loss protection for the 1962 three-roll CRT (combat only).
var _loss_plan: Dictionary = {}


func _init() -> void:
	work_id = WORK_ID
	data_dir = "res://data/works/ic/"
	map_image = "res://assets/map/ic.png"
	load_work(data_dir)
	default_scenario_id = str(work_data.get("defaultScenario", "")) \
			if FileAccess.file_exists(data_dir + "map.json") else ""
	rules = IcRulesScript.new()
	rules.load_all(data_dir)
	airwar = IcAirWarScript.new()
	airwar.rules = rules
	munitions = IcMunitionsScript.new()
	munitions.rules = rules
	landings = IcLandingsScript.new()
	landings.rules = rules
	runup = IcRunUpScript.new()
	runup.rules = rules
	tem = rules._read(data_dir, "tec.json")
	crt_box = rules._read(data_dir, "crt.json")
	pomcus = rules._read(data_dir, "pomcus.json")
	map_boxes = rules._read(data_dir, "map_boxes.json")
	_box_slots = _parse_box_slots(map_boxes)
	_load_track_marker_images()


func era() -> int:
	return int(scenario.get("era", 1962))


## Data-driven boundary between the early postwar era and the 1962-1989 era.
func era_split() -> int:
	return int(work_data.get("eraSplit", 0))


# ---------------------------------------------------------------- sides
func side_ids() -> Array:
	return ["nato", "wp"]


func side_name(side: String) -> String:
	if side == "nato":
		return "北约"
	if side == "wp":
		return "华约"
	return side


func side_color(side: String) -> Color:
	if side == "nato":
		return Color(0.20, 0.38, 0.66)
	if side == "wp":
		return Color(0.66, 0.22, 0.20)
	return super.side_color(side)


func vp_color(side: String) -> Color:
	if side == "nato":
		return Color(0.12, 0.36, 0.78)
	if side == "wp":
		return Color(0.78, 0.16, 0.16)
	return super.vp_color(side)


func default_player_side() -> String:
	return "nato"


func objective_side() -> String:
	# WP is the strategic attacker in most scenarios; NATO aggressor per 4.2.
	return "wp"


func setup_side_order() -> Array:
	return ["wp", "nato"]


# ---------------------------------------------------------------- stacking
func stacking_limit() -> int:
	return STACK_LIMIT


## 5.1a: Commando (printed `special_forces` subtype) and Air units are ignored
## for stacking; Air Assault counts normally.
func counts_for_stacking(udef: Dictionary) -> bool:
	var cls := str(udef.get("class", "")).to_lower()
	var typ := str(udef.get("type", "")).to_lower()
	if cls in ["air", "commando", "special_forces"] or typ in ["air", "commando", "sf"]:
		return false
	return true


## 5.1a: TWO Units plus ONE Attack Helicopter unit per hex.
func stacking_extra_slots(_side: String = "") -> int:
	return 1


func uses_stacking_extra_slot(udef: Dictionary) -> bool:
	var cls := str(udef.get("class", "")).to_lower()
	return cls == "aviation" and bool(udef.get("air_mobile", false))


## 5.1b: Reinforcements in their Entry locations ignore stacking entirely.
func reinforcement_entry_unlimited(_state, _side: String, _uid: String, _hx: String) -> bool:
	return true


func _has_settlement(h: Dictionary) -> bool:
	var settle = h.get("settle", "")
	return settle != null and str(settle) != ""


## 5.3a/b entry-location membership for one hex (no full-map scan).
func _country_of(state, hx: String) -> String:
	if state == null or not state.hexes.has(hx):
		return ""
	var raw := str((state.hexes[hx] as Dictionary).get("country", ""))
	# 3.1e：早期年代两本剧本全柏林为苏联领土，没有 West Berlin。
	if era() <= era_split() and raw == "West Berlin":
		return "East Germany"
	return raw


func _is_forbidden_country(state, hx: String) -> bool:
	# 3.1g：任何单位不得进入 Switzerland / Sweden 任意格。
	var c := _country_of(state, hx)
	return c == "Switzerland" or c == "Sweden"


func _is_entry_location_hex(state, side: String, nation: String, hx: String) -> bool:
	if state == null or not state.hexes.has(hx):
		return false
	var h: Dictionary = state.hexes[hx]
	if not bool(h.get("playable", true)):
		return false
	if _is_forbidden_country(state, hx):
		return false
	if not _entry_last_ok(state, side, hx):
		return false
	if side == "wp":
		if nation == "eg":
			return _country_of(state, hx) == "East Germany" and _has_settlement(h)
		for letter in state.entry_areas:
			var rec: Dictionary = state.entry_areas.get(letter, {})
			if str(rec.get("side", "")) != "wp":
				continue
			if state.entry_area_hexes(str(letter)).has(hx):
				return true
		return false
	match nation:
		"us", "ca":
			return int(h.get("pomcus", 0) or 0) == 1
		"uk":
			return int(h.get("port", 0) or 0) == 1
		"wg":
			return _country_of(state, hx) == "West Germany" and _has_settlement(h)
	return _country_of(state, hx) == str(HOME_COUNTRY.get(nation, ""))


## 5.1b: a placed reinforcement (flagged by the core) stays exempt while it sits
## in one of its Entry locations; it counts normally after moving out.
func unit_ignored_for_stacking(state, uid: String) -> bool:
	if state == null:
		return false
	var st: Dictionary = state.unit_state.get(uid, {})
	if st.is_empty() or not bool(st.get("reinforced", false)):
		return false
	var hx := str(st.get("hex", ""))
	if hx == "":
		return false
	var stored = st.get("entry_hexes", [])
	if stored is Array and (stored as Array).has(hx):
		return true
	var udef: Dictionary = state.unit_def(uid)
	return _is_entry_location_hex(state, str(udef.get("side", "")),
		str(udef.get("nation", "")).to_lower(), hx)


## 5.1c: tied strongest Attack Strength candidates; owner may pick which is top.
func unit_rule_actions(state, uid: String, _barrage_target: String, _barrage_picked: Array) -> Array:
	if state == null or uid == "":
		return []
	var side: String = str(state.unit_side(uid))
	if side != state.active_side or not state.is_alive(uid):
		return []
	var hx: String = str(state.unit_state.get(uid, {}).get("hex", ""))
	if hx == "" or not state.can_choose_stack_top(hx, side, uid):
		return []
	if state.stack_top(state.hex_units_side(hx, side)) == uid:
		return []
	return [{"id": "chooseStackTop", "uid": uid, "hex": hx, "label": "设为堆顶"}]


func apply_rule_action(state, action: Dictionary) -> bool:
	if state == null:
		return false
	if str(action.get("id", "")) != "chooseStackTop":
		return false
	var uid := str(action.get("uid", ""))
	if uid == "" or not state.is_alive(uid):
		return false
	var hx: String = str(state.unit_state.get(uid, {}).get("hex", ""))
	var side: String = str(state.unit_side(uid))
	if side != state.active_side or hx == "":
		return false
	return bool(state.set_stack_top(hx, side, uid))


# ---------------------------------------------------------------- phase flow
## 1.4 War Turn：Air & Special Asset Reinforcements（1.4）在回合开始那一刻到货，双方先把
## 空降/登陆算子的去向定完（2.3b），这两扇窗关掉之后才开空军指派窗；随后 Air War（双方共享，
## 挂在先手方那一段的开头）→ 该方玩家回合
## Ground Strikes / Movement / Combat / Exploitation / Reinforcements（增援在回合末，5.3）。
## 1.3 + R3 Run-Up：每回合增援在该回合 Movement 之前到位，只有这两段。
func phase_order(side: String) -> Array:
	if mode == "runup":
		return ["reinforcement", "movement"]
	var seq: Array = []
	if side == _first_side():
		seq.append("airWar")
		seq.append("specialMunitions")  # 1.4：空战之后、先手方 Landings/Ground Strikes 之前
	seq.append_array(["landings", "groundStrikes", "movement", "combat", "exploitation", "reinforcement"])
	return seq


func phase_enabled(_state, _side: String, id: String) -> bool:
	if mode == "runup":
		return id == "reinforcement" or id == "movement"
	return true


func phase_label(id: String) -> String:
	return super.phase_label(id)


## 7.3：空战四步（指派 → 空优 → 潜在损失检定 → 损失结算）走完才能进下一段；
## 7.4：一次空袭出击（含 x2 第二击的确认）没有收尾前，Ground Strikes 阶段不能结束。
func phase_end_block(state) -> String:
	# 2.3b：本回合到货的特殊资产必须在回合准备阶段就定去向（入盒 / 地面增援），不选不能过阶段。
	# 待选是「本回合准备阶段的事」，不按行动方切：双方到货在这一段一起问完，谁没定都不能往下走。
	if not special_pending.is_empty():
		var names: Array = []
		var own_only := true
		for e in special_pending:
			var sd := str((e as Dictionary).get("side", ""))
			if sd == "":
				continue
			if sd != str(state.active_side):
				own_only = false
			if not names.has(side_name(sd)):
				names.append(side_name(sd))
		if own_only:
			return "2.3b：先决定特殊资产到货去向（入盒 / 地面增援）"
		return "2.3b：%s 到货还得先定去向（入盒 / 地面增援）" % "、".join(names)
	if state.phase == state.Phase.AIR_WAR and airwar.stage != airwar.STAGE_DONE:
		return "空战未完成"
	if mode == "runup" and state.phase == state.Phase.MOVEMENT \
			and (runup.open_hex != "" or runup.pending_roll):
		return "6.0f：先掷续掷骰"
	if state.phase == state.Phase.SPECIAL_MUNITIONS and munitions.stage != "done":
		var cur: String = str(munitions.cur_side())
		return "特种弹药未收尾：%s 时段" % side_name(cur)
	if state.phase == state.Phase.GROUND_STRIKES and airwar.strike_active():
		return "空袭进行中"
	return ""


func default_weather() -> String:
	# IC 3.2 天气（晴朗 Fair / 浓雾 Soup）只影响空军与空降，地面结算固定按 Clear 走；
	# 顶栏时间/天气芯片读下面的 time_label/time_tooltip/time_lines 显示当前天气与效果。
	return "clear"


func has_weather() -> bool:
	return false


## 3.2 当前天气的中文名：Fair 晴朗 / Soup 浓雾。
func weather_label() -> String:
	return "浓雾" if weather_state == "Soup" else "晴朗"


func time_label(state) -> String:
	var wx := weather_label()
	if mode == "runup":
		return "Run-Up %d · 紧张度 %d · 天气 %s" % [runup_turn, tension, wx]
	var cap: int = int(airwar.war_turn_cap())
	if cap > 0:
		return "战争回合 %d/%d · 天气 %s" % [war_turn, cap, wx]
	return "战争回合 %d · 天气 %s" % [war_turn, wx]


## 3.2 天气芯片悬停提示：一行说清当前天气的生效面。
func time_tooltip(_state) -> String:
	if weather_state == "Soup":
		return "3.2 天气：浓雾 Soup（仅带 W 的全天候飞机可用、不得空降）；点击查看影响"
	return "3.2 天气：晴朗 Fair（全部空军可用、允许空降）；点击查看影响"


## 3.2 天气芯片点开的说明行（只列当前天气与效果，不设按钮）。
func time_lines(_state) -> Array:
	var lines: Array = []
	if weather_state == "Soup":
		lines.append("3.2 天气：浓雾 Soup（仅带 W 全天候机可用，不得空降）")
	else:
		lines.append("3.2 天气：晴朗 Fair（全部空军可用，允许空降）")
	if mode == "runup":
		lines.append("Run-Up 不掷天气，按剧本初值；开战后每回合掷 1 骰")
	lines.append("每战争回合开始掷 1 骰：1–2 浓雾，3–6 晴朗")
	lines.append("不影响空中机动、两栖登陆、地面部队、战斗与核化打击")
	return lines


# ---------------------------------------------------------------- scenario / turns
func on_scenario_start(state) -> void:
	_loss_plan.clear()
	tension = 0
	air_sup_idx = 2
	weather_state = "Fair"
	# 批次 5 的运行态（2.3b 二选一 / 到达账 / 9.1 开关）不跨局残留：同一 profile 重开新局时清零。
	special_choice.clear()
	special_arrived.clear()
	special_pending.clear()
	arrival_done.clear()
	pomcus_enabled = false
	alternate_setup_enabled = false
	collapsed = false
	collapse_turn = 0
	collapse_roll = 0
	collapse_reasons = 0
	# 1.3：Run-Up 回合从第 1 回合起（紧张度从 0 起，6.1）。
	runup_turn = 1
	war_turn = 1
	# 6.0 / 1.2a：所有剧本都从 Run-Up 开局（紧张度 0）；开战（6.3）时才切到 war。
	mode = "runup"
	if state != null:
		state.weather = "clear"
	# 7.3 / 2.3: air units start in their side's Available Box (from scenario airUnits).
	airwar.setup(scenario)
	weather_state = airwar.weather
	air_sup_idx = airwar.sup_idx
	# 7.5: Nuke / Chem marker inventory from the scenario's Special Assets Boxes.
	munitions.setup(scenario)
	# 2.3b / 7.6: the box also holds the landing units (Airborne / Marine / Commando).
	landings.setup(state)
	# 4.3e / 6.0e: the scenario's Run Up parameters (double MA, continuation die).
	runup.setup(state)


## 1.4 / 3.2 / 7.3e / 2.3b: at the start of every War Turn the Weather Phase
## rolls one die, recovering air units return, and both sides may assign anew.
func on_turn_begin(state) -> void:
	if mode != "war":
		return
	var w: Dictionary = airwar.roll_weather(state)
	weather_state = str(w.get("weather", "Fair"))
	state.log_event("战争回合 %d 天气：%s（骰 %d）" % [
		war_turn, "浓雾 Soup" if weather_state == "Soup" else "晴朗 Fair", int(w.get("roll", 0))])
	state.push_notice("天气骰 %d → %s" % [int(w.get("roll", 0)),
		"浓雾 Soup：仅标 W 的全天候飞机可用、禁止空降" if weather_state == "Soup"
		else "晴朗 Fair：全部空军可用、可空降"], "3.2 天气")
	var back: Array = airwar.reinforce(war_turn)
	if not back.is_empty():
		state.log_event("空战：Recovery 归队 %d 架（%s）" % [back.size(), ", ".join(back)])
	# 1.4：Air & Special Asset Reinforcements 阶段（Weather 之后、Air War 之前，双方）。
	# 5.3c：空军增援直入 Available Box；2.3b：Special Assets 候选进盒或转回合末普通增援。
	# 这段到货的决定（2.3b 二选一）没做完之前，界面上不开空军指派窗。
	for sd in side_ids():
		_run_arrivals(state, str(sd), "war", war_turn)
	airwar.begin_turn(war_turn)
	munitions.begin_turn(war_turn, aggressor_nato())
	landings.begin_turn(war_turn)


# ---------------------------------------------------------------- air war (7.3) / ground strike (7.4)
func air_assign(state, iid: String, box: String) -> Dictionary:
	return airwar.assign(state, iid, box)


func air_confirm(side: String) -> Dictionary:
	return airwar.confirm_assignment(side)


func air_resolve_superiority(state) -> Dictionary:
	var r: Dictionary = airwar.resolve_superiority(state)
	if bool(r.get("ok", false)):
		air_sup_idx = airwar.sup_idx
		var d: Dictionary = r.get("detail", {})
		state.log_event("空优等级：NATO 2d6=%d + DRM=%d → %d → %s" % [
			int(d.get("roll", 0)), int(d.get("drm", 0)), int(d.get("modified", 0)),
			str(d.get("level", ""))])
	return r


func air_potential_loss_check(state) -> Array:
	var checks: Array = airwar.potential_loss_check(state)
	for c in checks:
		if bool(c.get("failed", false)):
			state.log_event("潜在损失：%s %s 掷 %d < %d → 进入 Potential Loss 盒" % [
				side_name(str(c.get("side", ""))), str(c.get("iid", "")),
				int(c.get("roll", 0)), int(c.get("value", 0))])
	return checks


func air_resolve_losses(state) -> Array:
	var out: Array = airwar.resolve_losses(state)
	for d in out:
		var iid := str(d.get("iid", ""))
		match str(d.get("result", "")):
			"destroyed":
				state.log_event("空损结算：%s 被消灭（骰 %d）" % [iid, int(d.get("roll", 0))])
			"recovery":
				state.log_event("空损结算：%s 恢复，%d 回合后归队（第 %d 战争回合）" % [
					iid, int(d.get("delay", 0)), int(d.get("return_turn", 0))])
			"recovery_past_end":
				state.log_event("空损结算：%s 恢复期超出最后一回合，永久消灭" % iid)
			_:
				state.log_event("空损结算：%s 无事，回 Available（骰 %d）" % [iid, int(d.get("roll", 0))])
	return out


## 界面能力钩子（L1 `app.gd` 只按 has_method 探测，不写作品分支）：本作是否用
## 「盒式空战」界面，以及取回盒式状态机本体（stage / units / strike 等只读视图）。
func air_war_active() -> bool:
	return mode == "war"


func air_war_module() -> RefCounted:
	return airwar


# ---------------------------------------------------------------- ground strikes (UI wrappers)
func air_strike_start(state, iid: String) -> Dictionary:
	var r: Dictionary = airwar.strike_start(state, iid)
	if bool(r.get("ok", false)):
		state.log_event("空袭出击：%s（第 %d 次%s）" % [iid, int(r.get("run", 1)),
			" · x2 第二击" if bool(r.get("x2", false)) and int(r.get("run", 1)) == 1 else ""])
	return r


func air_strike_hex(state, hx: String) -> Dictionary:
	var r: Dictionary = airwar.strike_hex(state, hx)
	if bool(r.get("ok", false)):
		var parts: Array = []
		for e in r.get("results", []):
			parts.append("%s 骰 %d/%d %s" % [str(e.get("name", "")), int(e.get("roll", 0)),
				int(e.get("need", 0)), "命中" if bool(e.get("success", false)) else "未中"])
		var tail := "可续击" if bool(r.get("can_continue", false)) else (
			"待第二击" if bool(r.get("await_second", false)) else "出击结束")
		state.log_event("空袭 %s（需 %d）：%s → %s" % [hx, int(r.get("need", 0)),
			"；".join(parts), tail])
	return r


func air_strike_second(state) -> Dictionary:
	var r: Dictionary = airwar.strike_second(state)
	if bool(r.get("ok", false)):
		if bool(r.get("passed", false)):
			state.log_event("二次出击检定通过（2d6=%d ≥ %d）：开始第二次空袭" % [
				int(r.get("roll", 0)), int(r.get("value", 0))])
		else:
			var loss: Dictionary = r.get("loss", {})
			state.log_event("二次出击检定失败（2d6=%d < %d）：进 Potential Loss 盒并结算 → %s" % [
				int(r.get("roll", 0)), int(r.get("value", 0)), str(loss.get("result", ""))])
	return r


func air_strike_finish(state) -> Dictionary:
	var r: Dictionary = airwar.strike_finish(state)
	if bool(r.get("ok", false)):
		state.log_event("空袭收尾" if bool(r.get("finished", false)) else "空袭待第二击")
	return r


func air_strike_cancel(_state) -> Dictionary:
	return airwar.strike_cancel()


## 7.4 / 3.1b(c)：某格的空袭成功值（0 = 该格没有可用的空袭成功值，不可打击）。
## 给 L1（AI 选目标）用的能力钩子，值与 `airwar.strike_hex` 取同一张 TEC。
func air_strike_value(state, hx: String) -> int:
	return int(rules.airstrike_success(era(), state.terrain_names(hx)))


## 7.3e / 7.4a：当前空优档下某方的潜在损失值（2d6 小于它 = 失败）。
func air_potential_loss_value(side: String) -> int:
	return int(rules.potential_loss_value(air_sup_idx, side))


# ---------------------------------------------------------------- special munitions (7.5)
## 4.2：NATO 当侵略方（先手回合属于 NATO：10.6 / 10.8）时，特种弹药 NATO 先、WP 后，
## 且无 NATO 崩溃检定（剧本 victory.type 不是 victoryReasons → _collapse_check 自然跳过）。
func aggressor_nato() -> bool:
	return _first_side() == "nato"


func special_module() -> RefCounted:
	return munitions


func special_release(state, side: String, kind: String) -> Dictionary:
	var r: Dictionary = munitions.release(side, kind)
	if bool(r.get("ok", false)):
		state.log_event("%s 宣布释放%s武器（7.5a）" % [side_name(side),
			"核" if kind == "nuclear" else "化学"])
	return r


func special_strike(state, side: String, kind: String, hx: String) -> Dictionary:
	var r: Dictionary = munitions.strike(state, side, kind, hx)
	if bool(r.get("ok", false)):
		var kn := "核" if kind == "nuclear" else "化学"
		if bool(r.get("repeat", false)):
			state.log_event("%s %s打击 %s：同回合重复，无额外效果（仍耗 1 枚）" % [side_name(side), kn, hx])
		else:
			var parts: Array = []
			for e in r.get("results", []):
				parts.append("%s 骰 %d → %s" % [str(e.get("name", "")), int(e.get("roll", 0)),
					"消灭" if str(e.get("result", "")) == "elim" else (
					"一步损失" if str(e.get("result", "")) == "step" else "无损失")])
			state.log_event("%s %s打击 %s：%s（余 %d 枚）" % [side_name(side), kn, hx,
				"；".join(parts) if not parts.is_empty() else "格内无单位", int(r.get("left", 0))])
	return r


func special_finish_side(state, side: String) -> Dictionary:
	var r: Dictionary = munitions.finish_side(side)
	if bool(r.get("ok", false)):
		state.log_event("%s 特种弹药时段收尾%s" % [side_name(side),
			"" if bool(r.get("done", false)) else "（轮到 %s）" % side_name(str(r.get("next", "")))])
	return r


## 7.5d：入格掷骰（移动 / 战后推进 / 撤退 / 增援放置都走这里）。
func special_enter(state, uid: String, hx: String) -> void:
	var out: Array = munitions.enter_hex(state, uid, hx)
	for e in out:
		var kind_zh := "核" if str(e.get("kind", "")) == "nuclear" else "化学"
		var res_zh := "一步损失" if str(e.get("result", "")) == "step" else "无损失"
		state.log_event("7.5d %s 进入 %s（%s 标记）骰 %d → %s" % [
			state.unit_name(uid), hx, kind_zh, int(e.get("roll", 0)), res_zh])
		state.push_notice("%s 进入 %s（%s 标记）骰 %d → %s" % [
			state.unit_name(uid), hx, kind_zh, int(e.get("roll", 0)), res_zh], "7.5d 核化格")


func on_unit_arrived(state, uid: String, to_hx: String) -> void:
	special_enter(state, uid, to_hx)


func on_unit_advanced(state, uid: String, _from_hx: String, to_hx: String) -> void:
	special_enter(state, uid, to_hx)


func on_retreat_hop(state, uid: String, _from_hx: String, hop: String) -> void:
	special_enter(state, uid, hop)


func on_unit_placed(state, uid: String, hx: String) -> void:
	special_enter(state, uid, hx)


# ---------------------------------------------------------------- landings (7.6)
func landing_module() -> RefCounted:
	return landings


## 7.6b needs the current Weather (Soup bans air drops) and the Air Superiority
## Level (its airDrop row lists allowed classes).
func landing_ctx() -> Dictionary:
	return {"weather": weather_state, "sup_idx": air_sup_idx}


func landing_pool(side: String) -> Array:
	return landings.pool_for(side)


func landing_kinds(state, iid: String) -> Dictionary:
	return landings.kinds_of(state, iid)


func landing_can(state, side: String, iid: String, hx: String, kind: String) -> Dictionary:
	return landings.can_land(state, side, iid, hx, kind, landing_ctx())


func landing_eligible(state, side: String, iid: String, kind: String) -> Array:
	return landings.eligible_hexes(state, side, iid, kind, landing_ctx())


func landing_do(state, side: String, iid: String, hx: String, kind: String) -> Dictionary:
	return landings.land(state, side, iid, hx, kind, landing_ctx())


# ---------------------------------------------------------------- 5.3 entry / 2.3b / 5.3c
## 5.3b「All Others—Any hex within their home country」：nation 代号 → 地图 country 名。
const HOME_COUNTRY := {
	"fr": "France", "nl": "Netherlands", "be": "Belgium", "lu": "Luxembourg",
	"dk": "Denmark", "it": "Italy", "au": "Austria", "ca": "Canada",
	"uk": "United Kingdom", "us": "United States", "wg": "West Germany",
	"eg": "East Germany",
}
## 增援窗页签的集群名（编制名给全称，不要缩写）：军区集群与国别。
## 5.3b 自由入场的批次没有印面地点，页签就按编制/国别分，玩家一页铺一个集群。
const CLUSTER_MD := {
	"Baltic MD Group": "波罗的海军区集群",
	"Belorussian MD Group": "白俄罗斯军区集群",
	"Carpathian MD Group": "喀尔巴阡军区集群",
	"Kiev MD Group": "基辅军区集群",
	"Odessa MD Group": "敖德萨军区集群",
	"Moscow MD Group": "莫斯科军区集群",
}
const CLUSTER_NATION := {
	"su": "苏联", "eg": "东德",
	"pl": "波兰", "cz": "捷克", "hu": "匈牙利",
	"us": "美国", "uk": "英国", "ca": "加拿大",
	"wg": "西德", "fr": "法国", "nl": "荷兰",
	"be": "比利时", "dk": "丹麦", "it": "意大利",
	"au": "奥地利", "lu": "卢森堡",
}
## 2.3b：Special Assets 候选的二选一预设（uid → "box" / "regular"）；没预设按印面进盒。
var special_choice: Dictionary = {}
## 2.3b：已到货但还没决定去向的批次（准备阶段问玩家「入盒 / 地面增援」用）。
## 每项 {side, period, periodTurn, units:[{unitId, name, class, nation, group}]}；
## 选完一枚就从 units 里扣掉，扣空的批次整条删掉。进快照，续局/撤回都跟着走。
var special_pending: Array = []
## 已到期的 Special Assets 增援账（日志/测试用）。
var special_arrived: Array = []
## 已经处理过增援到达的（period|turn|side）键——同一时点重复进钩子不会重复发。
var arrival_done: Dictionary = {}


## 5.3b*：「若该格最后进入的是敌军，此时不能用作增援入场」——control 记最后进入方；
## 从没被进入过的格（control 空）不受这条限制。
func _entry_last_ok(state, side: String, hx: String) -> bool:
	var c: String = state.control_of(hx)
	return c == "" or c == side


func _ic_city_hexes(state, side: String, country: String) -> Array:
	var out: Array = []
	for k in state.hexes:
		var hx := str(k)
		var h: Dictionary = state.hexes[hx]
		if not bool(h.get("playable", true)) or _is_forbidden_country(state, hx) \
				or _country_of(state, hx) != country:
			continue
		var settle := str(h.get("settle", "")) if h.get("settle") != null else ""
		if settle == "":
			continue
		if _entry_last_ok(state, side, hx):
			out.append(hx)
	return out


func _ic_flag_hexes(state, side: String, flag: String) -> Array:
	var out: Array = []
	for k in state.hexes:
		var hx := str(k)
		var h: Dictionary = state.hexes[hx]
		if int(h.get(flag, 0) or 0) != 1 or not bool(h.get("playable", true)) \
				or _is_forbidden_country(state, hx):
			continue
		if _entry_last_ok(state, side, hx):
			out.append(hx)
	return out


func _ic_country_hexes(state, side: String, country: String) -> Array:
	var out: Array = []
	if country == "":
		return out
	for k in state.hexes:
		var hx := str(k)
		var h: Dictionary = state.hexes[hx]
		if not bool(h.get("playable", true)) or _country_of(state, hx) != country \
				or _is_forbidden_country(state, hx):
			continue
		if _entry_last_ok(state, side, hx):
			out.append(hx)
	return out


## 东缘 Entry Area 的格；letter 空串 = 全部华约区（A–D）。
func _ic_wp_area_hexes(state, side: String, letter: String) -> Array:
	var out: Array = []
	var ring: Array = state.entry_area_ring()
	for a in ring:
		var lt := str(a)
		if letter != "" and lt != letter:
			continue
		var rec: Dictionary = state.entry_areas.get(lt, {})
		if str(rec.get("side", "")) != "wp":
			continue
		for hx in state.entry_area_hexes(lt):
			var h := str(hx)
			if state.hexes.has(h) and not _is_forbidden_country(state, h) \
					and not out.has(h) and _entry_last_ok(state, side, h):
				out.append(h)
	return out


## L1 钩子（app._reinf_pages）：增援窗页签按「编制」分。5.3a 印面点名了地点/区
## 的批次返回空字典（照那个地点并页）；5.3b 自由入场的批次一页一个编制：军区集群
## 给中文全称，其余编制照印面代号、没有番号才退回国别（混编批次单列一页）。
## 返回 {id, label, tip}。
func reinforcement_cluster(state, batch: Dictionary, choice: Dictionary) -> Dictionary:
	if state == null or not (batch is Dictionary) or batch.is_empty():
		return {}
	if not (batch.get("areas", []) as Array).is_empty() \
			or not (batch.get("hexes", []) as Array).is_empty():
		return {}
	var formation := str(batch.get("formation", ""))
	if CLUSTER_MD.has(formation):
		return {"id": "form|" + formation, "label": str(CLUSTER_MD[formation]),
			"tip": str(CLUSTER_MD[formation]), "rank": 100 + CLUSTER_MD.keys().find(formation)}
	var nations: Array = []
	for u in batch.get("units", []):
		var nat := str(u.get("nation", "")).to_lower()
		if nat != "" and not nations.has(nat):
			nations.append(nat)
	if nations.size() > 1:
		return {"id": "mix|", "label": "多国混编", "tip": "多国混编增援", "rank": 290}
	if nations.size() == 1 and CLUSTER_NATION.has(str(nations[0])):
		return {"id": "nat|" + str(nations[0]), "label": str(CLUSTER_NATION[str(nations[0])]),
			"tip": str(CLUSTER_NATION[str(nations[0])]),
			"rank": 300 + CLUSTER_NATION.keys().find(str(nations[0]))}
	if formation != "":
		return {"id": "form|" + formation, "label": formation, "tip": formation, "rank": 200}
	return {}


## L1 钩子（game_state）：5.3b 的 MD Group 一回合整组只能在一个 Entry Area 里进场，
## 由玩家第一枚落格定区，其余各枚都锁在那个区；北约的 5.3b 批次没有这条限制。
func reinforcement_group_area_required(state, batch: Dictionary) -> bool:
	if state == null or not (batch is Dictionary):
		return false
	if str(batch.get("side", "")) != "wp":
		return false
	return CLUSTER_MD.has(str(batch.get("formation", "")))


## L1 钩子（game_state._place_batch）：程序替玩家铺场（「自动入场」/ AI）时，5.3b
## 的 MD Group 仍要守住「同一回合整组落在同一个 Entry Area」。这里挑格最全、且格上
## 最后进入的是我军（脚注 *）的那个区；并列时取环序靠前的区。手动铺不受此限。
## `_pool` 是批次级基池（MD Group 批次没有印面地点，这里为空），所以只按区算。
func reinforcement_auto_area(state, side: String, batch: Dictionary, _pool: Array) -> Array:
	if state == null or side != "wp" or not (batch is Dictionary):
		return []
	if not CLUSTER_MD.has(str(batch.get("formation", ""))):
		return []
	var best: Array = []
	for a in state.entry_area_ring():
		var inpool: Array = []
		for hx in _ic_wp_area_hexes(state, side, str(a)):
			if _entry_last_ok(state, side, str(hx)):
				inpool.append(str(hx))
		if inpool.size() > best.size():
			best = inpool
	return best


## 5.3b 入场类别池：按国别给「这一枚」能进的格。
## 华约：东德 → 东德 City/Major City；其余 → 任意东缘 Entry Area。
## 北约：US/CA → POMCUS；UK → Port；WG → 西德 City/Major City；其他 → 本国任意格。
func _entry_category_hexes(state, side: String, nation: String) -> Array:
	if side == "wp":
		if nation == "eg":
			return _ic_city_hexes(state, side, "East Germany")
		return _ic_wp_area_hexes(state, side, "")
	match nation:
		"us", "ca":
			return _ic_flag_hexes(state, side, "pomcus")
		"uk":
			return _ic_flag_hexes(state, side, "port")
		"wg":
			return _ic_city_hexes(state, side, "West Germany")
	return _ic_country_hexes(state, side, str(HOME_COUNTRY.get(nation, "")))


## L1 钩子（game_state.batch_unit_pools）：只在 5.3a 没点名地点时生效。
## 返回空数组 = 这一枚照用本组入场格（印面点名 / 或本作不认识的情形）。
func reinforcement_unit_pool(state, side: String, unit: Dictionary, batch: Dictionary,
		base_pool: Array, memo: Dictionary) -> Array:
	if state == null:
		return []
	if not base_pool.is_empty() or not (batch.get("hexes", []) as Array).is_empty() \
			or not (batch.get("areas", []) as Array).is_empty():
		return []  # 5.3a：印面点名了具体地点/入场区，照印面，不走 5.3b
	var nation := str(unit.get("nation", "")).to_lower()
	# 9.1 Historical POMCUS（可选）：启用后，该年代清单点名的 US/CA 增援改用清单里的格。
	if pomcus_enabled and side == "nato" and (nation == "us" or nation == "ca"):
		var pm := _pomcus_hexes()
		var uuid := str(unit.get("unitId", ""))
		if pm.has(uuid):
			var phx := str(pm[uuid])
			if state.hexes.has(phx) and _entry_last_ok(state, side, phx):
				return [phx]
	# MD Group 走的也是「All Others — Any Eastern Map Edge Entry Area」：入场池与
	# 其他苏军同一份（全部华约东缘区）。5.3b 只要求同一回合整组落在同一个区，
	# 由玩家在盘面上自己挑区、自己按住组铺，所以这里不替玩家锁区。
	# 5.3b 按国别的入场池要扫全图（国别/禁入/最后进入方），同一批里同国别的算子
	# 共用一份结果，避免 10+ 枚增援各扫一遍全图（选中/落子时明显卡顿）。
	var ck := "cat|%s|%s" % [side, nation]
	if memo.has(ck):
		return memo[ck]
	var cat_pool := _entry_category_hexes(state, side, nation)
	memo[ck] = cat_pool
	return cat_pool


## 9.1：开关（默认关；开 = 用印面 9.1 的历史 POMCUS 分配）。
func set_pomcus_enabled(on: bool) -> void:
	pomcus_enabled = on


## 9.1：本剧本年代在印面 9.1 清单里有没有 POMCUS 站点。没有的年代（原文：该年代
## 不点名站点，选 5.3b 的入场符号自便）开关不适用，选项窗据此禁用 9.1 按钮。
func pomcus_available() -> bool:
	var eras: Dictionary = pomcus.get("eras", {}) if pomcus is Dictionary else {}
	var rec = eras.get(str(era()), {})
	return rec is Dictionary and not (rec.get("entries", []) as Array).is_empty()


## 批次73：本剧本在**开局前**可以勾选的可选规则清单（剧本页「可选规则」条用）。
## 每项 {id, label, detail, default}；default 一律 false —— 不勾＝不启用，勾＝启用。
## 现在只有两处真可选：9.1 历史 POMCUS（按年代清单，该年代无站点不出项）、
## 勘误 S3 备选初设（剧本带 alternateSetup 才出项）。
## 传 scn = 剧本 JSON 时可在 load_work 之前用（剧本页/目录层）；不传用当前剧本。
func scenario_optionals(scn: Dictionary = {}) -> Array:
	var d: Dictionary = scn if not scn.is_empty() else scenario
	var out: Array = []
	if not (d is Dictionary) or d.is_empty():
		return out
	var er := int(d.get("era", 0))
	if er > 0:
		var eras: Dictionary = pomcus.get("eras", {}) if pomcus is Dictionary else {}
		var rec = eras.get(str(er), {})
		if rec is Dictionary and not (rec.get("entries", []) as Array).is_empty():
			out.append({
				"id": "pomcus",
				"label": "9.1 历史 POMCUS（%d）" % er,
				"detail": "勾选：US/CA 点名增援改在清单所列 POMCUS 格入场；未列单位仍按 5.3b。不勾：全部按 5.3b 入场。",
				"default": false,
			})
	var alts: Array = d.get("alternateSetup", []) if d.get("alternateSetup", []) is Array else []
	if not alts.is_empty():
		var note := str(d.get("alternateSetupNote", "")).strip_edges()
		out.append({
			"id": "alt_setup",
			"label": "勘误 S3 备选初设",
			"detail": ("%s\n" % note if note != "" else "") + "勾选：把备选初设的单位再加到指定格（正式初设保留，不替换）。",
			"default": false,
		})
	# IC-6.0 末段：全面奇袭是本作品所有剧本通用的可选项（跳过整段 Run-Up 直接开战）。
	out.append({
		"id": "total_surprise",
		"label": "6.0 全面奇袭",
		"detail": "勾选：跳过整段 Run-Up，初设完直接从战争回合 1 开始（6.2b 的剩余 Run-Up 增援先落地）。不勾：照 6.0–6.3 打 Run-Up。",
		"default": false,
	})
	return out


## 批次73：把剧本页勾定的可选规则一次性落到本局（单机开局、联机房主建局都走这里，
## 保证开局快照里就是勾定后的值，续局/复位不会退回默认）。
## options: {规则 id: true/false}；清单外的 id 一律忽略，未出现的规则按不启用。
func apply_start_options(state, options: Dictionary) -> void:
	for it in scenario_optionals():
		if not (it is Dictionary):
			continue
		var id := str((it as Dictionary).get("id", ""))
		var on := bool(options.get(id, false)) if options is Dictionary else false
		if id == "pomcus":
			set_pomcus_enabled(on and pomcus_available())
		elif id == "alt_setup" and on and state != null:
			set_alternate_setup(state, true)
		elif id == "total_surprise" and on and state != null:
			begin_total_surprise(state)


## IC-6.0：全面奇袭 —— 不打 Run-Up，初设完直接进入战争回合 1。
## 6.2b 的口径照旧：剩余的 Run-Up 增援（含空军/特种资产）在首个战争回合前落地；
## 它们的入场区就是特殊资产盒，所以本回合到货直接进盒，不让第一回合停在二选一上。
func begin_total_surprise(state) -> void:
	if state == null or mode != "runup":
		return
	state.push_undo("6.0 全面奇袭")
	var arrivals := _flush_remaining_runup_arrivals(state)
	var r: Dictionary = runup.begin_war_now(state, false)
	mode = "war"
	war_turn = 1
	runup_turn = 0
	# 1.4 战争回合序列：天气（3.2）、空军归队/增援（5.3c）、特种资产（2.3b）、7.5/7.6。
	on_turn_begin(state)
	for sd in side_ids():
		var ids: Array = []
		for u in special_pending_units(str(sd)):
			ids.append(str((u as Dictionary).get("unitId", "")))
		if not ids.is_empty():
			resolve_special_pending(state, str(sd), ids, "box")
	# Run-Up 的相位表是「增援→移动」，战争的相位表从先手方空战开始：把当前阶段换过来。
	if state.has_method("first_phase"):
		state.phase = state.first_phase(state.active_side)
		state.begin_phase()
	state.log_event("6.0 全面奇袭：跳过 Run-Up，直接进入战争回合 1 — "
		+ "剩余 Run-Up 增援落地 %d 个（%d 批）、空军/特种资产补发 %d 组、"
		% [int(r.get("placed", 0)), int(r.get("groups", 0)), arrivals]
		+ "战争增援重排 %d 批、末回合 %d" % [int(r.get("retimed", 0)), int(r.get("lastTurn", 0))])
	state.push_notice("6.0 全面奇袭：跳过 Run-Up，战争回合 1 开始", "6.0 全面奇袭")


## 9.1：当前剧本年代里被点名的单位 → 指定 POMCUS 格。
func _pomcus_hexes() -> Dictionary:
	var key := str(era())
	if _pomcus_era == key:
		return _pomcus_by_unit
	_pomcus_era = key
	_pomcus_by_unit = {}
	var eras: Dictionary = pomcus.get("eras", {}) if pomcus is Dictionary else {}
	var rec = eras.get(key, {})
	if not (rec is Dictionary):
		return _pomcus_by_unit
	for e in rec.get("entries", []):
		if not (e is Dictionary):
			continue
		var hx := str(e.get("hex", ""))
		for uid in e.get("units", []):
			_pomcus_by_unit[str(uid)] = hx
	return _pomcus_by_unit


## 2.3b：玩家对某个 Special Assets 候选的预设（"box" / "regular"）；别的值=清掉预设。
func set_special_choice(uid: String, choice: String) -> void:
	if choice != "box" and choice != "regular":
		special_choice.erase(uid)
	else:
		special_choice[uid] = choice


## 2.3b：某一枚当前预设（未设过 = 默认 "box" 进 Special Assets Box）。
func special_choice_of(uid: String) -> String:
	return "regular" if str(special_choice.get(uid, "box")) == "regular" else "box"


## 2.3b：本剧本 OOA 列进 Special Assets 的全部候选（按到达先后），给选项窗逐枚二选一。
## 每项：{side, period, periodTurn, unitId, name, class, choice, arrived}。
## arrived = 这一批的到达回合已经跑过（`_run_arrivals` 在 arrival_done 记过账）：
## 到达时预设已经读过一次，之后再切不再生效，选项窗据此把该行置灰。
func special_candidates() -> Array:
	var out: Array = []
	for b in scenario.get("specialReinforcements", []):
		var side := str(b.get("side", ""))
		var period := str(b.get("period", "war"))
		var pturn := int(b.get("periodTurn", 0))
		var arrived := bool(arrival_done.get("%s|%d|%s" % [period, pturn, side], false))
		for u in b.get("units", []):
			var uid := str(u.get("unitId", ""))
			if uid == "":
				continue
			out.append({
				"side": side, "period": period,
				"periodTurn": pturn,
				"unitId": uid, "name": str(u.get("name", uid)),
				"class": str(u.get("class", "")),
				"choice": special_choice_of(uid), "arrived": arrived,
			})
	return out


## 勘误 S3 备选初设（scenario.alternateSetup）：可选，与正式初设并存，不替换正式初设。
func alternate_setup_entries() -> Array:
	var out: Array = []
	var raw = scenario.get("alternateSetup", []) if scenario is Dictionary else []
	if not (raw is Array):
		return out
	for e in raw:
		if not (e is Dictionary):
			continue
		var uid := str(e.get("unit", e.get("unitId", "")))
		var hx := str(e.get("hex", ""))
		if uid != "" and hx != "":
			out.append(e)
	return out


func alternate_setup_available() -> bool:
	return not alternate_setup_entries().is_empty()


func alternate_setup_note() -> String:
	return str(scenario.get("alternateSetupNote", "")) if scenario is Dictionary else ""


func alternate_setup_summary(state = null) -> String:
	var parts: Array = []
	for e in alternate_setup_entries():
		var uid := str(e.get("unit", e.get("unitId", "")))
		var hx := str(e.get("hex", ""))
		var nm := str(e.get("unitName", uid))
		if state != null and state.unit_defs.has(uid):
			nm = state.unit_name(uid)
		var adm := ""
		if e.has("a") or e.has("d") or e.has("m"):
			adm = "（%d-%d-%d）" % [int(e.get("a", 0)), int(e.get("d", 0)), int(e.get("m", 0))]
		parts.append("%s %s%s" % [hx, nm, adm])
	return "；".join(parts)


## 备选初设只能在开局行动前切换：首回合 Run-Up、未出现任何行动/撤回点/单位动作。
func alternate_setup_locked(state) -> bool:
	if state == null:
		return true
	if mode != "runup" or runup_turn != 1 or tension != 0:
		return true
	if bool(state.setup_active):
		return true
	if str(state.active_side) != str(state.first_side):
		return true
	var first_turn := int(scenario.get("firstTurn", 1)) if scenario is Dictionary else 1
	if int(state.turn) != first_turn:
		return true
	if state.undo_stack != null and not (state.undo_stack as Array).is_empty():
		return true
	for raw in state.unit_state:
		var st = state.unit_state[raw]
		if not (st is Dictionary):
			continue
		if bool(st.get("moved", false)) or bool(st.get("attacked", false)) \
				or bool(st.get("defended", false)) or float(st.get("mp_spent", 0.0)) > 0.001:
			return true
	return false


## 开关备选初设：开 → 把 alternateSetup 的单位放到指定格（不动正式初设其它单位）；
## 关 → 从盘面移除该单位。仅开局行动前可改；失败返回 {ok:false, error}。
func set_alternate_setup(state, on: bool) -> Dictionary:
	if state == null:
		return {"ok": false, "error": "没有对局"}
	if not alternate_setup_available():
		return {"ok": false, "error": "本剧本没有备选初设"}
	if on == alternate_setup_enabled:
		return {"ok": true, "changed": 0}
	if alternate_setup_locked(state):
		return {"ok": false, "error": "开局行动已开始，备选初设不可再改"}
	var changed := 0
	if on:
		for e in alternate_setup_entries():
			var uid := str(e.get("unit", e.get("unitId", "")))
			var hx: String = normalize_hex(str(e.get("hex", "")), state.hexes)
			if uid == "" or hx == "" or not state.hexes.has(hx) or not state.unit_defs.has(uid):
				continue
			if state.unit_state.has(uid):
				continue
			state._place_unit(uid, hx, false)
			state.log_event("初设（勘误 S3 备选）：%s 落 %s" % [state.unit_name(uid), hx])
			changed += 1
		if changed == 0:
			return {"ok": false, "error": "备选初设缺件或格号不在图内，未启用"}
		alternate_setup_enabled = true
	else:
		for e in alternate_setup_entries():
			var uid := str(e.get("unit", e.get("unitId", "")))
			if uid != "" and state.unit_state.has(uid):
				state.unit_state.erase(uid)
				state.log_event("初设（勘误 S3 备选）取消：移除 %s" % state.unit_name(uid))
				changed += 1
		alternate_setup_enabled = false
	return {"ok": true, "changed": changed}


## 2.3b：一个到期的 Special Assets 批 —— 先挂成「待选」，由玩家在准备阶段决定每枚进盒还是
## 转普通增援（进盒 = 本回合即可登陆；转普通增援 = 回合末按 5.3b 进场，此后永久失去登陆能力）。
## 不在到达时替玩家拍板，也不再用对局内的预设表自动分流。
func _queue_special_batch(state, b: Dictionary) -> void:
	var side := str(b.get("side", ""))
	var units: Array = []
	for u in b.get("units", []):
		if not (u is Dictionary):
			continue
		var uid := str(u.get("unitId", ""))
		if uid == "" or state.unit_state.has(uid):
			continue
		units.append({"unitId": uid, "name": str(u.get("name", uid)),
			"class": str(u.get("class", "")), "nation": str(u.get("nation", "")),
			"group": str(u.get("group", ""))})
	if units.is_empty():
		return
	special_pending.append({"side": side, "period": str(b.get("period", "war")),
		"periodTurn": int(b.get("periodTurn", 0)), "units": units})
	state.log_event("2.3b：%s 到货 %d 枚，准备阶段选「入盒 / 地面增援」" % [
		side_name(side), units.size()])
	state.push_notice("2.3b：%s %d 枚特殊资产到货，去「特殊资产盒」选去向" % [
		side_name(side), units.size()], "2.3b 特殊资产盒")


## 2.3b：某一方还没决定去向的批次（窗口按本方列）。
func special_pending_for(side: String) -> Array:
	var out: Array = []
	for e in special_pending:
		if str((e as Dictionary).get("side", "")) == side:
			out.append(e)
	return out


func special_pending_units(side: String) -> Array:
	var out: Array = []
	for e in special_pending_for(side):
		for u in (e as Dictionary).get("units", []):
			out.append(u)
	return out


## 2.3b：把选中的那几枚按 choice 落地（"box" 进盒 / "regular" 转回合末普通增援）。
## 只处理 pending 里的单位；选完的从 pending 扣掉，扣空的批次删掉。
func resolve_special_pending(state, side: String, uids: Array, choice: String) -> Dictionary:
	if state == null:
		return {"ok": false, "error": "no_state"}
	if choice != "box" and choice != "regular":
		return {"ok": false, "error": "bad_choice"}
	var picked: Dictionary = {}
	for raw in uids:
		picked[str(raw)] = true
	if picked.is_empty():
		return {"ok": false, "error": "none_picked"}
	var done: Array = []
	var left: int = 0
	var keep: Array = []
	for e in special_pending:
		var pe: Dictionary = e
		if str(pe.get("side", "")) != side:
			keep.append(pe)
			continue
		var take: Array = []
		var rest: Array = []
		for u in pe.get("units", []):
			var uid := str((u as Dictionary).get("unitId", ""))
			if picked.has(uid):
				take.append(u)
				picked.erase(uid)
			else:
				rest.append(u)
		if take.is_empty():
			keep.append(pe)
			continue
		_apply_special_units(state, side, pe, take, choice)
		for u in take:
			done.append(str((u as Dictionary).get("unitId", "")))
			set_special_choice(str((u as Dictionary).get("unitId", "")), choice)
		if not rest.is_empty():
			var ne: Dictionary = pe.duplicate(true)
			ne["units"] = rest
			keep.append(ne)
	special_pending = keep
	for e in special_pending:
		if str((e as Dictionary).get("side", "")) == side:
			left += (e as Dictionary).get("units", []).size()
	if done.is_empty():
		return {"ok": false, "error": "none_picked"}
	state.log_event("2.3b：%s %d 枚选「%s」%s" % [side_name(side), done.size(),
		"Special Assets Box" if choice == "box" else "地面增援",
		"（当回合即可登陆）" if choice == "box" else "（回合末按 5.3b 进场）"])
	return {"ok": true, "count": done.size(), "choice": choice, "units": done, "left": left}


## 2.3b：一批里选定的几枚按 choice 落地（进盒 / 挂回合末普通增援）。
func _apply_special_units(state, side: String, batch: Dictionary, units: Array,
		choice: String) -> void:
	var to_box: Array = []
	var regular: Array = []
	for u in units:
		var uid := str((u as Dictionary).get("unitId", ""))
		var entry := {"unitId": uid, "stepLoss": false,
			"nation": str((u as Dictionary).get("nation", "")),
			"class": str((u as Dictionary).get("class", "")),
			"group": str((u as Dictionary).get("group", ""))}
		if choice == "regular":
			regular.append(entry)
			continue
		var e: Dictionary = landings.add_to_box(state, side, uid,
			str((u as Dictionary).get("name", "")))
		if e.is_empty():
			regular.append(entry)  # 兜底：领不进盒的单位走普通增援
		else:
			to_box.append(uid)
	if not to_box.is_empty():
		special_arrived.append({"side": side, "turn": int(state.turn), "box": to_box})
		state.log_event("2.3b：%s 选 Special Assets Box — %d 个单位直入盒（当回合即可登陆）" % [
			side_name(side), to_box.size()])
	if not regular.is_empty():
		state.due_reinforcements.append({
			"turn": int(state.turn), "side": side,
			"period": str(batch.get("period", "war")),
			"periodTurn": int(batch.get("periodTurn", 0)),
			"formation": "2.3b 普通增援", "units": regular, "source": "2.3b"})
		special_arrived.append({"side": side, "turn": int(state.turn), "regular": regular.size()})
		state.log_event("2.3b：%s 选普通增援 — %d 个单位回合末按 5.3b 进场（永久失去登陆能力）" % [
			side_name(side), regular.size()])


## 5.3c：某一方在给定 (period, turn) 的空军增援 → 直接进 Available Box。
func _arrive_air(state, side: String, period: String, turn_no: int) -> int:
	var got := 0
	for a in scenario.get("airReinforcements", []):
		if str(a.get("side", "")) != side or str(a.get("period", "")) != period \
				or int(a.get("periodTurn", 0)) != turn_no:
			continue
		var ids: Array = airwar.arrive(side, [str(a.get("unit", ""))])
		if not ids.is_empty():
			got += 1
			state.log_event("5.3c：%s 空军增援 %s 到 Available Box" % [
				side_name(side), str(a.get("name", a.get("unit", "")))])
	return got


func _due_special_batches(side: String, period: String, turn_no: int) -> Array:
	var out: Array = []
	for b in scenario.get("specialReinforcements", []):
		if str(b.get("side", "")) != side or str(b.get("period", "")) != period:
			continue
		if int(b.get("periodTurn", 0)) != turn_no:
			continue
		out.append(b)
	return out


## 1.4 Air & Special Asset Reinforcement：某一方在给定 (period, turn) 的全部增援到达
## （5.3c 空军 → Available Box；2.3b Special Assets → 进盒或转普通增援）。
## 同一 (period, turn, side) 只处理一次：重复进钩子（读档重放等）不会重复发增援。
func _run_arrivals(state, side: String, period: String, turn_no: int) -> void:
	var key := "%s|%d|%s" % [period, turn_no, side]
	if bool(arrival_done.get(key, false)):
		return
	arrival_done[key] = true
	_arrive_air(state, side, period, turn_no)
	var before: int = state.due_reinforcements.size()
	for b in _due_special_batches(side, period, turn_no):
		_queue_special_batch(state, b)
	# Run-Up：普通增援（含 2.3b 选了普通增援的）在 R3 勘误后的增援相位进场。
	# 有增援窗（5.3b 逐格选格）→ 交回窗口重对组表，不再当场自动落子。
	if period == "runup" and state.due_reinforcements.size() > before:
		state.refresh_reinforcement_window()


# ---------------------------------------------------------------- Run Up (6.0–6.3)
func runup_module() -> RefCounted:
	return runup


## 6.0e：Run-Up 期间逐堆移动（同一堆之外的单位禁动）；MA 覆写另走 movement_allowance
## （4.3e，数据驱动）。战争回合一律不拦。
func extra_movement_block(state, uid: String) -> String:
	if mode != "runup" or state.phase != state.Phase.MOVEMENT:
		return ""
	if str(state.unit_side(uid)) != str(state.active_side):
		return ""
	return runup.block_reason(state, uid)


## 6.0d：Run-Up 期间完全没有 ZOC（开战第一个战争回合一开场就恢复正常）。
func suppresses_all_zoc(_state) -> bool:
	return mode == "runup"


## 3.1i：丹麦渡口双方可用、不可毁、无通用层每回合 4 个的额度上限。
func ferry_capacity_per_turn() -> int:
	return 9999


## 3.1i：渡口按 TEC +3 MP 计，不是通用层的“耗完剩余 MA 并结束移动”。
func ferry_crossing_ends_movement() -> bool:
	return false


## 3.1i：一次付清渡口全价（不能靠 3.1e 的“MA>0 至少走一格”赊账过河）。
func step_requires_full_cost(state, _uid: String, from_hx: String, to_hx: String) -> bool:
	return _edge_has_any_token(state, from_hx, to_hx, ["ferry"])


## 7.1 / 3.1i：ZOC 永不跨渡口格边延伸；3.1g 中立国与 3.1e 西柏林出城同样不投射。
func projects_zoc_into(state, uid: String, from_hx: String, to_hx: String) -> bool:
	if _is_forbidden_country(state, to_hx):
		return false
	if _is_nato_west_berlin_exit(state, uid, from_hx, to_hx):
		return false
	if _edge_has_any_token(state, from_hx, to_hx, ["ferry"]):
		return false
	return state.can_enter_for_zoc(uid, from_hx, to_hx)


## 4.3e：10.1 的西方盟军 Run-Up 每次移动双倍 MA（数据驱动，不写剧本号）。
func movement_allowance(state, uid: String, value: float) -> float:
	if mode != "runup":
		return value
	return runup.movement_allowance(state, uid, value)


## 6.2b：Run-Up 期间战争回合的增援不入场，等开战时按 6.3 重排。
func reinforcement_batch_hold(_state, batch: Dictionary) -> bool:
	if mode != "runup":
		return false
	return str(batch.get("period", "war")) == "war"


## 5.3b：没被点名的增援在「该国允许的任意格」里入场，落哪个格由玩家选 ——
## 增援阶段停下来开增援窗（逐格手动选格；「自动入场」仍按当前区铺开）。
func reinforcement_window() -> bool:
	return true


## 6.0c：不得越过分隔两阵营的那条印面线（剧本 runUp.curtainEdges：早年代剧本按 3.1d-2 取
## "Line of Contact"（loc_1945 那组边），其余取 Iron Curtain —— 由导入照 live border_class 落数据，
## 两条线在印面重合的格边由导入按另一条线的墨量补回本表，故这里只认清单、不再按国别推阵营）。
## 3.1f：Run-Up 期间 NATO 不能越过任何国界，只能留在当前国境内（eraSplit 之后的年代；
## 早年代剧本的西方盟军不必理会西欧友邦国界 —— 只此一档例外，华约从不受此限）。
## 判据直接比国别（country_assign 校准后的国境线 + 铁幕/封锁格边），不依赖某条格边
## 是否画了 border token。第一战争回合（mode 转 "war"）起限制解除。
func move_step_allowed(state, uid: String, from_hx: String, to_hx: String) -> bool:
	if state != null:
		# 3.1g：任何单位不得进入 Switzerland / Sweden。
		if _is_forbidden_country(state, to_hx):
			return false
		# 3.1e：战后年代 NATO 单位在西柏林不得出城进入东德。
		if _is_nato_west_berlin_exit(state, uid, from_hx, to_hx):
			return false
	if mode != "runup":
		return true
	if runup.crosses_curtain(state, from_hx, to_hx):
		return false
	# 6.0c：挡路的是「构成铁幕的那条界线」，而这条线从亚得里亚海到波罗的海，在北端
	# 吕贝克湾是收在海岸上的 —— 海上没有第二条线可画，库侧 sea_line 格边也不带界线类别。
	# Air Mobile 按 5.2 无视地形与格边花费（还能飞越 Prohibited 格但不能停），照字面就能
	# 从东德海岸那几段 sea_line 缺口飞进西德，或干脆飞越波罗的海落进丹麦 —— 等于绕过铁幕。
	# 故 Run-Up 期间 Air Mobile 只能走「能实际跨水」的格边（桥 / 渡口 / 道路），也不许借
	# 飞越之名踩 Prohibited（Ocean）格；开战（mode 转 "war"）即恢复 5.2 原样。
	if state != null and bool(state.unit_def(uid).get("air_mobile", false)) \
			and not _runup_sea_step_allows(state, from_hx, to_hx):
		return false
	if state == null or str(state.unit_side(uid)) != "nato":
		return true
	if int(era()) <= era_split():
		return true
	if _country_of(state, from_hx) != _country_of(state, to_hx):
		return false
	# 3.1f：铁幕本身就是国境线的一段（印面上刺网与暗红国界常压同一格边），所以格边上带
	# border_national / border_iron_curtain 的都按国别线算，即使两侧国别字段相同也拦。
	if _edge_has_any_token(state, from_hx, to_hx, ["border_national", "border_iron_curtain"]):
		return false
	return true


## 6.0c 的越海判据（见 move_step_allowed）：Run-Up 期间 Air Mobile 只走能实际跨水的
## 格边，也不许以「飞越」方式踩 Prohibited（Ocean）格。
func _runup_sea_step_allows(state, from_hx: String, to_hx: String) -> bool:
	if state == null:
		return true
	if _hex_is_prohibited(state, to_hx):
		return false
	var ek := str(state.edge_kind(from_hx, to_hx)).to_lower()
	if not ek.contains("sea_line"):
		return true
	return ek.contains("bridge") or ek.contains("ferry") \
		or IcTablesScript.has_road_or_rail_token(ek)


func _is_nato_west_berlin_exit(state, uid: String, from_hx: String, to_hx: String) -> bool:
	if state == null or era() <= era_split():
		return false
	if str(state.unit_side(uid)) != "nato":
		return false
	return _country_of(state, from_hx) == "West Berlin" \
		and _country_of(state, to_hx) == "East Germany"


## 格边 token 判定：edge_kind 是 "+" 连接的小写 token 串（如 river+border_national）。
func _edge_has_any_token(state, from_hx: String, to_hx: String, tokens: Array) -> bool:
	var kind := str(state.edge_kind(from_hx, to_hx)).to_lower()
	if kind == "":
		return false
	for t in kind.split("+"):
		if tokens.has(str(t).strip_edges()):
			return true
	return false


## 6.0g：单位在 Run-Up 里可多次移动；开堆在第一次移动落地前记（path[0] 是起格）。
## 7.5d / 5.2b：移动路径经过核/化标记格（含 Air Mobile 飞越）也要触发进入掷骰；
## 终点仍由 on_unit_arrived 处理，munitions 的 (uid|kind|serial) 去重避免重复掷。
func on_unit_path_entered(state, uid: String, path: Array) -> void:
	if mode == "runup" and state.phase == state.Phase.MOVEMENT:
		runup.note_move(state, uid, path)
	if path.size() > 2:
		for i in range(1, path.size() - 1):
			special_enter(state, uid, str(path[i]))
			if not state.is_alive(uid):
				break


func runup_finish_stack(state) -> Dictionary:
	var r: Dictionary = runup.finish_stack(state)
	if bool(r.get("ok", false)) and not bool(r.get("ended", false)):
		state.log_event("6.0f：可继续动同一堆或任意己方堆，也可宣布结束")
	return r


func runup_assemble(state, hx: String) -> Dictionary:
	return runup.assemble(state, hx)


func runup_declare_done(state) -> Dictionary:
	return runup.declare_done(state)


## 10 个战争回合（1.2a）；空战模块按 tracks 数据给出上限。
func war_turn_cap() -> int:
	return int(airwar.war_turn_cap())


func on_phase_begin(state, side: String, phase_id: String) -> void:
	# Forced-loss protection is combat-scoped; drop it once a new phase begins.
	_loss_plan.clear()
	# 6.0e：每一个 Run-Up 移动阶段都从「还没开堆」重来。
	if mode == "runup" and phase_id == "movement":
		runup.begin_phase(state)
	# 1.3 Run-Up：每方的 Reinforcements（both types，2.3b & 5.3）在该方 reinforcement 相位
	# （R3 勘误后排在 Movement 之前）。空军 → Available Box；Special Assets → 2.3b 二选一。
	if mode == "runup" and phase_id == "reinforcement" and state != null:
		_run_arrivals(state, side, "runup", runup_turn)
	# 7.4：Ground Strikes 阶段结束进入 Movement 时，本方 Strike Box 里没出击的
	# 飞机全部回 Available Box（本回合不再出击，次回合重新指派）。
	if mode == "war" and phase_id == "movement" and state != null:
		var unused: Array = airwar.return_unused_strikes(side)
		if not unused.is_empty():
			state.log_event("7.4 Ground Strikes 结束：%s 架未出击飞机回 Available Box（%s）" % [
				unused.size(), ", ".join(unused)])


func on_player_turn_end(state, side: String) -> void:
	if mode == "runup":
		# Tension roll at the end of each Run-Up turn (after the second side).
		if side == _second_side():
			# 6.1：每个 Run-Up 回合末按当前紧张度档掷 1 骰；进到第 5 档就跳过 Run Up
			# Turn End（不推进回合标记），立刻执行 6.3。
			var roll: int = state.roll_d6()
			var before := tension
			tension = rules.tension_next(tension, roll)
			state.log_event("Run-Up %d 结束：紧张度骰 %d，%d→%d" % [runup_turn, roll, before, tension])
			state.push_notice("紧张度骰 %d：紧张度 %d → %d（满 5 即开战）" % [roll, before, tension],
				"6.1 紧张度")
			if tension >= 5:
				_outbreak(state)
			else:
				runup_turn += 1
				# 1.2a：Run-Up 回合数可变、战争回合固定 —— 还没开战时末回合跟着 Run-Up 往后挪
				# （下一回合起至少还能再打 war_turn_cap() 个），否则 Run-Up 拖过名义长度，
				# 会在 _end_player_turn 的末回合判定里被提前终局。开战后 outbreak() 会重设。
				scenario["lastTurn"] = max(int(scenario.get("lastTurn", 0)),
					int(state.turn) + 1 + war_turn_cap())
	else:
		# War: 1.4 Turn End 顺序：NATO Collapse Check（8.2）→ Chem 标记移除（7.5d）。
		if side == _second_side():
			_collapse_check(state)
			var chem_n: int = munitions.remove_chem()
			if chem_n > 0:
				state.log_event("7.5d 回合结束：移除 %d 枚 Chem 标记（Nuke 永久保留）" % chem_n)
			war_turn += 1


func _first_side() -> String:
	return str(scenario.get("firstSide", "nato"))


func _second_side() -> String:
	return "wp" if _first_side() == "nato" else "nato"


## 该方在指定 Run-Up 回合实际有空军 / 特种资产增援条目（用于补发计数与跳过空组）。
func _has_runup_arrival(side: String, turn_no: int) -> bool:
	for a in scenario.get("airReinforcements", []):
		if a is Dictionary and str(a.get("side", "")) == side \
				and str(a.get("period", "")) == "runup" \
				and int(a.get("periodTurn", 0)) == turn_no:
			return true
	for b in scenario.get("specialReinforcements", []):
		if b is Dictionary and str(b.get("side", "")) == side \
				and str(b.get("period", "")) == "runup" \
				and int(b.get("periodTurn", 0)) == turn_no:
			return true
	return false


## 6.2b / 6.3：开战时把尚未到期的 Run-Up 空军 / 特种资产增援也立即放完。
## 常规增援批次由 runup.outbreak() 统一落到 Entry Area；这里按剧本里所有
## period=="runup" 的到达回合补齐尚未记账的 (airReinforcements / specialReinforcements)，
## arrival_done 保证已经到过的回合不会重复发。
func _flush_remaining_runup_arrivals(state) -> int:
	if state == null:
		return 0
	var turns: Array = []
	for a in scenario.get("airReinforcements", []):
		if a is Dictionary and str(a.get("period", "")) == "runup":
			var t := int(a.get("periodTurn", 0))
			if t > 0 and not turns.has(t):
				turns.append(t)
	for b in scenario.get("specialReinforcements", []):
		if b is Dictionary and str(b.get("period", "")) == "runup":
			var t := int(b.get("periodTurn", 0))
			if t > 0 and not turns.has(t):
				turns.append(t)
	turns.sort()
	var flushed := 0
	for t in turns:
		for sd in side_ids():
			var side := str(sd)
			if not _has_runup_arrival(side, int(t)):
				continue
			var key := "runup|%d|%s" % [int(t), side]
			if bool(arrival_done.get(key, false)):
				continue
			_run_arrivals(state, side, "runup", int(t))
			flushed += 1
	return flushed


func _outbreak(state) -> void:
	# 6.2b 的补发与 6.3 的常规增援落地同属一次“转入战争”状态变更：先压
	# 撤销快照，再补齐空军/特种资产和常规批次，撤销时整步回退。
	state.push_undo("6.3 转入战争")
	var arrivals := _flush_remaining_runup_arrivals(state)
	var r: Dictionary = runup.outbreak(state, false)
	mode = "war"
	war_turn = 1
	state.log_event("紧张度达到 5（6.1）：执行 6.3 — 剩余 Run-Up 增援落地 %d 个（%d 批）、"
		% [int(r.get("placed", 0)), int(r.get("groups", 0))]
		+ "空军/特种资产补发 %d 组、战争增援重排 %d 批、回合标记重置为战争回合 1（末回合 %d）" % [
			arrivals, int(r.get("retimed", 0)), int(r.get("lastTurn", 0))])
	state.push_notice("紧张度达 5：战争爆发（6.3），剩余 Run-Up 增援落地 %d 个" % int(r.get("placed", 0)),
		"6.3 开战")
	# 6.3 之后 7.0 全部生效：空战/特种弹药/登陆/天气从第一个战争回合起按 1.4 跑。


func _collapse_check(state) -> void:
	var v: Dictionary = scenario.get("victory", {})
	if str(v.get("type", "")) != "victoryReasons":
		return
	var berlin: Array = v.get("berlinTriggerHexes", [])
	var berlin_held := not berlin.is_empty()
	# 8.1：WP units currently occupy 柏林四格（按实际 WP 单位，不看 control）；8.3 核袭例外只用于 8.2 理由格。
	for hx in berlin:
		if not rules.wp_occupies_hex(state, str(hx)):
			berlin_held = false
			break
	var reasons := rules.collapse_reason_count(state, berlin, munitions)
	# 8.1: need Berlin four hexes + at least one Victory Reason to roll.
	if not berlin_held or reasons < 1:
		return
	var roll: int = state.roll_d6()
	if roll <= reasons:
		state.game_over = true
		collapsed = true
		collapse_turn = war_turn
		collapse_roll = roll
		collapse_reasons = reasons
		state._log("NATO 崩溃（骰 %d ≤ 理由 %d）：华约胜。" % [roll, reasons])
		state.push_notice("崩溃检定骰 %d ≤ 胜利理由 %d：NATO 崩溃，华约胜（8.2）" % [roll, reasons],
			"8.2 崩溃检定")
	else:
		state._log("NATO 崩溃检定失败（骰 %d > 理由 %d）。" % [roll, reasons])
		state.push_notice("崩溃检定骰 %d > 胜利理由 %d：未崩溃，继续" % [roll, reasons],
			"8.2 崩溃检定")


# ---------------------------------------------------------------- work state snapshot
func capture_work_state() -> Dictionary:
	return {"mode": mode, "tension": tension, "air_sup_idx": air_sup_idx,
			"weather_state": weather_state, "runup_turn": runup_turn, "war_turn": war_turn,
			"last_turn": int(scenario.get("lastTurn", 0)) if scenario is Dictionary else 0,
			"special_choice": special_choice.duplicate(), "special_arrived": special_arrived.duplicate(true),
			"special_pending": special_pending.duplicate(true),
			"arrival_done": arrival_done.duplicate(), "pomcus_enabled": pomcus_enabled,
			"alternate_setup_enabled": alternate_setup_enabled,
			"collapsed": collapsed, "collapse_turn": collapse_turn,
			"collapse_roll": collapse_roll, "collapse_reasons": collapse_reasons,
			"airwar": airwar.snapshot(), "munitions": munitions.snapshot(),
			"landings": landings.snapshot(), "runup": runup.snapshot()}


func restore_work_state(s: Dictionary) -> void:
	mode = str(s.get("mode", "war"))
	tension = int(s.get("tension", 0))
	air_sup_idx = int(s.get("air_sup_idx", 2))
	weather_state = str(s.get("weather_state", "Fair"))
	runup_turn = int(s.get("runup_turn", 0))
	war_turn = int(s.get("war_turn", 1))
	special_choice = (s.get("special_choice", {}) as Dictionary).duplicate() \
		if s.get("special_choice") is Dictionary else {}
	special_arrived = (s.get("special_arrived", []) as Array).duplicate(true) \
		if s.get("special_arrived") is Array else []
	special_pending = (s.get("special_pending", []) as Array).duplicate(true) \
		if s.get("special_pending") is Array else []
	arrival_done = (s.get("arrival_done", {}) as Dictionary).duplicate() \
		if s.get("arrival_done") is Dictionary else {}
	pomcus_enabled = bool(s.get("pomcus_enabled", false))
	alternate_setup_enabled = bool(s.get("alternate_setup_enabled", false))
	collapsed = bool(s.get("collapsed", false))
	collapse_turn = int(s.get("collapse_turn", 0))
	collapse_roll = int(s.get("collapse_roll", 0))
	collapse_reasons = int(s.get("collapse_reasons", 0))
	# 6.3 开战会把末回合改成 epoch + 战争回合数；撤回跨开战的那一步时一并还原。
	if s.has("last_turn") and scenario is Dictionary:
		scenario["lastTurn"] = int(s.get("last_turn", scenario.get("lastTurn", 0)))
	if s.has("airwar"):
		airwar.restore(s.get("airwar", {}) as Dictionary)
		air_sup_idx = airwar.sup_idx
		weather_state = airwar.weather
	if s.has("munitions"):
		munitions.restore(s.get("munitions", {}) as Dictionary)
	if s.has("landings"):
		landings.restore(s.get("landings", {}) as Dictionary)
	if s.has("runup"):
		runup.restore(s.get("runup", {}) as Dictionary)


# ---------------------------------------------------------------- hex notation
## Printed A.BB -> map key A.B (strip leading zero on the column part).
func normalize_hex(raw: String, _hexes: Dictionary) -> String:
	var s := str(raw).strip_edges()
	if not s.contains("."):
		return s
	var p := s.split(".")
	if p.size() != 2:
		return s
	return "%d.%d" % [int(p[0]), int(p[1])]


# ---------------------------------------------------------------- movement / terrain
func terrain_mp(tec: Dictionary, terrain: String, _weather: String, motorized: bool = false,
		_unit_def: Dictionary = {}) -> float:
	return IcTablesScript.terrain_mp(tem, terrain, motorized)


func road_mp(_tec: Dictionary, kind: String, _weather: String, _motorized: bool = false) -> float:
	return IcTablesScript.road_mp(kind, era(), rules.roads)


func edge_cost(kind: String, _weather: String, _udef: Dictionary = {}) -> float:
	return IcTablesScript.hexside_mp_cost(kind)


func _edge_pair_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func _is_canal_edge(a: String, b: String) -> bool:
	return ELBE_SEITENKANAL_EDGES.has(_edge_pair_key(a, b))


## 3.1j：Elbe-Seitenkanal 只在 1975+ 存在；早年代把该格边的 river 效果整条抹掉。
func _effective_edge_kind(state, from_hx: String, to_hx: String) -> String:
	var kind := str(state.edge_kind(from_hx, to_hx))
	if era() < ELBE_SEITENKANAL_MIN_YEAR and _is_canal_edge(from_hx, to_hx):
		var toks: Array = IcTablesScript.edge_tokens(kind)
		toks.erase("river")
		return "+".join(PackedStringArray(toks))
	return kind


## Precise step cost: multi-terrain takes the highest MP (3.1b); road class by
## print color + scenario year (3.1h / 4.3d); air-mobile pays a flat 1 per hex.
## 3.1i ferry is a one-shot flat 3 MP crossing; engineer/blown-bridge cases fall
## through to the core (return null).
func movement_step_cost(state, uid: String, from_hx: String, to_hx: String):
	var udef: Dictionary = state.unit_def(uid)
	if bool(udef.get("air_mobile", false)):
		return 1.0
	var ek: String = _effective_edge_kind(state, from_hx, to_hx).to_lower()
	if ek.contains("ferry"):
		return 3.0
	var motorized := bool(udef.get("motorized", false))
	var tnames: Array = state.terrain_names(to_hx)
	var terrain_cost := 0.0
	for t in tnames:
		terrain_cost = maxf(terrain_cost, IcTablesScript.terrain_mp(tem, str(t), motorized))
	if terrain_cost <= 0.0:
		terrain_cost = 1.0
	var edge := edge_cost(ek, state.weather, udef)
	if edge >= IMPASSABLE:
		return IMPASSABLE
	var best := terrain_cost + edge
	# road along the hexside cancels hex terrain (not an uncancelled river).
	var road_cost := _road_cost_for_edge(state, from_hx, to_hx)
	if road_cost >= 0.0:
		best = minf(best, road_cost + edge)
	if best >= IMPASSABLE:
		return IMPASSABLE
	var cost := maxf(best, 0.0)
	if state.is_enemy_zoc(to_hx, state.unit_side(uid)) and not _ignores_zoc(udef):
		cost += state.series.zoc_mp_cost()
	return cost


func _road_cost_for_edge(state, from_hx: String, to_hx: String) -> float:
	var kind: String = state.edge_kind(from_hx, to_hx).to_lower()
	var toks := kind.split("+")
	var has_rail := false
	var colors: Array = []
	for t in toks:
		var s := str(t).strip_edges()
		if s == "railroad":
			has_rail = true
		elif s == "road_white":
			colors.append("White")
		elif s == "road_gray":
			colors.append("Grey")
		elif s == "road_yellow":
			colors.append("Yellow")
		elif s.begins_with("road"):
			colors.append("Grey")
	if colors.is_empty() and not has_rail:
		if not _is_autobahn_break(state, from_hx, to_hx):
			return -1.0
		# 4.3d：早年代剧本（剧本数据 autobahnBreaks）这几对格边的白主路没被铁幕切断 → 按白主路走。
		colors.append("White")
	var primary_colors := rules.road_primary_colors(era())
	var mp: Dictionary = rules.roads.get("mp", {})
	var primary := 0.5
	var secondary := 1.0
	var best := IMPASSABLE
	for c in colors:
		var rate := primary if c in primary_colors else secondary
		best = minf(best, rate)
	if has_rail:
		best = minf(best, primary)
	return best


func _ignores_zoc(udef: Dictionary) -> bool:
	return bool(udef.get("air_mobile", false))


## 4.3d "No Autobahn Breaks"：剧本 `autobahnBreaks` 列出的格边（只有 10.1/10.2 有数据，
## 照原文三对：38.17/38.18、31.21/31.22、27.16/26.16）白主路连续、不算断。键同 runup.gd
## `_edge_key`（字符串序小者在前）。其他剧本该字段为空 → 照地图库原样（这三对边无路）。
func _is_autobahn_break(state, from_hx: String, to_hx: String) -> bool:
	if state == null:
		return false
	var raw = state.scenario.get("autobahnBreaks", [])
	if not (raw is Array) or (raw as Array).is_empty():
		return false
	var key := from_hx + "|" + to_hx if from_hx < to_hx else to_hx + "|" + from_hx
	return (raw as Array).has(key)


func ignore_movement_zoc(_state, uid: String) -> bool:
	return bool(_state.unit_def(uid).get("air_mobile", false))


func movement_ignores_enemy(_state, uid: String, _other: String = "") -> bool:
	return bool(_state.unit_def(uid).get("air_mobile", false))


## 5.2：Air Mobile 不受地形与格边花费影响，移动/撤退每格 1 MP。
func movement_ignores_terrain(_state, uid: String) -> bool:
	return bool(_state.unit_def(uid).get("air_mobile", false))


## 5.2 / 7.1：Air Mobile 撤退无视敌 ZOC，永不适用 SCS 9.1d 落损。
func retreat_ignores_enemy(_state, uid: String) -> bool:
	return bool(_state.unit_def(uid).get("air_mobile", false))


func _hex_is_prohibited(state, hx: String) -> bool:
	if state == null or not state.hexes.has(hx):
		return false
	return IcTablesScript.any_terrain_prohibited(tem, state.terrain_names(hx))


## 5.2：Air Mobile 可飞越敌军占格/Prohibited 地形，但绝不能停在那里。
## 普通地面单位受 TEM 的 P 列（Ocean）限制，由 IcTables.terrain_mp 返回禁入。
func move_block_reason(state, uid: String, hx: String) -> String:
	if state == null:
		return ""
	if _is_forbidden_country(state, hx):
		return "3.1g：禁止进入瑞士/瑞典"
	var cur := str(state.unit_state.get(uid, {}).get("hex", ""))
	if cur != "" and _is_nato_west_berlin_exit(state, uid, cur, hx):
		return "3.1e：北约单位不得离开西柏林进入东德"
	if not bool(state.unit_def(uid).get("air_mobile", false)):
		return ""
	if _hex_is_prohibited(state, hx):
		return "5.2：空中机动单位不能停在禁入地形（Prohibited）"
	if not state.enemy_units_at(hx, state.unit_side(uid)).is_empty():
		return "5.2：空中机动单位不能停在敌军占格"
	return ""


## 3.1a / 7.2b / TEM：P = Prohibited（Major River / Sea Line）：非 Air Mobile 只能经
## Ferry / Road / RR（或印面 Bridge 特例）跨过或跨边攻击；经 Road / RR 攻击时格边仍提供
## Terrain（Major River / Sea Line）与 No Retreat，只有印面 Bridge（Secondary Road
## Bridge 行 Defender Terrain -）或 Air Mobile 抵消。Ferry 行 Attack Not Allowed Across
## 即使 Air Mobile 也禁止跨边攻击；Ocean（Prohibited 目标格）/ 3.1g 中立国禁止攻击。
func attack_entry_allowed(state, uid: String, from_hx: String, target_hx: String) -> bool:
	if not state.hexes.has(target_hx):
		return false
	if not in_play_area(target_hx) and not state.is_exit_hex(target_hx):
		return false
	if _hex_is_prohibited(state, target_hx) or _is_forbidden_country(state, target_hx):
		return false
	var ek := _effective_edge_kind(state, from_hx, target_hx).to_lower()
	if ek.contains("ferry") and not ek.contains("bridge"):
		return false
	var air_mobile := bool(state.unit_def(uid).get("air_mobile", false))
	if not air_mobile and (ek.contains("major_river") or ek.contains("sea_line")):
		if not ek.contains("bridge") and not IcTablesScript.has_road_or_rail_token(ek):
			return false
	return state.can_enter_for_zoc(uid, from_hx, target_hx)


func can_attack_across_edge(kind: String, _weather: String) -> bool:
	var k := kind.to_lower()
	if k.contains("ferry") and not k.contains("bridge"):
		return false
	return true


## 5.2a：Air Mobile 可从禁入格边发起突袭（ferry 仍属 Attack Not Allowed
## Across，不算可越格边），但不能从 Prohibited 格或敌占格发起/从敌占格突袭敌占格。
func overrun_unit_block_reason(state, uid: String, target_hx: String) -> String:
	if not bool(state.unit_def(uid).get("air_mobile", false)):
		return ""
	var origin := str(state.unit_state.get(uid, {}).get("hex", ""))
	if _hex_is_prohibited(state, origin):
		return "5.2a：空中机动单位不能从禁入格发起突袭"
	var side := str(state.unit_side(uid))
	if not state.enemy_units_at(origin, side).is_empty() and not state.enemy_units_at(target_hx, side).is_empty():
		return "5.2a：空中机动单位不能从敌占格突袭到敌占格"
	return ""


func overrun_entry_allowed(state, uid: String, from_hx: String, target_hx: String) -> bool:
	if _is_forbidden_country(state, target_hx):
		return false
	if _is_nato_west_berlin_exit(state, uid, from_hx, target_hx):
		return false
	var ek := _effective_edge_kind(state, from_hx, target_hx).to_lower()
	if ek.contains("ferry") and not ek.contains("bridge"):
		return false
	if bool(state.unit_def(uid).get("air_mobile", false)):
		return not _hex_is_prohibited(state, target_hx)
	# TEM Secondary Road Bridge[1]：印面桥抵消格边花费，但不因此允许 Overrun。
	if ek.contains("bridge"):
		return false
	return state.can_enter_for_zoc(uid, from_hx, target_hx)


func overrun_special_entry(state, uid: String, target_hx: String) -> Variant:
	if not bool(state.unit_def(uid).get("air_mobile", false)):
		return null
	if _hex_is_prohibited(state, target_hx):
		return IcTablesScript.IMPASSABLE
	return 1.0


# ---------------------------------------------------------------- combat
func combat_shift(terrain: String, tec: Dictionary) -> int:
	return IcTablesScript.combat_shift_left(tec, [terrain]) if era() <= era_split() else 0


func hex_combat_shift(terrain_names: Array, _tec: Dictionary) -> int:
	# 早期年代（era ≤ eraSplit）：守方地形左移一列（-1）；之后：向下移一行（+1，"Shift Only" 行由此进入）；
	# 结算里 resolve_1962 用同一判据，预览/预判与结算因此对得上。
	if not IcTablesScript.defender_terrain(rules.combat_tec(era()), terrain_names):
		return 0
	return -1 if era() <= era_split() else 1


## 3.1a + TEC 两份战斗表共用的 Key[1] 原文（见 tec_combat_*.json notes）：
## "This is Hexside Terrain, so it only applies as Terrain if all attacking units
## are attacking across hexside this or other terrain features."
## → 全部攻方各自跨到「某一种」格边战斗地形即生效，所跨类型可以不同（如有人跨
## River/Canal、有人跨 Major River）；只要有一个攻方没跨格边地形就整体不生效。
## 攻击方中有 Air Mobile 单位时一律抵消一切格边战斗地形效果。
## 返回全部实际涉及的格边地形名（去重、按攻方顺序），供 7.2b 一次下移与 3.1c 不退判定。
func hexside_combat_terrains(state, target_hx: String, attacker_ids: Array) -> Array:
	var out: Array = []
	if attacker_ids.is_empty():
		return out
	for raw in attacker_ids:
		var uid := str(raw)
		if bool(state.unit_def(uid).get("air_mobile", false)):
			return []
		var from_hx := str(state.unit_state.get(uid, {}).get("hex", ""))
		if from_hx == "" or from_hx == target_hx:
			return []
		var t := IcTablesScript.hexside_combat_terrain(_effective_edge_kind(state, from_hx, target_hx))
		if t == "":
			return []
		if not out.has(t):
			out.append(t)
	return out


## 兼容入口：单类时返回该类名，混跨多类时以 " + " 连接（仅供展示/回归比对）。
func hexside_combat_terrain(state, target_hx: String, attacker_ids: Array) -> String:
	return " + ".join(PackedStringArray(hexside_combat_terrains(state, target_hx, attacker_ids)))


## 7.2b：格内 + 格边地形同时成立也只下移一次；格内地形已下移时这里不再加。
func combat_shift_for(state, attacker_ids: Array, defender_hx: String) -> int:
	var hs := hexside_combat_terrains(state, defender_hx, attacker_ids)
	if hs.is_empty():
		return 0
	var tec := rules.combat_tec(era())
	if IcTablesScript.defender_terrain(tec, state.terrain_names(defender_hx)):
		return 0
	if not IcTablesScript.defender_terrain(tec, hs):
		return 0
	return -1 if era() <= era_split() else 1


## 3.1c / 7.2d：守方格内或格边（3.1a）No Retreat 地形均使守方不掷撤退骰。
func combat_no_retreat(state, target_hx: String, attacker_ids: Array) -> bool:
	var tec := rules.combat_tec(era())
	if IcTablesScript.no_retreat_terrain(tec, state.terrain_names(target_hx)):
		return true
	return IcTablesScript.no_retreat_terrain(tec, hexside_combat_terrains(state, target_hx, attacker_ids))


func hex_barrage_mod(_terrain_names: Array, _tec: Dictionary) -> int:
	return 0


func barrage_mod(_terrain: String, _tec: Dictionary) -> int:
	return 0


## 展示用（盘面格号小窗）：IC 的格内地形只有「防御方地形 / 无效果」二值，
## 且战斗表按年代分代，所以按当前年代选战斗表判，
## 不用基类按位移负数折算的口径。只在界面用，不参与任何判定。
func terrain_attack_penalty(terrain: String, _tec: Dictionary) -> float:
	return 1.0 if IcTablesScript.defender_terrain(rules.combat_tec(era()), [terrain]) else 0.0


## Early-era abbreviated supply: CRT DRM from defender/attacker OOS at combat instant.
func combat_roll_modifier_at(state, target_hx: String, attacker_ids: Array, _overrun: bool = false) -> int:
	var parts := combat_drm_parts(state, target_hx, attacker_ids)
	if parts.is_empty():
		return 0
	return int(parts.get("drm", 0))


## 展示用（指派卡 / 结算卡）：把早期那段 2d6 DRM 拆成来源，判定仍走 combat_roll_modifier_at。
## 后期走三段骰表、根本没有 2d6 DRM，返回空字典，界面据此不写 DRM 行。
func combat_drm_parts(state, target_hx: String, attacker_ids: Array) -> Dictionary:
	if era() > era_split():
		return {}
	var def_oos := _trace_oos(state, target_hx, "wp" if _def_side(state, target_hx) == "wp" else "nato")
	var any_oos := false
	var all_oos := true
	var seen := {}
	for uid in attacker_ids:
		var hx: String = str(state.unit_state[uid]["hex"])
		if seen.has(hx):
			continue
		seen[hx] = true
		var oos := _trace_oos(state, hx, state.unit_side(uid))
		if oos:
			any_oos = true
		else:
			all_oos = false
	var a_state := "None"
	if any_oos:
		a_state = "All" if all_oos else "Some"
	if not def_oos:
		return {"drm": rules.drm_1945(false, "Any" if any_oos else "None"),
			"defender_oos": false, "attacker_oos": a_state}
	return {"drm": rules.drm_1945(true, a_state), "defender_oos": true, "attacker_oos": a_state}


func _def_side(state, hx: String) -> String:
	var us: Array = state.hex_units(hx)
	return state.unit_side(us[0]) if not us.is_empty() else "wp"


## 4.3h：EZOC 阻挡补给迹线，但格内有友军单位时该格 EZOC 被抵消。
func _supply_trace_allowed(state, side: String, hx: String) -> bool:
	if not state.is_enemy_zoc(hx, side):
		return true
	return not state.hex_units_side(hx, side).is_empty()


## Abbreviated trace (4.3h): a hex is OOS if it cannot reach a friendly map-edge supply
## hex as per the SCS series supply rules — enemy-occupied hexes block the trace, EZOCs
## block unless a friendly unit negates the EZOC in that hex, and the trace still has to
## be able to enter each hex (hexside/terrain passability; uid="" = no unit).
##
## 补给迹线按「先算好、战斗时结算」处理（4.3g/4.3h 的 DRM 只在战斗掷骰那一步用）：
## 逐边可通行口径（uid="" 只看地貌/格边/天气，与单位位置无关）按天气缓存整回合，
## 可达集合按「边版本 + 状态版本」缓存，走子/结算后只重跑轻量 BFS。
## 不缓存会把每次进攻预览拖成 2–3 次全图 BFS（2017 格 / 12102 条边，约 130ms/次）。
var _trace_edge_cache: Dictionary = {}
var _trace_edge_epoch := ""
var _trace_reach_cache: Dictionary = {}
var _trace_unit_cache: Dictionary = {}


## 只有真正的对局状态（带 `state_revision` 版本号）才走缓存：测试桩对象每次改动不一定
## 会推进版本号，缓存会让它读到旧结果，所以那边一律现算。
func _trace_cacheable(state) -> bool:
	return state != null and state.get("state_revision") != null


## 本方/敌方单位所在格集合，按状态版本缓存一次（`hex_units()` 每次都要扫全部单位，
## 在 1.2 万条边的 BFS 里逐边调用是补给迹线的主要开销）。
func _trace_unit_maps(state, side: String) -> Dictionary:
	var key := "%s|%d" % [side, int(state.state_revision)]
	if _trace_unit_cache.has(key):
		return _trace_unit_cache[key]
	var enemy := {}
	var friend := {}
	for uid in state.unit_state:
		if not state.is_alive(uid):
			continue
		var hx := str(state.unit_state[uid].get("hex", ""))
		if hx == "" or not state.hexes.has(hx):
			continue
		if state.unit_side(str(uid)) == side:
			friend[hx] = true
		else:
			enemy[hx] = true
	var out := {
		"enemy": enemy,
		"friend": friend,
		# 4.3h：EZOC 阻挡迹线，格内有友军单位时该格 EZOC 被抵消。
		"ezoc": state.zoc_hexes(state.other_side(side)),
	}
	if _trace_unit_cache.size() > 6:
		_trace_unit_cache.clear()
	_trace_unit_cache[key] = out
	return out


## 逐边口径的缓存版本：只由会改变「格边能不能进」的全局量决定（天气/架桥/工兵作业）。
func _trace_edge_epoch_now(state) -> String:
	var eng = state.get("engineer_works")
	return "%s|%s|%d" % [str(state.get("weather")), str(state.get("pontoon_ready")),
		0 if not (eng is Array) else int(eng.size())]


func _trace_edge_ok(state, side: String, from_hx: String, to_hx: String) -> bool:
	# 有炸桥/浮桥模块的作品，格边可通行会随桥的状态变化（远不止天气），这里不缓存。
	if not _trace_cacheable(state) or state.get("bridges_mod") != null:
		return state.can_enter_for_zoc("", from_hx, to_hx, side)
	var epoch := _trace_edge_epoch_now(state)
	if epoch != _trace_edge_epoch:
		_trace_edge_epoch = epoch
		_trace_edge_cache.clear()
		_trace_reach_cache.clear()
	var key := side + "|" + from_hx + ">" + to_hx
	if _trace_edge_cache.has(key):
		return bool(_trace_edge_cache[key])
	var ok: bool = state.can_enter_for_zoc("", from_hx, to_hx, side)
	_trace_edge_cache[key] = ok
	return ok


## 从本方补给源沿迹线能走到的格集合（含源格）。本方在地图上没有任何补给源时返回
## `{"__none__": true}`（旧口径里这时所有格都算通补）；有源但全被敌方占格/EZOC 掐掉时
## 返回空字典，表示处处断补。
const TRACE_NO_SOURCE := "__none__"


func _trace_reach(state, side: String) -> Dictionary:
	var cacheable := _trace_cacheable(state)
	var key := "%s|%s|%d" % [side, _trace_edge_epoch_now(state),
		0 if not cacheable else int(state.state_revision)]
	if cacheable and _trace_reach_cache.has(key):
		return _trace_reach_cache[key]
	var sources := supply_sources(state.hexes, side)
	if sources.is_empty():
		var none := {TRACE_NO_SOURCE: true}
		if cacheable:
			_trace_reach_cache[key] = none
		return none
	# 敌方占格阻挡 + EZOC（有友军单位则抵消）：真实状态走预处理集合，桩对象走现算。
	var blocked: Callable
	var allowed: Callable
	if cacheable:
		var maps := _trace_unit_maps(state, side)
		var enemy_at: Dictionary = maps["enemy"]
		var friend_at: Dictionary = maps["friend"]
		var ezoc: Dictionary = maps["ezoc"]
		blocked = func(hx: String) -> bool: return enemy_at.has(hx)
		allowed = func(hx: String) -> bool: return not (ezoc.has(hx) and not friend_at.has(hx))
	else:
		blocked = func(hx: String) -> bool: return not state.enemy_units_at(hx, side).is_empty()
		allowed = func(hx: String) -> bool: return _supply_trace_allowed(state, side, hx)
	var reachable := {}
	var queue: Array = []
	for raw in sources:
		var s := str(raw)
		if not state.hexes.has(s) or reachable.has(s):
			continue
		if blocked.call(s) or not allowed.call(s):
			continue
		reachable[s] = true
		queue.append(s)
	var head := 0
	while head < queue.size():
		var cur := str(queue[head])
		head += 1
		for nb in HexGridScript.neighbors(cur):
			var nk := str(nb)
			if nk == "" or reachable.has(nk) or not state.hexes.has(nk):
				continue
			if blocked.call(nk) or not allowed.call(nk):
				continue
			if not _trace_edge_ok(state, side, cur, nk):
				continue
			reachable[nk] = true
			queue.append(nk)
	if not cacheable:
		return reachable
	# 只留最近两个版本（当前 + 上一版），免得反复走子把缓存撑大。
	if _trace_reach_cache.size() > 2:
		_trace_reach_cache.clear()
	_trace_reach_cache[key] = reachable
	return reachable


func _trace_oos(state, hx: String, side: String) -> bool:
	var reachable := _trace_reach(state, side)
	if reachable.has(TRACE_NO_SOURCE):
		return false
	return not reachable.has(hx)


## 当前剧本年代该查的那张 CRT（crt.json 容器 → 单表）：早期年代 → 2d6 表（4.3g），
## 之后 → 三段骰表（7.2）。由通规 load_work 的 crt_for_scenario 钩子调用。
func crt_for_scenario(crt_data: Dictionary, _scenario: Dictionary) -> Dictionary:
	return IcTablesScript.crt_for_era(crt_data, era(), era_split())


## 1962-1989 three-roll CRT via the generic work-resolver hook. 5.2a「Normal SCS
## requirements apply」：突袭一样按 7.2 的三段骰程序结算，不排除。
func roll_combat_work(state, target_hx: String, attacker_ids: Array, is_overrun: bool) -> Dictionary:
	if era() <= era_split():
		return {}
	var d := rules.resolve_1962(state, target_hx, attacker_ids, is_overrun, era())
	_loss_plan = d.get("ic_protect", {})
	return d


## 早期年代 CRT 图例：r = 守方撤退 3 格（No Retreat 地形时忽略该 r）。通规裸 r 记 1 格，这里放大。
func retreat_steps(_weather: String, steps: int) -> int:
	return steps * 3 if era() <= era_split() else steps


## 2.1e：0 MA 地面单位永不撤退；早期年代 No Retreat 地形里的守军不吃 r
## （4.3g 沿用该 CRT 图例）；之后年代的 No Retreat 在 resolve_1962 内判。
## 2.1e：0 MA 单位永不撤退，也不能作为撤退移动的发起者。
func can_retreat_unit(state, uid: String) -> bool:
	var mv = state.unit_def(uid).get("movement", 0)
	if mv == null:
		return false
	if mv is String and not str(mv).is_valid_float():
		return false
	return float(mv) > 0.0


func retreating_units(state, ids: Array) -> Array:
	var out: Array = []
	var early := era() <= era_split()
	for uid in ids:
		var mv = state.unit_def(str(uid)).get("movement", 0)
		if mv is String and not str(mv).is_valid_float():
			continue
		if mv == null or float(mv) <= 0.0:
			continue
		var hx := str(state.unit_state.get(uid, {}).get("hex", ""))
		if early and IcTablesScript.no_retreat_terrain(rules.combat_tec(era()), state.terrain_names(hx)):
			continue
		out.append(str(uid))
	return out


## 3.1g：被迫退入 Switzerland / Sweden 的单位直接移出（不按普通阻挡折损）。
func retreat_eliminates_unit(state, uid: String, cur: String, outward: Array) -> bool:
	var side := str(state.unit_side(uid))
	var forced_neutral := false
	for raw in outward:
		var nb := str(raw)
		if not state.hexes.has(nb):
			continue
		if _is_forbidden_country(state, nb):
			if state.enemy_units_at(nb, side).is_empty() \
					and state.stack_count(nb, side) == 0 \
					and state.can_enter_for_zoc(uid, cur, nb) \
					and not state.is_enclosed_hex(nb):
				forced_neutral = true
			continue
		if state.is_enclosed_hex(nb):
			continue
		if not state.can_enter_for_zoc(uid, cur, nb):
			continue
		if move_block_reason(state, uid, nb) != "":
			continue
		if not state.enemy_units_at(nb, side).is_empty():
			continue
		# 还有普通可退格：不算被迫退入中立国。
		return false
	return forced_neutral


func protected_from_combat_loss(_state, uid: String) -> bool:
	return _loss_plan.has(uid)


## 7.2a：三骰程序里战损由骰子点名（攻方每堆的参战堆顶、守方逐个单位），
## 拥有者没有“换个人吃”的余地，所以这一侧的减损不需要玩家指派。
## 返回本次战斗该侧必须承担的算子（每枚一点）；不适用时返回空数组（走通规 8.0 的年代仍要选）。
func forced_combat_loss_units(_state, d: Dictionary, prefix: String) -> Array:
	if not d.has("ic_protect"):
		return []
	# 7.2a 精确点名：rules.resolve_1962 直接给出中签名单（攻方堆顶 / 守方单位），
	# 优先用它；「全体中签 → 无保护单位」的空保护集不再被误判成不需要自动落账。
	var named_key := "ic_named_def" if prefix == "def" else "ic_named_atk"
	if d.has(named_key):
		var named: Array = []
		for uid in d.get(named_key, []):
			var nid := str(uid)
			if nid != "" and not named.has(nid):
				named.append(nid)
		if named.size() != int(d.get("%s_loss" % prefix, 0)):
			return []
		return named
	var protect: Dictionary = d.get("ic_protect", {}) if d.get("ic_protect") is Dictionary else {}
	if protect.is_empty():
		return []
	var key := "defender_ids" if prefix == "def" else "attacker_ids"
	var out: Array = []
	for uid in d.get(key, []):
		var id := str(uid)
		if not protect.has(id) and not out.has(id):
			out.append(id)
	if out.size() != int(d.get("%s_loss" % prefix, 0)):
		return []
	return out


# ---------------------------------------------------------------- overrun
func overrun_requires_exploit() -> bool:
	return true


func overrun_state(_terrain: String, _tec: Dictionary) -> int:
	return 1


func unit_overrun_allowed(_state, _uid: String) -> bool:
	# 6.0c：Run-Up 只能移动 / 增援 / 整备，绝无战斗（含移动阶段发起的 Overrun）。
	if mode == "runup":
		return false
	# 5.2a：Air Mobile 可随堆叠参与 Overrun（限制见 overrun_unit_block_reason）。
	return true


# ---------------------------------------------------------------- supply
## IC does not use lingering SCS supply: the early era is abbreviated (combat-instant
## DRM only), 1962+ uses no SCS supply trace. Treat units as supplied; the early-era DRM
## is computed at combat via combat_roll_modifier.
func supply_rules_ready(_side: String = "") -> bool:
	return false


## 1.2d：初期纪元之后的场次完全不用 SCS 12.0–12.2，没有通补/断补这回事，整图补给迹线
## 一次 0.3–0.4 s 纯属白算，冷战各场次直接关掉（AI 视为全通补）。
## 只有初期纪元（era_split 之前的两场开局）按 4.3h 的简版迹线在战斗瞬间算 DRM，保留迹线。
func uses_supply_trace(_side: String = "") -> bool:
	return era() <= era_split()


## 4.3h：双方各自沿自己的友善地图边缘格补给（NATO 西缘 B=35；WP 东缘 = 最东的边缘列）。
## 东缘按格邻接表判：东邻（nb[0]，地图 A 行自下而上 / B 列自东向西安放）不在图上才算边缘格，
## 且只取 B<=1 的边列——live 的 00 半格列入库（如 30.0 Wrocław）后，偶数行 B=0 是东缘、
## 偶数行 B=1 已不是边缘（不再算补给源）。
func supply_sources(hexes: Dictionary, side: String) -> Array:
	var out: Array = []
	var wp := side == "wp"
	for hx in hexes:
		var h: Dictionary = hexes[hx]
		if not bool(h.get("playable", false)):
			continue
		if wp:
			if _is_east_map_edge(hexes, hx, h):
				out.append(str(hx))
		elif int(h.get("B", 0)) == 35:
			out.append(str(hx))
	return out


func _is_east_map_edge(hexes: Dictionary, hx: String, h: Dictionary) -> bool:
	if int(h.get("B", 0)) > 1:
		return false
	var nb: Array = h.get("nb", [])
	if nb.size() != 6:
		return true
	var east := str(nb[0])
	return east == "" or not hexes.has(east)


## cityPoints 胜利条件里「occupying」的阵营：优先读取剧本显式 winnerSide，
## 否则由 winner 文本归类（The Soviets → wp；NATO / The Western Allies → nato）。
func _victory_winner_side(v: Dictionary) -> String:
	var explicit := str(v.get("winnerSide", ""))
	if explicit == "wp" or explicit == "nato":
		return explicit
	var w := str(v.get("winner", "")).to_lower()
	if w.contains("soviet") or w.contains("warsaw") or w == "wp":
		return "wp"
	return "nato"


## 主胜利条件（8.0）中文口径：WorkCatalog 拼 victoryText 用（剧本页简报），
## 以及 VictoryDetails 拼「胜利条件」逐条用（对局胜利窗）。
func main_victory_text(v: Dictionary) -> String:
	return rules.main_victory_text(v) if rules != null else ""


func main_victory_lines(v: Dictionary) -> Array:
	return rules.main_victory_lines(v) if rules != null else []


## cityPoints（10.1 / 10.2 / 10.6 / 10.8）的中文条件行，VictoryDetails「胜利条件」段用。
## 原文口径：剧本结束时由胜方「occupying」城市格，每格 1 分（按格内实际单位，不看 control，
## 也不要求同一城市的多个格全占）；未达标即由另一方获胜。
func city_points_lines(v: Dictionary) -> Array:
	if v.is_empty():
		return []
	var winner_side := _victory_winner_side(v)
	var total := 0
	for loc in v.get("locations", []):
		if loc is Dictionary:
			for _hx in loc.get("hexes", []):
				total += 1
	var of := int(v.get("of", total))
	if of <= 0:
		of = total
	var need := int(v.get("need", of))
	return [
		"胜方：%s —— 剧本结束时占住下列 %d 个城市格中的 %d 个即胜（每格 1 分，按格内实际单位算，不看控制）。" \
			% [side_name(winner_side), of, need],
		"未达标：由另一方获胜；同一城市的多个格逐格计，不要求整座城市全占。",
	]


## ---------------------------------------------------------------- AI 判胜 / 简报
## 战役计划层（AiCampaignPlanner）与评估器（AiEvaluator）共用：
## - 10.x cityPoints：胜利方需实际单位占据 need 个城市格（每格 1 分，不按 control）；
## - 8.x victoryReasons：WP 占满柏林四格 + ≥1 条 8.2 胜利理由取得崩溃检定资格，
##   每战争回合末 WP 掷 1d6 ≤ 当前理由数则 NATO 崩溃；撑过第 10 战争回合 NATO 胜。
## 返回的 paths[].met 始终表示 path.side 是否达成该路径；win_plans 同时给出双方计划。
func ai_victory(state, side: String) -> Dictionary:
	if state == null:
		return {}
	var sc = state.scenario if state.scenario is Dictionary and not state.scenario.is_empty() else scenario
	if not (sc is Dictionary) or (sc as Dictionary).is_empty():
		return {}
	var v = (sc as Dictionary).get("victory", {})
	if not (v is Dictionary):
		return {}
	var vtype := str((v as Dictionary).get("type", ""))
	if vtype == "cityPoints":
		return _ai_victory_city(state, side, sc, v)
	if vtype == "victoryReasons":
		return _ai_victory_reasons(state, side, sc, v)
	return {}


func _ai_victory_city(state, side: String, sc: Dictionary, v: Dictionary) -> Dictionary:
	var winner_side := _victory_winner_side(v)
	var other_side := "wp" if winner_side == "nato" else "nato"
	var need := int(v.get("need", 1))
	var locs: Array = v.get("locations", []) if v.get("locations", []) is Array else []
	var ids: Array = []
	var paths: Array = []
	var total := 0
	var count := 0
	for loc in locs:
		if not (loc is Dictionary):
			continue
		var lname := str(loc.get("name", "?"))
		var hexes: Array = loc.get("hexes", []) if loc.get("hexes", []) is Array else []
		for raw in hexes:
			var hx := str(raw)
			if not state.hexes.has(hx):
				continue
			total += 1
			var met: bool = not state.hex_units_side(hx, winner_side).is_empty()
			if met:
				count += 1
			var pid := "city:" + hx
			ids.append(pid)
			paths.append({"id": pid, "label": "%s %s" % [lname, hx],
				"side": winner_side, "hexes": [hx], "weight": 1.0,
				"kind": "city_hex", "win": true, "met": met})
	if total <= 0:
		return {}
	var of := int(v.get("of", total))
	if of <= 0:
		of = total
	need = clampi(need, 1, total)
	var last_turn: int = int(sc.get("lastTurn", state.turn))
	var remaining: int = maxi(0, last_turn - int(state.turn) + 1)
	var city_plan := {"id": "city_points", "owner": winner_side, "side": winner_side,
		"label": "%s 占 %d/%d 个城市格（每格 1 分）" % [side_name(winner_side), need, of],
		"mode": "count", "count": need, "requires": ids,
		"tier": 2, "latest_turn": last_turn}
	var deny_plan := {"id": "deny_city_points", "owner": other_side, "side": other_side,
		"label": "阻止 %s 占满 %d/%d 个城市格（守住至多 %d 格）" % [
			side_name(winner_side), need, of, need - 1],
		"mode": "all", "negate_plans": ["city_points"],
		"tier": 2, "latest_turn": last_turn}
	var score: int = count if side == winner_side else -count
	var bands: Array = []
	if side == winner_side:
		bands = [
			{"min": -999, "max": need - 1,
				"text": "未达标（占 %d/%d）→ 对手守住" % [count, of]},
			{"min": need, "max": 999,
				"text": "达标：占 %d/%d → %s 胜" % [count, of, side_name(side)]},
		]
	else:
		bands = [
			{"min": -999, "max": -need,
				"text": "%s 已达标（占 %d/%d）→ 对手胜" % [side_name(winner_side), count, of]},
			{"min": -(need - 1), "max": 999,
				"text": "守住：%s 未达 %d 格 → %s 胜" % [
					side_name(winner_side), need, side_name(side)]},
		]
	var notes: Array = [
		"胜利方 %s 需用实际单位占据 %d/%d 个城市格（每个城市格 1 分，不按 control）" % [
			side_name(winner_side), need, of],
		"己方 %s：%s" % [side_name(side),
			"推进并守住城市格直至达标" if side == winner_side \
				else "守住至多 %d 个城市格，使对手达不到 %d 格" % [need - 1, need]],
	]
	return {"source": "ic", "side": side, "victoryType": "cityPoints",
		"winner_side": winner_side, "score": score, "vp": count, "count": count,
		"need": need, "of": of, "bands": bands, "paths": paths,
		"win_plans": [city_plan, deny_plan], "last_turn": last_turn,
		"remaining_turns": remaining, "notes": notes}


func _ai_victory_reasons(state, side: String, sc: Dictionary, v: Dictionary) -> Dictionary:
	var berlin: Array = v.get("berlinTriggerHexes", []) if v.get("berlinTriggerHexes", []) is Array else []
	var reason_items: Array = rules.collapse_reasons(state, berlin, munitions)
	var rmap := {}
	var rlabels := {}
	for item in reason_items:
		if item is Dictionary:
			var rid := str(item.get("id", ""))
			rmap[rid] = bool(item.get("ok", false))
			rlabels[rid] = str(item.get("label", rid))
	var paths: Array = []
	var berlin_ids: Array = []
	var berlin_met_n := 0
	for raw in berlin:
		var hx := str(raw)
		if not state.hexes.has(hx):
			continue
		var met: bool = rules.wp_occupies_hex(state, hx)
		if met:
			berlin_met_n += 1
		var bid := "berlin:" + hx
		berlin_ids.append(bid)
		paths.append({"id": bid, "label": "柏林 " + hx, "side": "wp", "hexes": [hx],
			"weight": 2.2, "kind": "city_hex", "win": true, "met": met})
	var berlin_all: bool = not berlin_ids.is_empty() and berlin_met_n == berlin_ids.size()
	paths.append({"id": "berlin_trigger", "label": "WP 占据柏林全部 %d 格" % berlin_ids.size(),
		"side": "wp", "hexes": [], "weight": 3.0, "kind": "win_all", "met": berlin_all})
	# 8.2 五条理由：战略 2 条不可直接踩点，地理 3 条给出目标格。
	var nuke_ok := bool(rmap.get("natoNuclearRelease", false))
	paths.append({"id": "reason:natoNuclearRelease",
		"label": str(rlabels.get("natoNuclearRelease", "NATO 核释放而 WP 未核释放")),
		"side": "wp", "hexes": [], "weight": 1.0, "kind": "strategic", "met": nuke_ok})
	var chem_ok := bool(rmap.get("natoChemicalRelease", false))
	paths.append({"id": "reason:natoChemicalRelease",
		"label": str(rlabels.get("natoChemicalRelease", "NATO 化释放而 WP 未化释放")),
		"side": "wp", "hexes": [], "weight": 1.0, "kind": "strategic", "met": chem_ok})
	for raw in rules.RUHR_HEXES:
		var hx := str(raw)
		if not state.hexes.has(hx):
			continue
		paths.append({"id": "ruhr:" + hx, "label": "鲁尔 " + hx, "side": "wp",
			"hexes": [hx], "weight": 1.4, "kind": "city_hex", "win": true,
			"met": rules.wp_held_hex(state, hx, munitions)})
	paths.append({"id": "reason:ruhr", "label": str(rlabels.get("ruhr", "鲁尔三城全为 WP 占领")),
		"side": "wp", "hexes": [], "weight": 1.6, "kind": "win_all",
		"met": bool(rmap.get("ruhr", false))})
	# 8.2a 海道：Bornholm + Copenhagen + 北岸八港中任意 6 个。
	var born_hexes: Array = []
	for raw in rules.BORNHOLM_HEXES:
		if state.hexes.has(str(raw)):
			born_hexes.append(str(raw))
	var born_ok: bool = rules.bornholm_wp_controlled(state, munitions)
	paths.append({"id": "sealanes:bornholm", "label": "博恩霍姆岛在 WP 手（无 NATO、至少 1 WP）",
		"side": "wp", "hexes": born_hexes, "weight": 1.0, "kind": "island",
		"win": true, "met": born_ok})
	var cop_hx: String = str(rules.COPENHAGEN_HEX)
	var cop_ok := false
	if state.hexes.has(cop_hx):
		cop_ok = rules.wp_held_hex(state, cop_hx, munitions)
		paths.append({"id": "sealanes:copenhagen", "label": "哥本哈根 " + cop_hx,
			"side": "wp", "hexes": [cop_hx], "weight": 1.2, "kind": "city_hex",
			"win": true, "met": cop_ok})
	var port_hexes: Array = []
	for raw in rules.NORTH_SEA_PORTS:
		if state.hexes.has(str(raw)):
			port_hexes.append(str(raw))
	var held_ports: Array = rules.sea_lane_ports_held(state, munitions)
	var ports_ok: bool = held_ports.size() >= rules.NORTH_SEA_PORTS_NEEDED
	paths.append({"id": "sealanes:ports",
		"label": "北岸八港占任意 %d 个（当前 %d）" % [rules.NORTH_SEA_PORTS_NEEDED, held_ports.size()],
		"side": "wp", "hexes": port_hexes, "weight": 0.9, "kind": "win_count",
		"count": rules.NORTH_SEA_PORTS_NEEDED, "met": ports_ok})
	paths.append({"id": "reason:sea_lanes",
		"label": str(rlabels.get("northernSeaLanes", "Northern Sea Lanes 受威胁（8.2a）")),
		"side": "wp", "hexes": [], "weight": 1.8, "kind": "win_all",
		"met": bool(rmap.get("northernSeaLanes", false))})
	# 8.2 第 5 条：莱茵河以西 ≥3 格（按 live 连续 major_river 干流割线判定，目标格取西岸临河带）。
	var west_count: int = rules.west_of_rhine_hexes(state, munitions)
	var west_hexes: Array = _ai_west_of_rhine_targets(state)
	paths.append({"id": "reason:westOfRhine",
		"label": "%s（当前 %d 格）" % [str(rlabels.get("westOfRhine", "莱茵河以西 ≥3 格")), west_count],
		"side": "wp", "hexes": west_hexes, "weight": 1.3, "kind": "area",
		"win": true, "met": bool(rmap.get("westOfRhine", false))})
	var reason_list: Array = ["natoNuclearRelease", "natoChemicalRelease", "ruhr", "northernSeaLanes", "westOfRhine"]
	var reason_ids: Array = []
	var reason_count := 0
	for rid in reason_list:
		reason_ids.append("reason:" + str(rid))
		if bool(rmap.get(str(rid), false)):
			reason_count += 1
	var any_reason: bool = reason_count >= 1
	paths.append({"id": "any_reason",
		"label": "至少取得 1 个 Victory Reason（当前 %d/5）" % reason_count,
		"side": "wp", "hexes": [], "weight": 2.0, "kind": "win_any", "met": any_reason})
	var war_turns: int = int(v.get("warTurns", 0))
	if war_turns <= 0:
		war_turns = war_turn_cap()
	var last_turn: int = int(sc.get("lastTurn", state.turn))
	var remaining: int = maxi(0, last_turn - int(state.turn) + 1)
	var wp_plan := {"id": "wp_collapse", "owner": "wp", "side": "wp",
		"label": "占满柏林四格并取得 ≥1 个 Victory Reason；战争回合末掷 1d6 ≤ 理由数则 NATO 崩溃",
		"mode": "all", "requires": ["berlin_trigger", "any_reason"],
		"tier": 2, "latest_turn": last_turn}
	var nato_plan := {"id": "nato_survive", "owner": "nato", "side": "nato",
		"label": "阻止 WP 取得崩溃检定条件；撑过战争第 %d 回合结束仍未崩溃 → NATO 胜" % war_turns,
		"mode": "all", "negate_plans": ["wp_collapse"],
		"tier": 2, "latest_turn": last_turn}
	# 11 分制：理由各 2 分 + 柏林全占 1 分；≥3 即具备崩溃检定资格。
	var progress: int = reason_count * 2 + (1 if berlin_all else 0)
	var score: int = progress if side == "wp" else -progress
	var bands: Array = []
	if side == "wp":
		bands = [
			{"min": -999, "max": 2,
				"text": "未具备崩溃检定资格（柏林 %d/%d，理由 %d/5）" % [
					berlin_met_n, berlin_ids.size(), reason_count]},
			{"min": 3, "max": 999,
				"text": "已具备崩溃检定资格（柏林全占 + %d 条理由）；回合末掷 1d6 ≤ %d → NATO 崩溃" % [
					reason_count, reason_count]},
		]
	else:
		bands = [
			{"min": -999, "max": -3,
				"text": "WP 已具备崩溃检定资格（柏林全占 + %d 条理由）；撑住回合末掷骰" % reason_count},
			{"min": -2, "max": 999,
				"text": "WP 尚未具备崩溃检定资格（柏林 %d/%d，理由 %d/5）" % [
					berlin_met_n, berlin_ids.size(), reason_count]},
		]
	var notes: Array = [
		"8.1：WP 必须用实际单位占据柏林全部四格，才有资格做 NATO 崩溃检定",
		"8.2：WP 需至少取得 1 条 Victory Reason；每战争回合末掷 1d6，骰点 ≤ 当回合理由数 → NATO 崩溃（WP 胜）",
		"8.2：理由按当回合实时状态计（NATO 核/化释放而 WP 未释放、海道受威胁、鲁尔三城、河西 ≥3 格）",
		"NATO 撑过战争第 %d 回合结束仍未崩溃 → NATO 胜" % war_turns,
	]
	return {"source": "ic", "side": side, "victoryType": "victoryReasons",
		"winner_side": "", "score": score, "vp": reason_count,
		"reasons_count": reason_count, "reason_ids": reason_ids,
		"berlin_held": berlin_all, "berlin_occupied": berlin_met_n,
		"berlin_hexes": berlin_ids.size(), "collapse_ready": berlin_all and reason_count >= 1,
		"bands": bands, "paths": paths, "win_plans": [wp_plan, nato_plan],
		"last_turn": last_turn, "remaining_turns": remaining,
		"war_turns": war_turns, "notes": notes}


func _ai_add_target(targets: Array, seen: Dictionary, hx: String, weight: float, label: String) -> void:
	if hx == "":
		return
	if seen.has(hx):
		var idx := int(seen[hx])
		if idx >= 0 and idx < targets.size():
			var t: Dictionary = targets[idx]
			if weight > float(t.get("weight", 0.0)):
				t["weight"] = weight
		return
	seen[hx] = targets.size()
	targets.append({"hex": hx, "weight": maxf(0.5, weight), "label": label})


## 河西目标带：取莱茵河以西集合中临河/邻东岸的边界可玩格（排除中立法外国家）。
func _ai_west_of_rhine_targets(state) -> Array:
	var west: Dictionary = rules.west_of_rhine_hex_set(state)
	var out: Array = []
	var all_west: Array = []
	for raw in west:
		var hx := str(raw)
		if not state.hexes.has(hx):
			continue
		var h: Dictionary = state.hexes[hx]
		if not bool(h.get("playable", false)) or _is_forbidden_country(state, hx):
			continue
		all_west.append(hx)
		var boundary := false
		for raw_nb in h.get("nb", []):
			var nb := str(raw_nb)
			if nb == "" or not state.hexes.has(nb) or west.has(nb):
				continue
			if bool((state.hexes[nb] as Dictionary).get("playable", false)):
				boundary = true
				break
		if boundary:
			out.append(hx)
	if out.is_empty():
		out = all_west
	out.sort()
	return out


func ai_brief(state, side: String) -> Dictionary:
	var v: Dictionary = ai_victory(state, side)
	if v.is_empty():
		return {}
	var targets: Array = []
	var seen := {}
	for p in v.get("paths", []):
		if not (p is Dictionary):
			continue
		var label := str(p.get("label", ""))
		for raw in p.get("hexes", []):
			var hx := str(raw)
			if state.hexes.has(hx):
				_ai_add_target(targets, seen, hx, float(p.get("weight", 1.0)), label)
	var plans: Array = []
	for p in v.get("win_plans", []):
		if p is Dictionary and str(p.get("owner", "")) == side:
			plans.append({"id": str(p.get("id", "")), "side": side,
				"label": str(p.get("label", ""))})
	return {"source": "ic", "targets": targets,
		"notes": v.get("notes", []), "plans": plans}


# ---------------------------------------------------------------- victory
## 盘面目标格（剧本没有城市点表时用）。victoryReasons 剧本的胜负全压在 8.x 上，
## 「和胜利条件有关的格子」分两拨：
##  - 8.1 Berlin 触发四格：WP 占全四格才准掷崩溃骰；
##  - 8.2/8.2a 的胜利理由格：鲁尔三城（35.31/34.31/35.29）、Bornholm（53.5）、
##    Copenhagen（57.11）、北纬 43 以北的 8 个港口（Bremen/Bremerhaven/Emden/
##    Esbjerg/Hamburg/Kiel/Lübeck/Wilhelmshaven）。
##    这几组格号直接取 IcRules 的常量，和崩溃检定/VP 读数同一份数据；
##    Hamburg 是 46.20（规则书印的 48.20 是排印笔误，见 rules.gd 注释）。
## 8.2 的「莱茵河以西 ≥3 格」是按 major_river 割线判区域，没有固定格号，不标。
## 有 locations 的城市点剧本用不到这份：board 优先按 locations 出格。
func vp_map_hexes(state) -> Array:
	var out: Array = []
	if state == null:
		return out
	var victory = state.scenario.get("victory", {})
	if not victory is Dictionary:
		return out
	var owner_grid: Array = victory.get("berlinTriggerHexes", [])
	for hx in owner_grid + vp_extra_hexes(state):
		var key := str(hx)
		if state.hexes.has(key) and not out.has(key):
			out.append(key)
	if not out.is_empty():
		return out
	var init_ctl = victory.get("initialControl", {})
	if init_ctl is Dictionary:
		for k in init_ctl:
			var key2 := str(k)
			if state.hexes.has(key2) and not out.has(key2):
				out.append(key2)
	return out


## 8.2/8.2a 的胜利理由格（只有走 8.2 理由制的剧本才有；cityPoints 剧本的胜负
## 全压在剧本自己的城市点表上，不能用冷战的理由格去污染 45 年那两本）：
## 鲁尔三城（35.31/34.31/35.29）、Bornholm（53.5）、Copenhagen（57.11）、
## 北纬 43 以北的 8 个港口（Bremen/Bremerhaven/Emden/Esbjerg/Hamburg/Kiel/
## Lübeck/Wilhelmshaven）。格号直接取 IcRules 的常量，和崩溃检定/VP 读数同一份
## 数据；Hamburg 是 46.20（规则书印的 48.20 是排印笔误，见 rules.gd 注释）。
## 8.2 的「莱茵河以西 ≥3 格」是按 major_river 割线判区域，没有固定格号，不标。
func vp_extra_hexes(state) -> Array:
	var out: Array = []
	if state == null:
		return out
	var v = scenario.get("victory", {})
	if not (v is Dictionary) or str((v as Dictionary).get("type", "")) != "victoryReasons":
		return out
	var grid: Array = []
	grid.append_array(IcRulesScript.RUHR_HEXES)
	grid.append_array(IcRulesScript.BORNHOLM_HEXES)
	grid.append(str(IcRulesScript.COPENHAGEN_HEX))
	grid.append_array(IcRulesScript.NORTH_SEA_PORTS)
	for hx in grid:
		var key := str(hx)
		if state.hexes.has(key) and not out.has(key):
			out.append(key)
	return out


## 8.x 目标格此刻算归谁：盘面标记与胜利读数同一口径（8.x 原文都用「占据」，
## 不用 control —— control 记最后一次进入，单位走了颜色还留着）。
##  1. 理由格先走 `wp_held_hex`（8.3 北约核爆视同华约占领、8.3a 华约自爆须有
##     单位幸存、8.3b 化武不参与）；柏林触发格与城市点只看格内单位；
##  2. 格内有华约单位 → 红；有北约单位 → 蓝；
##  3. 空城（东柏林这类开局没驻军的格）按剧本初设归属 `control`，再退国别兜底，
##     不把苏联领土涂成北约（三作通用：不存在中立格）。
func vp_side(state, hx: String) -> String:
	if state == null:
		return ""
	var v = scenario.get("victory", {})
	if not (v is Dictionary) or (v as Dictionary).is_empty():
		return ""
	var is_city := str((v as Dictionary).get("type", "")) == "cityPoints"
	if not is_city and vp_extra_hexes(state).has(hx) \
			and rules.wp_held_hex(state, hx, munitions):
		return "wp"
	if not state.hex_units_side(hx, "wp").is_empty():
		return "wp"
	if not state.hex_units_side(hx, "nato").is_empty():
		return "nato"
	var ctl := str(state.control_of(hx))
	if ctl == "":
		ctl = default_control(state, hx)
	return ctl


## 8.x 目标格的兜底归属：格内既没有算子、也没被剧本 initialControl 覆盖时用。
## 按格所属国别归阵营 —— 这份国别表本身就等同「接触线两侧」：
## 线东（East Germany / Poland / Czechoslovakia / Hungary / …）归 wp，
## 线西（West Germany / Denmark 等北欧 / …）归 nato，6.0c 的兜底判据也是这张表。
## 3.1e：早期年代全柏林按苏联领土，`_country_of` 已把 West Berlin 折成 East Germany。
## 三作通用口径：不存在中立格。
## 注：接触线（runUp.curtainEdges）是印面断线，库里没有闭合到海岸，
## 不能拿来当墙漫延判东西（漫一次会把整张图都算成东侧），只能按国别取。
func default_control(state, hx: String) -> String:
	var country := _country_of(state, hx)
	if country == "":
		return ""
	var meta: Dictionary = state.map.get("meta", {})
	var bloc: Dictionary = meta.get("country_db", {}).get("bloc", {})
	for side in bloc:
		var list = bloc[side]
		if list is Array and (list as Array).has(country):
			return str(side)
	return ""



func compute_vp(state) -> Dictionary:
	var v: Dictionary = scenario.get("victory", {})
	var details: Array = []
	if str(v.get("type", "")) == "cityPoints":
		# 10.x 原文：胜利方在剧本结束时「occupying」6 of 11 / 10 个城市格，
		# 每个城市格计 1 点（按实际单位，不按 control；同一城市的多个格逐格计）。
		var winner_side := _victory_winner_side(v)
		var vp := 0
		var total := 0
		for loc in v.get("locations", []):
			if not (loc is Dictionary):
				continue
			var got := 0
			for hx in loc.get("hexes", []):
				total += 1
				if not state.hex_units_side(str(hx), winner_side).is_empty():
					got += 1
			if got > 0:
				vp += got
				details.append("%s +%d" % [loc.get("name", "?"), got])
		var need := int(v.get("need", total))
		var of := int(v.get("of", total))
		if of <= 0:
			of = total
		# `max` 是引擎通用的「比分上限」字段：这里就是城市格总数（of），
		# 顶栏与胜利窗的「★ n/of」靠它显示分母，达标线仍是 need。
		var out := {"vp": vp, "details": details, "need": need, "of": of, "max": of}
		if bool(state.game_over):
			var other_side := "wp" if winner_side == "nato" else "nato"
			var achieved := vp >= need
			var win_side := winner_side if achieved else other_side
			out["winner_side"] = win_side
			out["summary"] = "VP %d%s" % [vp,
				(("（%s）" % "，".join(details)) if not details.is_empty() else "")]
			if achieved:
				out["result"] = "%s胜（占 %d/%d 城市格，需 %d）" % [side_name(win_side), vp, of, need]
			else:
				out["result"] = "%s胜（%s 仅占 %d/%d 城市格，需 %d）" % [
					side_name(win_side), side_name(winner_side), vp, of, need]
		return out
	# victoryReasons: report Berlin occupancy + reason count as the VP readout.
	var berlin: Array = v.get("berlinTriggerHexes", [])
	var bheld := 0
	for hx in berlin:
		if rules.wp_occupies_hex(state, str(hx)):
			bheld += 1
	var reason_items: Array = rules.collapse_reasons(state, berlin, munitions)
	var reasons := 0
	for item in reason_items:
		details.append("%s %s" % ["✔" if bool(item.get("ok", false)) else "✘", str(item.get("label", ""))])
		if bool(item.get("ok", false)):
			reasons += 1
	details.append("柏林 %d/%d" % [bheld, berlin.size()])
	details.append("崩溃理由 %d" % reasons)
	var out2 := {"vp": reasons, "details": details}
	if bool(state.game_over):
		var last_turn := int(scenario.get("lastTurn", state.turn)) if scenario is Dictionary else int(state.turn)
		var summary := "VP %d%s" % [reasons,
			(("（%s）" % "，".join(details)) if not details.is_empty() else "")]
		if collapsed:
			var detail := "NATO 崩溃，战争第 %d 回合" % (collapse_turn if collapse_turn > 0 else war_turn)
			if collapse_roll > 0:
				detail += "，骰 %d ≤ 理由 %d" % [
					collapse_roll, collapse_reasons if collapse_reasons > 0 else reasons]
			out2["winner_side"] = "wp"
			out2["summary"] = summary
			out2["result"] = "华约胜（%s）" % detail
		elif int(state.turn) > last_turn:
			out2["winner_side"] = "nato"
			out2["summary"] = summary
			out2["result"] = "北约胜（战争第 %d 回合结束仍未崩溃）" % int(v.get("warTurns", war_turn_cap()))
	return out2


# ---------------------------------------------------------------- map boxes / tracks (6.0b / 6.1 / 3.2 / 7.3d)
## map_boxes.json（印面盒/轨标定）→ box_id → [{slot, rect: Rect2, center: Vector2}]。
static func _parse_box_slots(data: Dictionary) -> Dictionary:
	var out := {}
	for item in data.get("items", []):
		if not (item is Dictionary):
			continue
		var id := str(item.get("box_id", ""))
		if id == "":
			continue
		var arr: Array = []
		for s in item.get("slots", []):
			if not (s is Dictionary):
				continue
			var r = s.get("rect", [])
			if not (r is Array) or r.size() < 4:
				continue
			var rect := Rect2(float(r[0]), float(r[1]),
				float(r[2]) - float(r[0]), float(r[3]) - float(r[1]))
			var center: Vector2 = rect.get_center()
			var c = s.get("center", [])
			if c is Array and c.size() >= 2:
				center = Vector2(float(c[0]), float(c[1]))
			arr.append({"slot": str(s.get("slot", "")), "rect": rect, "center": center})
		out[id] = arr
	return out


## 印面轨标记贴图取名（markers.json 的 pieces：tension / air_superiority / weather / turn）。
func _load_track_marker_images() -> void:
	_track_images.clear()
	_turn_images.clear()
	var cfg := rules._read(data_dir, "markers.json")
	for p in cfg.get("pieces", []):
		if not (p is Dictionary):
			continue
		var mt := str(p.get("marker_type", ""))
		if mt in ["tension", "air_superiority", "weather"]:
			_track_images[mt] = str(p.get("image", ""))
		elif mt == "turn":
			var faces = p.get("faces", {})
			var war := str(p.get("image", ""))
			var runup := str(p.get("back_image", ""))
			if faces is Dictionary:
				war = str(faces.get("war", war))
				runup = str(faces.get("runUp", runup))
			_turn_images[str(p.get("entry", ""))] = {"war": war, "runUp": runup}


## 剧本年份对应那枚回合标记的指定面（5.0a / 6.0a）。
func _turn_marker_image(face: String) -> String:
	var want := str(era())
	if _turn_images.has(want):
		return str((_turn_images[want] as Dictionary).get(face, ""))
	if _turn_images.is_empty():
		return ""
	# 剧本年份没有对应标记时，退回年号最接近的一枚（数据只有 5 枚年份标记）。
	var want_n := int(want) if want.is_valid_int() else 0
	var best_key := ""
	var best_diff := 1 << 30
	for k in _turn_images:
		var ks := str(k)
		if not ks.is_valid_int():
			continue
		var diff := absi(int(ks) - want_n)
		if diff < best_diff:
			best_diff = diff
			best_key = ks
	if best_key == "":
		return ""
	return str((_turn_images[best_key] as Dictionary).get(face, ""))


func _box_slot(box_id: String, slot_key: String) -> Dictionary:
	for s in _box_slots.get(box_id, []):
		if str(s.get("slot", "")) == slot_key:
			return s
	return {}


## 印面格内标记边长（图像像素）：按各轨印面格收边，同一轨各格同尺寸。
func _box_marker_size(box_id: String) -> float:
	match box_id:
		"TURN":
			return 88.0
		"TENSION":
			return 56.0
		"WEATHER":
			return 82.0
		"AIRSUP":
			return 88.0
	return 56.0


func _box_mark(box_id: String, slot: Dictionary, image: String, highlight: bool) -> Dictionary:
	var rect: Rect2 = slot["rect"]
	return {"box": box_id, "slot": str(slot.get("slot", "")), "rect": rect,
		"center": slot["center"], "size": _box_marker_size(box_id),
		"image": image, "highlight": highlight}


## 印面四轨的标记落位（6.0b 回合轨 / 6.1 紧张度轨 / 3.2 天气轨 / 7.3d 空优轨）。
## 槽位坐标取 map_boxes.json（图像像素），贴图取 markers.json 的标记件；
## 盘面按 state 重算：回合 / 紧张度 / 天气 / 空优一变，标记就落到新槽位。
func map_box_marks(_state) -> Array:
	var out: Array = []
	if _box_slots.is_empty():
		return out
	# 6.0b / 6.3：Run-Up 与 War 共用回合记录轨；用当年那枚回合标记的对应面，
	# 开战翻 War 面并从 Turn 1 重计（印面只印 1..10 格，1.2a 战争回合固定 10 格）。
	var record_turn: int = runup_turn if mode == "runup" else war_turn
	var face: String = "runUp" if mode == "runup" else "war"
	var turn_slot := _box_slot("TURN", str(clampi(record_turn, 1, 10)))
	var turn_img := _turn_marker_image(face)
	if not turn_slot.is_empty() and turn_img != "":
		out.append(_box_mark("TURN", turn_slot, turn_img, true))
	# 6.1 / 6.3：紧张度 0..4 落印面白格；到 Level 5 立刻执行 6.3，标记停在 War Outbreak 红框。
	var ten_slot := _box_slot("TENSION", str(clampi(tension, 0, 5)))
	var ten_img := str(_track_images.get("tension", ""))
	if not ten_slot.is_empty() and ten_img != "":
		out.append(_box_mark("TENSION", ten_slot, ten_img, true))
	# 3.2：天气标记压在 SOUP / FAIR 照片格上。
	var wx_key := "SOUP" if weather_state == "Soup" else "FAIR"
	var wx_slot := _box_slot("WEATHER", wx_key)
	var wx_img := str(_track_images.get("weather", ""))
	if not wx_slot.is_empty() and wx_img != "":
		out.append(_box_mark("WEATHER", wx_slot, wx_img, true))
	# 7.3d：空优轨五档，顺序与 rules.air_sup_index / tracks.airSuperiority.levels 同序。
	var air_slots: Array = _box_slots.get("AIRSUP", [])
	var air_idx := clampi(air_sup_idx, 0, maxi(0, air_slots.size() - 1))
	var air_img := str(_track_images.get("air_superiority", ""))
	if not air_slots.is_empty() and air_img != "":
		out.append(_box_mark("AIRSUP", air_slots[air_idx], air_img, true))
	return out


## 6.0b：回合记录轨上的回合格号 → 引擎回合号（开战后从 War Turn 1 重计）。
func engine_turn_for_record_slot(slot: int, state) -> int:
	if mode != "war" or state == null:
		return slot
	var epoch: int = int(state.turn) - war_turn + 1
	return epoch + slot - 1


# ---------------------------------------------------------------- tracks / misc
func turn_track() -> Dictionary:
	# 6.0b：TURN RECORD 轨（map_boxes.json 的 TURN 槽位 1..10，印面格 113×160、格距 126）。
	# 几何供点击命中；当前回合格高亮与回合标记由 map_box_marks 画。
	var slots: Array = _box_slots.get("TURN", [])
	if slots.is_empty():
		return {}
	var first: Rect2 = slots[0]["rect"]
	var second: Rect2 = slots[1]["rect"] if slots.size() > 1 else first
	var step_y := second.position.y - first.position.y
	if step_y <= 0.0:
		step_y = first.size.y
	return {"x": first.position.x, "y": first.position.y,
		"cell_w": first.size.x, "cell_h": first.size.y,
		"step_x": maxf(1.0, second.position.x - first.position.x),
		"step_y": maxf(1.0, step_y), "turns": slots.size(), "reinf_band": false}


func rules_overlay() -> Dictionary:
	# IC abbreviated supply has no lingering OOS penalties; declare the work prefix
	# so any future IC-specific constant compiles under the series ruleset.
	return {"layer": "work", "id": "iron-curtain", "rulePrefix": "IC", "constants": {}}


func in_play_area(_hx: String) -> bool:
	return true