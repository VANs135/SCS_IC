class_name WorkProfile
extends RefCounted

## Work-layer contract. This is NOT the SCS 1.8 rule engine.
##
## SCS 1.8 common rules live in scripts/core. Everything here is an answer that
## a printed work package (e.g. Iron Curtain) supplies: side ids, phase order,
## table lookups and the work's own special-rule switches.
##
## Do not put a special-rule default in this base just because two works happen
## to share it. SCS 1.8 has no barrage, air strike, DG, weather, reconstruction
## or VP system; those are work rules and must be implemented (or explicitly
## disabled) by each work.

var work_id := ""
var name := ""
var data_dir := ""
var default_scenario_id := ""
var work_data: Dictionary = {}
## 作品自己的入场区表（A/L 字母 -> {side, hexes}），由 GameState 载入后注入。
## 没标定入场区的作品保持空表，补给钩子不要假装有源。
var entry_areas: Dictionary = {}
## 当前剧本的原始字典，由 GameState 在载入后注入。作品层可用它读取
## 固定 DZ/LZ、炮兵弹药池、剧本特殊补给等数据，不必再读一遍文件。
var scenario: Dictionary = {}
## Map texture owned by the work. Empty means the map art is not in yet, and the
## shell must refuse to open a scenario instead of inventing a board.
var map_image := ""

const IMPASSABLE := 1.0e9


func load_work(dir: String) -> bool:
	data_dir = dir
	work_data = _read_json(dir + "work.json")
	if work_data.is_empty():
		return false
	work_id = str(work_data.get("workId", work_id))
	name = str(work_data.get("name", name))
	return true


func scenario_path(scenario_id: String) -> String:
	if scenario_id == "":
		return ""
	if scenario_id.ends_with(".json"):
		return scenario_id
	return "scenario_%s.json" % scenario_id.replace(".", "_")


## Scenario hex notation is a work-layer detail. Some works use col.row
## directly; some print A47.14 while their map DB uses A.47.14 / E_Bot.20.17.
## The core asks the work before placing a unit, and skips an unknown id.
func normalize_hex(raw: String, _hexes: Dictionary) -> String:
	return raw


func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


# ---------------------------------------------------------------- sides
## Side ids are work data. The base has no default side; every real work
## overrides this (e.g. nato/wp, or any ids the work data declares).
func side_ids() -> Array:
	return []


func default_side() -> String:
	var ids := side_ids()
	return str(ids[0]) if not ids.is_empty() else ""


func opponent(side: String) -> String:
	for id in side_ids():
		if str(id) != side:
			return str(id)
	return ""


func side_name(side: String) -> String:
	return side


func objective_side() -> String:
	return ""


func default_weather() -> String:
	return ""


## Does this work actually have turning weather? Works that only have a fixed
## Clear sky return false, so the top chip must not pretend to show weather
## there. The chip falls back to the work's own clock label instead.
func has_weather() -> bool:
	return false


## Top-bar clock label for works without weather. Works with weather use the
## weather icon/name path and never call this.
func time_label(_state) -> String:
	return ""


## Hover text for the clock chip. Keep it one short line: the chip is a status
## light, not a rules paragraph.
func time_tooltip(_state) -> String:
	return ""


## Lines shown when the clock chip is opened. No buttons, no rules query entry.
func time_lines(_state) -> Array:
	return []


# ---------------------------------------------------------------- phase flow
## Set Up Notes order. The base uses the work's side order; a work whose printed
## setup says one side sets up first overrides it.
func setup_side_order() -> Array:
	return side_ids()


## 通规集（SCS 1.8 §1.0）给的是基础四段：移动/战斗/进击/补给，增援在移动阶段
## 开头放。基类不重复这份表，返回空 = 用通规集；作品要加炮击/空降/清理这类
## 专规阶段，自己在 profile 里覆写。
func phase_order(_side: String) -> Array:
	return []


# ---------------------------------------------------------------- reinforcement entry
## 3.3 这类的「延迟入场、沿入场区平移」是作品规则，不是 SCS 1.8 基线。
## 0 = 本作没有这条规则，增援一律当回合原位入场。
func reinforcement_shift_max() -> int:
	return 0


## 3.3 平移只对哪一方成立。空串＝没有这一方（内核因此不放行任何平移）。
func reinforcement_shift_side() -> String:
	return ""


## 剧本 `reinforcementTable` 的顶层键名（印表的 "allies"/"germans"）→ 侧别 id。
## 空字典＝本作没有印表增援。键名是数据形状，属于作品，不进内核。
func reinforcement_table_sides() -> Dictionary:
	return {}


## 不允许被平移进去的入场区字母（由作品声明）。
func reinforcement_shift_blocked() -> Array:
	return []


## 没有 3.3 平移的作品也可以要求「增援阶段停下来自己放」：
## true = 本回合有批次就弹增援窗（不占 3.3 的顺/逆按钮）。
func reinforcement_window() -> bool:
	return false


## 逐枚入场池（IC 5.3b：按国别/兵种给「这一枚」能进的格）。
## 返回空数组 = 这一枚照用本组入场格；memo 在「一批」内共享（同组同区约束用）。
func reinforcement_unit_pool(_state, _side: String, _unit: Dictionary, _batch: Dictionary,
		_base_pool: Array, _memo: Dictionary) -> Array:
	return []


## 有些作品的“增援”阶段没有地面增援组，但仍要停下掷空袭骰 / 做
## 补充兵与空袭拆分。内核自动跳过增援前先问作品层，不能只看有没有入场组。
func reinforcement_hold_required(_state, _side: String) -> bool:
	return false


func phase_label(id: String) -> String:
	match id:
		"reinforcement": return "增援"
		"movement": return "移动"
		"combat": return "战斗"
		"exploitation": return "进击"
		"supply": return "补给"
		"cleanup": return "清理"
		"airWar": return "空战"
		"groundStrikes": return "地面打击"
		"specialMunitions": return "特种弹药"
		"landings": return "登陆"
	return id


## Work special rules decide which phases are barrage/air phases. SCS 1.8 has
## neither system, so the base must not claim a default phase.
func barrage_phases(_side: String) -> Array:
	return []


func air_strike_phases(_side: String) -> Array:
	return []


# ---------------------------------------------------------------- common SCS 1.8 / neutral defaults
## Stacking is printed by each work (SCS 4.0), not by the series. 0 is a
## sentinel, not a playable value: `GameState.load_work()` refuses to start a
## work whose stacking limit is <= 0, so a missing override fails loudly at load
## instead of quietly destroying every stack at the end of movement.
func stacking_limit() -> int:
	return 0


func stacking_limit_for(_hex_features: Dictionary, _side: String) -> int:
	return stacking_limit()


## Extra stacking slots beyond stacking_limit_for(). A work whose rule reads
## "N units plus one special unit" returns that number of bonus slots here;
## a unit is eligible for a bonus slot when uses_stacking_extra_slot() is true.
func stacking_extra_slots(_side: String = "") -> int:
	return 0


## Unit-level eligibility for the work's extra stacking slot(s).
func uses_stacking_extra_slot(_udef: Dictionary) -> bool:
	return false


## Whether a unit definition counts toward stacking at all (Air units and
## Commandos may be ignored). Kept as a definition-level predicate; per-unit
## exemptions (e.g. reinforcements in entry locations) use
## unit_ignored_for_stacking().
func counts_for_stacking(_udef: Dictionary) -> bool:
	return true


## Per-unit exemption that changes during play (e.g. a reinforcement sitting
## in its entry location). Such a unit neither occupies a slot nor takes part
## in overstack resolution.
func unit_ignored_for_stacking(_state, _uid: String) -> bool:
	return false


## Whether a reinforcement placed by _place_batch() at `hx` is in one of its
## Entry locations and therefore exempt from stacking while it stays there.
func reinforcement_entry_unlimited(_state, _side: String, _uid: String, _hx: String) -> bool:
	return false


## A printed "Full Hex Bridge" is the work's terrain name. The core
## only knows the bridges engineers build; the work answers the printed ones.
func is_full_hex_bridge_hex(_hx: String, _hex_data: Dictionary) -> bool:
	return false


## Whether a hex is enclosed by six sea-line hexsides is a
## work-specific terrain rule, not a series-wide default; works without it
## work-specific rule; works without it return false.
func is_full_hex_water_hex(_hx: String, _hex_data: Dictionary) -> bool:
	return false


## SCS 4.0a: stacking is checked at the end of every phase. A work that only
## checks after Movement/Exploitation returns the phase ids it wants;
## an empty list means "every phase".
func overstack_check_phases(_side: String = "") -> Array:
	return []


## How many units may use a ferry in one turn (0 = work has no ferries).
func ferry_capacity_per_turn() -> int:
	return 0


## Standard SCS ferry crossing spends the rest of the unit's movement. A work
## whose ferry carries an explicit MP surcharge returns false to keep moving.
func ferry_crossing_ends_movement() -> bool:
	return true


## 2.1e: a unit dropping into some terrain cannot move or road march this turn.
## turn_no lets a scenario waive the rule on its opening turn.
func landing_no_move(_hex_features: Dictionary, _turn_no: int = 0) -> bool:
	return false


## 1.15b: does the work let engineers create temporary ferries?
func has_engineer_ferries() -> bool:
	return false


## 1.15c: die range for a Bridging unit to complete its bridge (empty = no such units).
func bridge_build_rolls() -> Array:
	return []


func exploitation_allowed(_weather: String) -> bool:
	return true


func terrain_mp(_tec: Dictionary, _terrain: String, _weather: String, _motorized: bool = false,
		_unit_def: Dictionary = {}) -> float:
	return 1.0


func road_mp(_tec: Dictionary, _kind: String, _weather: String, _motorized: bool = false) -> float:
	return 1.0


func combat_shift(_terrain: String, _tec: Dictionary) -> int:
	return 0


func barrage_mod(_terrain: String, _tec: Dictionary) -> int:
	return 0


## SCS 1.8 does not define how to combine several terrain types in one hex.
## The base only answers the unambiguous single-terrain case; a work with a
## multi-terrain rule overrides these aggregators.
func hex_combat_shift(terrain_names: Array, tec: Dictionary) -> int:
	if terrain_names.size() != 1:
		return 0
	return combat_shift(str(terrain_names[0]), tec)


func hex_barrage_mod(terrain_names: Array, tec: Dictionary) -> int:
	if terrain_names.size() != 1:
		return 0
	return barrage_mod(str(terrain_names[0]), tec)


## SCS 1.8 常备规则没有“替代结果”；作品表里带 d# 时由作品决定何时启用。
func alternate_result_applies(_terrain_names: Array, _tec: Dictionary) -> bool:
	return false


func overrun_state(_terrain: String, _tec: Dictionary) -> int:
	return 1


## Air/barrage values are work special rules. The base returns "no system"
## rather than pretending any work's values are SCS 1.8 defaults.
func air_strike_rating(_side: String) -> int:
	return 0


## 1.11：空袭按「yellow coded artillery barrage」结算，但作品可排除某些地形修正
## （作品注：Woods 的 -1 只给炮击，空袭不扣）。
func air_strike_barrage_mod(_target_hx: String, mod: int) -> int:
	return mod


func air_strike_requires_spotter(_side: String) -> bool:
	return false


## 1.11 dice count / counter limit for the rolled allowance; 0 = not used.
func air_strike_dice(_side: String) -> int:
	return 0


## Scenario-specific divisor applied to the 1.11 roll (e.g. "divide by 2").
## 1 = no scenario override.
func air_strike_divisor(_side: String) -> int:
	return 1


## Scenario-specific side restriction ("only the German/Allied player can roll").
func air_strike_side_allowed(_side: String) -> bool:
	return true


func air_strike_max(_side: String) -> int:
	return 0


## True only for works whose air allowance is rolled each Reinforcement Phase
## (work special rule). The base keeps the scenario-file counts.
func air_strike_rolls_per_turn() -> bool:
	return false


func air_strike_spotter_radius(_side: String) -> int:
	return 0


func air_strike_allowed(_side: String, _hx: String) -> bool:
	return true


func barrage_max_per_target() -> int:
	return 0


func barrage_requires_spotter(_side: String) -> bool:
	return false


func barrage_declaration_required() -> bool:
	return false


## 断补攻击值不在这里：SCS 1.8 §12.2 把效果交给作品，值只有一份，走
## series_rules 的 effects.oos.*（作品层用 rules_overlay 声明）。


## DG is a work special rule. The base is neutral because a work without DG
## never sets a DG marker; a work with DG supplies its own penalties.
func dg_attack_multiplier() -> float:
	return 1.0


func dg_defense_multiplier() -> float:
	return 1.0


func dg_movement_multiplier() -> float:
	return 1.0


func dg_barrage_multiplier() -> float:
	return 1.0


func dg_has_zoc() -> bool:
	return true


func dg_can_exploit() -> bool:
	return true


func supply_sources(_hexes: Dictionary, _side: String) -> Array:
	return []


## 核心侧取补给源时带上 GameState，作品可以按剧本覆盖入场区。
## 作品不关心 state 时直接走两参数版本。
func supply_sources_with_state(hexes: Dictionary, side: String, _state) -> Array:
	return supply_sources(hexes, side)


## Can the core judge trace supply for this side yet? true = yes, judge normally;
## false = treat every unit as supplied (use it while a work has no calibrated
## entry areas/DZ, so a half-built data set does not mark the whole army OOS).
## A side can be ready while the other is not (one side's entry areas are
## calibrated while the other side's DZ/LZ are not).
func supply_rules_ready(_side: String = "") -> bool:
	return true


## River hexside cost. The base is weather-neutral: bridges free, minor
## rivers +1, major rivers impassable. A work with weather river rules
## overrides this instead of letting core hardcode Freeze/Mud.
func edge_cost(kind: String, _weather: String, _unit_def: Dictionary = {}) -> float:
	if kind == "":
		return 0.0
	if kind.contains("bridge"):
		return 0.0
	if kind.contains("major_river"):
		return IMPASSABLE
	if kind.contains("minor_river"):
		return 1.0
	return 0.0


## Baseline SCS has no river attack modifier: minor rivers are passable at full
## strength, major rivers need a bridge. A work with river combat rules
## overrides these two hooks instead of letting core hardcode a work rule.
func can_attack_across_edge(kind: String, _weather: String) -> bool:
	return not kind.contains("major_river") or kind.contains("bridge")


func attack_across_edge_multiplier(_kind: String, _weather: String) -> float:
	return 1.0


func is_reconstructable(_unit_def: Dictionary) -> bool:
	return false


func artillery_cap(_side: String, _weather: String, _roll: int) -> int:
	return 0


func artillery_cap_roll_needed(_side: String, _weather: String) -> bool:
	return false


func attack_multiplier(_unit_def: Dictionary, _side: String, _weather: String) -> float:
	return 1.0


func defense_multiplier(_unit_def: Dictionary, _side: String, _weather: String) -> float:
	return 1.0


func retreat_steps(_weather: String, steps: int) -> int:
	return steps


func air_strike_limit(_side: String, _weather: String) -> int:
	return 0


## SCS 1.8 has no Air Strike Breakdowns.  Works that split air
## strikes answer with the printed breakdown rating and the per-turn split cap;
## 0 means "this work has no breakdown counters".
func air_strike_breakdown_rating(_side: String) -> int:
	return 0


func air_breakdown_limit(_side: String) -> int:
	return 0


## SCS 1.8 has no barrage table. A work with barrage rules must override this;
## the neutral result deliberately does nothing instead of borrowing Ros-1.6.
func barrage_result(_unit_def: Dictionary, rating: int, roll: int, mod: int) -> Dictionary:
	return {"modified": roll + mod, "dg": false, "step": false}


## SCS 1.8 has no air-strike table. See barrage_result above.
func air_strike_result(_side: String, rating: int, roll: int, mod: int) -> Dictionary:
	return {"modified": roll + mod, "dg": false, "step": false}


## A work with a post-DG Kill Roll answers here. Empty means "no kill roll".
## The result is {"success":[4,5,6], "chooser":"firing"|"target"}.
func barrage_kill_rule(_unit_def: Dictionary) -> Dictionary:
	return {}


func air_strike_kill_rule(_side: String) -> Dictionary:
	return {}


func air_step_loss_chooser() -> String:
	return "target"


## A barrage Kill Roll that can remove the last step. SCS 1.8 has no barrage;
## Some works keep the last step; the base has no such exception.
func barrage_can_eliminate_last_step() -> bool:
	return false


## VP is a work victory rule, not SCS 1.8. The base has no objectives.
func compute_vp(_state) -> Dictionary:
	return {"vp": 0, "details": []}


## VP adjustment for eliminated units. Work-specific because SCS works count
## different loss categories. Return {"vp": int, "detail": String}.
func vp_loss_adjustment(_eliminated: Array) -> Dictionary:
	return {"vp": 0, "detail": ""}


## Scenario entries with an empty hex (off-map loss pool entries).
func count_offmap_as_loss(_side: String, _entry: Dictionary) -> bool:
	return false


## 地图上印刷的回合记录轨（地图像素坐标）。没有轨的作品返回空字典。
## 返回 {x, y, cell_w, cell_h, turns}；双行轨再加 cols/rows/step_x/step_y。
## 盘面据此把回合标记与援军摆到对应格；`reinf_band=false` 时不盖格内原印刷。
func turn_track() -> Dictionary:
	return {}


## 印面盒/轨（回合记录、张力、天气、空优等）上随状态联动的标记。
## 返回 Array[Dictionary]，每项：
##   "box": String      盒/轨 id（如 TURN / TENSION / WEATHER / AIRSUP，仅供调试与去重）
##   "slot": String     槽位标签（回合格号、张力档位、天气名等）
##   "rect": Rect2      槽位外框（原图像素，含格框）
##   "center": Vector2  标记同心（原图像素）
##   "size": float      标记边长（原图像素，随地图缩放）
##   "image": String    标记贴图文件名（取盘面 counter_textures 的基名）
##   "highlight": bool  是否给该槽描一圈当前高亮框
## 空数组 = 本作不使用印面盒/轨标记，盘面退回旧的回合轨画法。
func map_box_marks(_state) -> Array:
	return []


## 回合记录轨上的回合格号 → 引擎回合号（状态机 `state.turn`）。
## 多数作品两者相同；有「开战后回合格重计」的作品（如 6.0b）覆写。
func engine_turn_for_record_slot(slot: int, _state) -> int:
	return slot


func overrun_requires_exploit() -> bool:
	return false


func overrun_ignores_target_terrain_cost() -> bool:
	return false


## 6.0 突袭固定花 2MP、目标格地形花费上限 2MP 是通规数值，由通规集
## `data/series/scs-1.8.json` 提供。基类返回 -1 = 本作没有专规改写，
## 内核就按通规集回答；作品有例外才覆写成实数值。
func overrun_cost_mp() -> float:
	return -1.0


func overrun_max_target_terrain_mp() -> float:
	return -1.0


## APP9 note (f) 这类“突袭进某地形时攻击力再减半”是作品地形规则，通规集没有。
## 基类 1.0 = 不额外减半；作品按目标格地形名回答。
func overrun_attack_multiplier(_terrain_names: Array, _tec: Dictionary) -> float:
	return 1.0


func overrun_allowed_in_weather(_weather_name: String) -> bool:
	return true


func overrun_from_overstack_allowed() -> bool:
	return false


## SCS 1.8 has no reconstruction system. A work that has one subscribes here;
## the core only calls the hook and never owns the die roll or delay.
func on_scenario_start(_state) -> void:
	pass


## 1.3c 控制权刚落到某方时（含移动经过、占格、初设摆位）。作品要记"曾经
## 同时控制"这类胜利条件历史时在这里记账；基类不维护任何历史。
func on_control_changed(_state, _hx: String, _side: String) -> void:
	pass


func on_turn_begin(_state) -> void:
	pass


func on_unit_eliminated(_state, _uid: String) -> void:
	pass


## SCS 1.8 has no DG cleanup. A work with DG decides when it is removed;
## core only provides the generic clear_dg() state helper.
func on_cleanup(_state, _side: String) -> void:
	pass


## SCS 4.0a: excess units are destroyed. Work special rules may replace that
## with DG or make it context-dependent (e.g. retreat).
## "defer" means the retreat overstack is checked at the end of the owning
## side's next Movement Phase; "none" means this context does nothing.
func overstack_effect(context: String) -> String:
	if context == "retreat":
		return "defer"
	if context == "end":
		return "none"
	return "destroy"


## Only works whose special rules override SCS 4.0a and require a turn-end
## check return true. Other works keep this false.
func overstack_check_turn_end() -> bool:
	return false


## SCS 4.0a 的堆叠检查时点是阶段结束、突袭瞬间和战后推进结束；普通战斗瞬间
## 不查超堆叠，所以基类默认 false。部分作品额外把“任何战斗或突袭瞬间”纳入，
## 由作品层覆写为 true；只在移动/进击结束查的作品保持 false。
func checks_overstack_at_combat() -> bool:
	return false


# ---------------------------------------------------------------- optional hooks
## PVE 指挥官简报。基类故意返回空：只有作品自己的剧本数据能支撑公开目标、
## 关键格与兵力备注时才覆写；外壳不得替作品臆造评估值。
func ai_brief(_state, _side: String) -> Dictionary:
	return {}


## 新 AI 方案（SCS-AI-战役意图与判胜对照）：判胜对照数据。
## 返回 {score(对该 side 越大越好), bands:[{min,max,text}], paths:[{id,label,side,
## hexes,weight,met,deadline_turn}], remaining_turns, notes}；基类故意为空。
func ai_victory(_state, _side: String) -> Dictionary:
	return {}


## 弹药池：pool key -> 起始点数；-1 表示无限。空字典表示本作不用弹药池。
func initial_ammo(_scenario_data: Dictionary) -> Dictionary:
	return {}


## 作品自定义的补给可达图。返回空字典表示沿用核心的通用 BFS。
func supply_map_for(_state, _side: String) -> Dictionary:
	return {}


## 是否按单位分别判断补给（空降师 DZ 与 XXX Corps 道路 trace 不同）。
func has_unit_supply_override() -> bool:
	return false


func unit_in_supply(_state, _uid: String) -> bool:
	return false




## 1.8a/b：这一门炮当前是否被禁止开火（作品层可覆写）。
func ammo_forbidden_for(_state, _uid: String) -> bool:
	return false


## 作品层可禁止单位攻击/突袭。基类放行。
func unit_may_attack(_state, _uid: String) -> bool:
	return true


## 作品层可限制单位落点（返回空串表示允许）。
## 返回空串表示允许；否则返回给玩家看的原因。
func move_block_reason(_state, _uid: String, _hx: String) -> String:
	return ""


func move_step_allowed(_state, _uid: String, _from_hx: String, _to_hx: String) -> bool:
	return true


func movement_stack_limit(_state, _hx: String) -> int:
	return -1


## 额外禁动原因（比 move_block_reason 更早、按单位判；IC 6.0e 的逐堆移动用它）。
## 返回空串表示不额外限制。
func extra_movement_block(_state, _uid: String) -> String:
	return ""


## 是否整体关闭 ZOC（IC 6.0d：Run-Up 期间完全没有控制区）。
func suppresses_all_zoc(_state) -> bool:
	return false


## 是否压住某批增援不着场（IC 6.2b：Run-Up 期间战争回合增援不入场）。
func reinforcement_batch_hold(_state, _batch: Dictionary) -> bool:
	return false


func on_player_turn_end(_state, _side: String) -> void:
	pass


## 剧本限定的战场范围（作品层按剧本返回 Playing Area）。
## 默认整张图都在范围内；作品层按需覆盖。
func in_play_area(_hx: String) -> bool:
	return true


## 北缘自动/显式出图时，作品层可进一步限制哪些边格可撤出。
## 默认全允许；作品层可按专规限制可撤出的边格。
func exit_edge_allowed(_hx: String) -> bool:
	return true


## 单位沿路径经过若干格之后的通知（作品层可覆写）。
func on_unit_path_entered(_state, _uid: String, _path: Array) -> void:
	pass


## 作品层可按目标格禁止攻击/突袭。
## 返回空串表示允许；否则返回原因。基类放行。
func attack_block_reason(_state, _uid: String, _hx: String) -> String:
	return ""


## 单位被迫撤退落定后的通知（作品层可覆写）。
func overrun_approach_allowed(_state, _from_hx: String, _target_hx: String) -> bool:
	return true


func attack_entry_allowed(state, uid: String, from_hx: String, target_hx: String) -> bool:
	return state.can_enter_for_zoc(uid, from_hx, target_hx)


## 移动/撤退忽略地形与格边花费（IC 5.2 Air Mobile：每格 1 MP、格边无花费）。
func movement_ignores_terrain(_state, _uid: String) -> bool:
	return false


## 9.1d：撤退结算时忽略敌 ZOC 落损（IC 5.2/7.1 Air Mobile 豁免）。
func retreat_ignores_enemy(_state, _uid: String) -> bool:
	return false


## 5.2a：单位层面的突袭限制（例如 Air Mobile 不能从敌占格突袭到敌占格）。
func overrun_unit_block_reason(_state, _uid: String, _target_hx: String) -> String:
	return ""


## 突袭进入目标格的地形/格边判定，默认沿用普通 ZOC 进入判据。
func overrun_entry_allowed(state, uid: String, from_hx: String, target_hx: String) -> bool:
	return state.can_enter_for_zoc(uid, from_hx, target_hx)


func retreat_eliminates_unit(_state, _uid: String, _hex: String, _outward: Array) -> bool:
	return false


## 9.0b + 3.1e: a unit must be able to enter a hex in regular movement.  A
## printed MA of 0 cannot use the "always move one hex" rule; works whose
## special rules say otherwise override this hook.
func can_retreat_unit(state, uid: String) -> bool:
	var d: Dictionary = state.unit_def(uid)
	if bool(d.get("movement_na", false)):
		return false
	var mv: Variant = d.get("movement", 0)
	if mv is String:
		var s := str(mv).strip_edges().to_lower()
		if s == "" or s == "na" or not s.is_valid_float():
			return false
		return float(s) > 0.0
	if mv == null:
		return false
	return float(mv) > 0.0


## A work may forbid ferries in a retreat; other works allow a crossing that
## normal movement could use, so this is a work-layer switch.
func ferry_retreat_allowed() -> bool:
	return true


func on_unit_retreated(_state, _uid: String) -> void:
	pass


# ---------------------------------------------------------------- per-turn rolls
## Work-specific initiative: both players roll every turn; the higher roll moves first
## and keeps the difference as Air Strike markers. Base SCS has no such roll.
func rolls_initiative() -> bool:
	return false


## 先手骰的德军加成；`side` 为空时按"德军"处理（兼容旧调用）。
func initiative_german_bonus(_weather_name: String, _side: String = "") -> int:
	return 0


func initiative_air_max() -> int:
	return 0


## Work-specific weather: rolled on the turns printed on the Turn Record Chart.
func rolls_weather() -> bool:
	return false


## {turn: {"state": "mud", "min": 4, "max": 6}}. Empty = no weather roll.
func weather_roll_for(_turn: int) -> Dictionary:
	return {}


## 看攻击方构成才决定得出来的战斗位移（作品层可覆写）。
func combat_shift_for(_state, _attacker_ids: Array, _defender_hx: String) -> int:
	return 0


## 3.1c / 7.2d：守方是否处于 No Retreat（格内地形或 3.1a 格边地形）。
func combat_no_retreat(_state, _target_hx: String, _attacker_ids: Array) -> bool:
	return false


## 阶段开始钩子：作品在这里取「阶段开始那一刻」的快照。
func on_phase_begin(_state, _side: String, _phase_id: String) -> void:
	pass


## Work-specific protection: entry hexes may not be targeted by Barrages or Air Strikes.
func entry_hexes_immune() -> bool:
	return false


## 1.6b: 哪一方可以在对方阶段用空袭打断。"" = 本作没有打断方（基类）。
## 侧别 id 是作品数据，所以这里返回 id 而不是布尔；基类返回 ""。
func air_strike_interrupt_side() -> String:
	return ""


## 3.2 这类“某一方可以在回合中即时决定爆桥”的规则住在作品里；"" = 本作没有。
## 外壳只按这个 id 判断该把决定交给玩家还是让 AI 代打。
func bridge_blast_side() -> String:
	return ""


## 3.2：哪一方跨 Prepared 桥端时必须先停下处理爆桥；"" = 本作没有这道门槛。
## 侧别 id 属于作品，内核只拿它和当前行动方比较，不写死任何侧别。
func prepared_span_stop_side() -> String:
	return ""


## PVE 没手选侧别时，玩家默认指挥哪一方；"" = 作品没偏好，外壳取 side_ids()[0]。
func default_player_side() -> String:
	return ""


## 侧别身份配色（单位条、面板徽标、ZOC 叠层）。外壳只认作品侧别 id，
## 颜色由作品回答；基类给中性灰，作品按自己的 id 覆写。
func side_color(_side: String) -> Color:
	return Color(0.55, 0.55, 0.55)


## 盘面胜利点圆点的颜色。默认跟侧别身份色；作品可单独指定敌我识别色。
func vp_color(side: String) -> Color:
	return side_color(side)


## 1.12a(d)：道路行军起点距敌几格以内不合格。通规集没有道路行军，
## 基类 -1 = 本作没有这道门槛。
func road_march_enemy_distance() -> int:
	return -1




## Work-specific reconstruction entry areas. Empty means
## "any entry area of that side".
func reconstruction_areas(_side: String) -> Array:
	return []




## 1.15 / 3.2 桥标记：作品自己返回桥流程对象；没有桥标记的作品返回 null。
func make_bridges(_state):
	return null


## 2.5 离图炮兵：作品自己返回炮台池对象；没有离图炮的作品返回 null。
func make_offmap(_state):
	return null


## 编成（师/旅）的显示名：返回空串表示"按原名显示"。
func division_label(_division: String) -> String:
	return ""




## 编制级 AI 指挥：按大编制列出本剧本到场（含在盘、待入场、已损失）的单位。
## 基类先用 division，缺失再退 formation；编制太小（<2 枚）不列，最多 12 组。
## 返回 [{id, label, unit_ids}]，作品可按自己的编成口径覆写。
func ai_formations(state, side: String) -> Array:
	if state == null or state.unit_defs == null:
		return []
	var present := _ai_present_unit_ids(state, side)
	var buckets := {}
	var order: Array = []
	for uid in present:
		var def: Dictionary = state.unit_defs.get(uid, {})
		if def.is_empty():
			continue
		var key := ""
		var dv = def.get("division", "")
		if dv != null:
			key = str(dv).strip_edges()
		if key == "":
			var fv = def.get("formation", "")
			if fv != null:
				key = str(fv).strip_edges()
		if key == "" or key == "<null>":
			continue
		if not buckets.has(key):
			buckets[key] = []
			order.append(key)
		(buckets[key] as Array).append(str(uid))
	var out: Array = []
	for key in order:
		var ids: Array = buckets[key]
		if ids.size() < 2:
			continue
		var shown := str(division_label(str(key)))
		if shown == "":
			shown = str(key)
		out.append({"id": str(key), "label": shown, "unit_ids": ids})
	out.sort_custom(func(a, b):
		if a["unit_ids"].size() != b["unit_ids"].size():
			return a["unit_ids"].size() > b["unit_ids"].size()
		return str(a["label"]) < str(b["label"]))
	if out.size() > 12:
		out.resize(12)
	return out


## 本剧本该方实际存在的单位 id（盘上/已损失/待入场/初设清单）。
func _ai_present_unit_ids(state, side: String) -> Array:
	var seen := {}
	if state.unit_defs == null:
		return []
	for uid in state.unit_state:
		var d: Dictionary = state.unit_def(str(uid))
		if str(d.get("side", "")) == side:
			seen[str(uid)] = true
	for item in state.eliminated:
		if item is Dictionary and str(item.get("side", "")) == side:
			var eid := str(item.get("id", ""))
			if state.unit_defs.has(eid):
				seen[eid] = true
	for batch in state.due_reinforcements:
		if not (batch is Dictionary) or str(batch.get("side", "")) != side:
			continue
		for u in batch.get("units", []):
			if u is Dictionary:
				var uid := str(u.get("unitId", ""))
				if state.unit_defs.has(uid):
					seen[uid] = true
	var scenario_units = state.scenario.get("units", []) if state.scenario is Dictionary else []
	for entry in scenario_units:
		if not (entry is Dictionary):
			continue
		var uid := str(entry.get("unitId", ""))
		if not state.unit_defs.has(uid):
			continue
		var def: Dictionary = state.unit_defs.get(uid, {})
		var def_side := str(def.get("side", entry.get("side", "")))
		if def_side == side:
			seen[uid] = true
	return seen.keys()


## 1.8b 弹药池：作品给池名与显示顺序；core 只做点数记账。空数表示该方没有弹药池。
func ammo_pools(_side: String) -> Array:
	return []


## 顶栏弹药分段：{title, entries:[{text, color}], tooltip}。空数表示沿用 ammo_text。
func ammo_readout(_state, _side: String) -> Dictionary:
	return {}


## 通规条款覆盖层：{layer:"work", id, rulePrefix, constants:{key:{value, rule}}, add?}。
## 只能覆盖 series 登记表里 overridableAt 含 "work" 的键；默认不改任何通规值。
func rules_overlay() -> Dictionary:
	return {}
