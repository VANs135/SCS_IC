extends SceneTree

## Iron Curtain 批次 15：5.1a 堆叠上限（2 单位 + 1 攻击直升机、Commando 免计）、
## 5.1b Entry locations 增援免堆叠、5.1c/4.3a/7.2a 堆叠顺序与 1962 堆顶损失。
## 运行：godot --headless --path . --script tests/test_ic_stacking.gd

const WORK_ID := "iron-curtain"

var fails := 0


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	if cond:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label)


func _fresh(scenario: String = "10.3") -> GameState:
	var gs = GameState.new()
	gs.load_work(WORK_ID, scenario)
	return gs


func _empty_hex(gs) -> String:
	for k in gs.hexes:
		var hx := str(k)
		var h: Dictionary = gs.hexes[hx]
		if not bool(h.get("on_map", true)) or not bool(h.get("playable", true)):
			continue
		if gs.hex_units(hx).is_empty():
			return hx
	return ""


func _adjacent_empty(gs) -> Dictionary:
	for k in gs.hexes:
		var hx := str(k)
		var h: Dictionary = gs.hexes[hx]
		if not bool(h.get("on_map", true)) or not bool(h.get("playable", true)):
			continue
		if not gs.hex_units(hx).is_empty():
			continue
		for nb in gs.hexes[hx].get("nb", []):
			var nbs := str(nb)
			if nbs == "" or not gs.hexes.has(nbs):
				continue
			var nh: Dictionary = gs.hexes[nbs]
			if not bool(nh.get("on_map", true)) or not bool(nh.get("playable", true)):
				continue
			if gs.hex_units(nbs).is_empty():
				return {"a": hx, "b": nbs}
	return {}


func _unplaced(gs, side: String, need: int) -> Array:
	var out: Array = []
	for uid in gs.unit_defs:
		var d: Dictionary = gs.unit_defs[uid]
		if str(d.get("side", "")) != side:
			continue
		if gs.unit_state.has(uid):
			continue
		out.append(str(uid))
		if out.size() >= need:
			break
	return out


func _test_stacking_rules() -> void:
	var gs = _fresh("10.3")
	var p = gs.profile
	check_true("5.1a Commando special_forces ignored", not p.counts_for_stacking({"class": "special_forces", "type": "sf"}))
	check_true("5.1a Air Assault counts normally", p.counts_for_stacking({"class": "air_assault", "type": "Air Aslt", "air_mobile": true}))
	check_true("5.1a Attack Helicopter is extra-slot eligible",
		p.uses_stacking_extra_slot({"class": "aviation", "type": "avn", "air_mobile": true}))
	check("5.1a one extra slot", p.stacking_extra_slots("nato"), 1)

	# 2 普通 + 1 攻击直升机 = 满堆且不超堆。
	var gs2 = _fresh("10.3")
	var hx := _empty_hex(gs2)
	check_true("found empty hex", hx != "")
	for uid in ["IC4959", "IC4962", "IC5585"]:
		gs2._place_unit(uid, hx, false)
	check("5.1a stack_count 3", gs2.stack_count(hx, "nato"), 3)
	check_true("5.1a TWO + ONE attack helicopter fits", gs2._stack_fits_ids(gs2.hex_units_side(hx, "nato"), "nato", hx))
	check("5.1a no excess", gs2._stack_excess(gs2.hex_units_side(hx, "nato"), "nato", hx), 0)
	var picks := gs2.overstack_owner_picks("nato", "phase")
	var found := false
	for e in picks:
		if str(e.get("hex", "")) == hx:
			found = true
	check_true("5.1a TWO+ONE not reported as overstack", not found)

	# 2 普通 + 2 攻击直升机 = 超 1 个，须由拥有者选一个超额单位。
	gs2._place_unit("IC5596", hx, false)
	check_true("5.1a 2 normal + 2 helis overstack", not gs2._stack_fits_ids(gs2.hex_units_side(hx, "nato"), "nato", hx))
	check("5.1a excess 1", gs2._stack_excess(gs2.hex_units_side(hx, "nato"), "nato", hx), 1)
	picks = gs2.overstack_owner_picks("nato", "phase")
	var entry: Dictionary = {}
	for e in picks:
		if str(e.get("hex", "")) == hx:
			entry = e
	check_true("5.1a overstack pick reports hex", not entry.is_empty())
	if not entry.is_empty():
		check("5.1a overstack excess", int(entry.get("excess", -1)), 1)
		check_true("5.1a removing heli resolves", gs2.overstack_choice_ok("nato", hx, entry.get("ids", []), ["IC5596"]))
		check_true("5.1a removing normal resolves", gs2.overstack_choice_ok("nato", hx, entry.get("ids", []), ["IC4959"]))

	# 只有攻击直升机：0 普通 + 3 攻击直升机 = 1 个额外位 + 2 个普通位，也满堆。
	var gs3 = _fresh("10.3")
	var hx3 := _empty_hex(gs3)
	for uid in ["IC5585", "IC5596", "IC5606"]:
		gs3._place_unit(uid, hx3, false)
	check_true("5.1a 3 attack helicopters fit", gs3._stack_fits_ids(gs3.hex_units_side(hx3, "nato"), "nato", hx3))
	gs3._place_unit("IC5616", hx3, false)
	check_true("5.1a 4 attack helicopters overstack", not gs3._stack_fits_ids(gs3.hex_units_side(hx3, "nato"), "nato", hx3))

	# Commando 不占堆叠位：2 普通 + 1 Commando 仍合法；3 普通 + Commando 超 1。
	var gs4 = _fresh("10.3")
	var hx4 := _empty_hex(gs4)
	for uid in ["IC4959", "IC4962", "IC5570"]:
		gs4._place_unit(uid, hx4, false)
	check("5.1a commando not counted", gs4.stack_count(hx4, "nato"), 2)
	check_true("5.1a 2 normal + commando fits", gs4._stack_fits_ids(gs4.hex_units_side(hx4, "nato"), "nato", hx4))
	gs4._place_unit("IC4963", hx4, false)
	check("5.1a 3 normal + commando excess", gs4._stack_excess(gs4.hex_units_side(hx4, "nato"), "nato", hx4), 1)

	# Air Assault 正常占位：2 普通 + 1 Air Assault = 3 个占位 → 超 1。
	var gs5 = _fresh("10.3")
	var hx5 := _empty_hex(gs5)
	for uid in ["IC4959", "IC4962", "IC5705"]:
		gs5._place_unit(uid, hx5, false)
	check("5.1a air assault counts 3", gs5.stack_count(hx5, "nato"), 3)
	check("5.1a air assault excess 1", gs5._stack_excess(gs5.hex_units_side(hx5, "nato"), "nato", hx5), 1)

	# 3 普通 + 1 攻击直升机：超 1，但挑掉直升机后剩 3 普通仍超堆叠，必须判非法。
	var gs6 = _fresh("10.3")
	var hx6 := _empty_hex(gs6)
	for uid in ["IC4959", "IC4962", "IC4963", "IC5585"]:
		gs6._place_unit(uid, hx6, false)
	check("5.1a 3 normal + 1 heli excess 1", gs6._stack_excess(gs6.hex_units_side(hx6, "nato"), "nato", hx6), 1)
	check_true("5.1a removing heli alone leaves overstack (rejected)", not gs6.overstack_choice_ok("nato", hx6, gs6.hex_units_side(hx6, "nato"), ["IC5585"]))
	check_true("5.1a removing normal resolves", gs6.overstack_choice_ok("nato", hx6, gs6.hex_units_side(hx6, "nato"), ["IC4959"]))


func _test_entry_reinforcements() -> void:
	var gs = _fresh("10.3")
	gs.active_side = "nato"
	var hx := _empty_hex(gs)
	check_true("5.1b found empty hex", hx != "")
	var units := _unplaced(gs, "nato", 4)
	check("5.1b found 4 unplaced nato units", units.size(), 4)
	if units.size() < 4 or hx == "":
		return
	var batch := {"units": [], "hexes": [hx], "formation": "TEST-5.1b"}
	for uid in units:
		batch["units"].append({"unitId": uid, "stepLoss": false})
	var r: Dictionary = gs._place_batch(batch, "nato")
	check("5.1b placed all 4", int(r.get("placed", 0)), 4)
	for uid in units:
		var st: Dictionary = gs.unit_state.get(uid, {})
		check("5.1b %s in test hex" % uid, str(st.get("hex", "")), hx)
		check_true("5.1b %s marked reinforced" % uid, bool(st.get("reinforced", false)))
	# 5.1b：入场格内增援不占堆叠、不被阶段末超堆叠结算处理。
	check("5.1b stack_count 0 for entry reinforcements", gs.stack_count(hx, "nato"), 0)
	var picks: Array = gs.overstack_owner_picks("nato", "phase")
	var found := false
	for e in picks:
		if str(e.get("hex", "")) == hx:
			found = true
	check_true("5.1b entry stack not reported as overstack", not found)
	# 离开 Entry location 后恢复计入堆叠。
	var other := _empty_hex(gs)
	gs.unit_state[units[0]]["hex"] = other
	check("5.1b moved-out reinforcement counts", gs._stack_units_kind(units[0]), "normal")
	# 非增援（初设单位）在同样格仍按普通堆叠处理。
	var gs2 = _fresh("10.3")
	var hx2 := _empty_hex(gs2)
	for uid in ["IC4959", "IC4962", "IC4963"]:
		gs2._place_unit(uid, hx2, false)
	check("5.1b non-reinforcement still overstack", gs2._stack_excess(gs2.hex_units_side(hx2, "nato"), "nato", hx2), 1)


func _test_stack_order_and_1962_top() -> void:
	# 5.1c：最强 Attack Strength 自动置顶，与入参数组顺序无关。
	var gs = _fresh("10.3")
	var hx := _empty_hex(gs)
	gs._place_unit("IC4959", hx, false)  # attack 8
	gs._place_unit("IC4962", hx, false)  # attack 10
	check("5.1c strongest attack on top", gs.stack_top(["IC4959", "IC4962"]), "IC4962")
	check("5.1c strongest top reversed", gs.stack_top(["IC4962", "IC4959"]), "IC4962")

	# 5.1c：同值并列由拥有者自选堆顶（通过作品菜单动作）。
	var gs2 = _fresh("10.3")
	gs2.active_side = "nato"
	var hx2 := _empty_hex(gs2)
	gs2._place_unit("IC4962", hx2, false)  # attack 10
	gs2._place_unit("IC4963", hx2, false)  # attack 10
	var ids := gs2.hex_units_side(hx2, "nato")
	check("5.1c tie candidates count", gs2.stack_top_candidates(hx2, "nato").size(), 2)
	check_true("5.1c tied unit cannot be chosen alone", gs2.set_stack_top(hx2, "nato", "IC4959") == false)
	var p = gs2.profile
	var before: String = gs2.stack_top(ids)
	var other := "IC4963" if before == "IC4962" else "IC4962"
	var acts: Array = p.unit_rule_actions(gs2, other, "", [])
	check_true("5.1c choose-top action offered for tied non-top", acts.size() >= 1 and str(acts[0].get("id", "")) == "chooseStackTop")
	check_true("5.1c apply choose-top action", p.apply_rule_action(gs2, {"id": "chooseStackTop", "uid": other}))
	check("5.1c chosen tied unit on top", gs2.stack_top(ids), other)
	check_true("5.1c top choice undoable", gs2.undo())
	check("5.1c undo restores prior top", gs2.stack_top(ids), before)

	# 7.2a：1962 攻击损失只落在攻击堆实际参战的堆顶；同值堆顶按拥有者自选。
	var gs3 = _fresh("10.3")
	var pair := _adjacent_empty(gs3)
	if pair.is_empty():
		check_true("7.2a found adjacent empty hexes", false)
		return
	var ahx := str(pair["a"])
	var dhx := str(pair["b"])
	gs3._place_unit("IC4962", ahx, false)
	gs3._place_unit("IC4963", ahx, false)
	gs3._place_unit("IC5069", dhx, false)
	gs3.set_stack_top(ahx, "nato", "IC4963")
	check("7.2a chosen top before resolver", gs3.stack_top(["IC4962", "IC4963"]), "IC4963")
	var hit := false
	for seed_value in range(1, 240):
		gs3.rng.seed = seed_value
		var d: Dictionary = gs3.profile.rules.resolve_1962(gs3, dhx, ["IC4962", "IC4963"], false, 1962)
		if int(d.get("atk_loss", 0)) == 1:
			hit = true
			var protect: Dictionary = d.get("ic_protect", {})
			check_true("7.2a failed top is chosen top (not group[0])", not bool(protect.get("IC4963", false)))
			check_true("7.2a other stack unit protected", bool(protect.get("IC4962", false)))
			break
	check_true("7.2a found seed with attacker loss", hit)


## SCS 4.0a 的结算时点（IC 专规只在 5.1b 上覆盖通规）：
##  - 每个阶段末都查（IC 没有把时点收到移动/进击）；
##  - 突袭瞬间不消灭（以「发起格不超堆叠才可突袭」拦掉）；
##  - 撤退造成的超堆叠延到本方下一个移动阶段末；
##  - 增援在入场格完全不参与堆叠（5.1b），所以增援阶段末不结算它们，同格普通单位照结算。
func _test_overstack_timing() -> void:
	var gs = _fresh("10.3")
	check("4.0a IC 每个阶段末都查（阶段清单空=全部）",
		gs.profile.overstack_check_phases("nato").size(), 0)
	check("4.0a 阶段末效果=消灭超额", gs.profile.overstack_effect("phase"), "destroy")
	check("4.0a 撤退超堆叠=延后", gs.profile.overstack_effect("retreat"), "defer")
	check("4.0a 回合末不另查", gs.profile.overstack_effect("end"), "none")
	check_true("4.0a 没有回合末额外检查", not gs.profile.overstack_check_turn_end())
	check_true("4.0a 战斗/突袭瞬间不消灭", not gs.profile.checks_overstack_at_combat())

	# 增援阶段末：入场格增援免堆叠，同格 3 枚普通单位仍超 1 并等拥有者选。
	var gs2 = _fresh("10.3")
	gs2.active_side = "nato"
	gs2.phase = GameState.Phase.REINFORCEMENT
	var hx := _empty_hex(gs2)
	var reins := _unplaced(gs2, "nato", 4)
	var batch := {"units": [], "hexes": [hx], "formation": "TEST-5.1b-timing"}
	for uid in reins:
		batch["units"].append({"unitId": uid, "stepLoss": false})
	var r: Dictionary = gs2._place_batch(batch, "nato")
	check("5.1b 增援到场 4 枚", int(r.get("placed", 0)), 4)
	# 再往同一格塞 3 枚本来就在图上的普通单位（不占 5.1b 增援豁免）。
	var normals: Array = []
	for uid2 in gs2.unit_state:
		if normals.size() >= 3:
			break
		var st2: Dictionary = gs2.unit_state[uid2]
		if str(gs2.unit_side(str(uid2))) != "nato" or str(st2.get("hex", "")) == "":
			continue
		if bool(st2.get("reinforced", false)) or reins.has(str(uid2)):
			continue
		normals.append(str(uid2))
	check("5.1b 找到 3 枚图上普通单位", normals.size(), 3)
	for uid2 in normals:
		gs2.unit_state[uid2]["hex"] = hx
	check("5.1b 入场格增援不计位，3 枚普通超 1",
		gs2._stack_excess(gs2.hex_units_side(hx, "nato"), "nato", hx), 1)
	var applied: Dictionary = gs2.apply_overstack("nato", "phase")
	var pend: Array = applied.get("pending_hexes", [])
	check_true("5.1b 增援阶段末只排队这一格", pend.has(hx))
	var entry := {}
	for e in gs2.overstack_entries("nato"):
		if str(e.get("hex", "")) == hx:
			entry = e
	check_true("5.1b 该格进了拥有者待选队列", not entry.is_empty())
	check("5.1b 待选超额=1", int(entry.get("excess", -1)), 1)
	var pick := ""
	for uid3 in entry.get("ids", []):
		if not bool(gs2.unit_state.get(str(uid3), {}).get("reinforced", false)):
			pick = str(uid3)
			break
	check_true("5.1b 待选集合里有普通单位可选", pick != "")
	if pick != "":
		check_true("5.1b 拥有者的选择被接受",
			bool(gs2.resolve_overstack_choice(hx, "nato", [pick]).get("ok", false)))
	var still := 0
	for uid4 in reins:
		if gs2.is_alive(uid4) and str(gs2.unit_state.get(str(uid4), {}).get("hex", "")) == hx:
			still += 1
	check("5.1b 4 枚入场增援一枚不少", still, 4)
	check("5.1b 结算后普通单位剩 2", gs2.stack_count(hx, "nato"), 2)

	# 玩家手动入场（窗口里选算子点格）也必须带上 5.1b 豁免：旧版只有自动入场
	# 打 reinforced 标记，手工落子的增援会在阶段末被当普通单位算进超堆叠消灭。
	var gs4 = _fresh("10.3")
	var hx4 := _empty_hex(gs4)
	var manual: Array = []
	for uid5 in gs4.unit_defs:
		if manual.size() >= 3:
			break
		var d5: Dictionary = gs4.unit_defs[uid5]
		if str(d5.get("side", "")) != "nato" or gs4.unit_state.has(str(uid5)):
			continue
		if not gs4.profile.counts_for_stacking(d5):
			continue
		manual.append(str(uid5))
	check("5.1b 手动入场有 3 枚可放", manual.size(), 3)
	var batch4 := {"units": [], "hexes": [hx4], "side": "nato", "formation": "TEST-5.1b-manual"}
	for uid6 in manual:
		batch4["units"].append({"unitId": uid6, "stepLoss": false})
	gs4.due_reinforcements = [batch4]
	check_true("5.1b 手动入场格在本组入场池内",
		gs4.reinforcement_entry_hexes(0).has(hx4))
	var r4: Dictionary = gs4.place_reinforcement_units(0, hx4, manual)
	check("5.1b 手动入场放 3 枚", int(r4.get("placed", 0)), 3)
	var flagged := 0
	for uid7 in manual:
		if bool(gs4.unit_state.get(str(uid7), {}).get("reinforced", false)) \
				and gs4.profile.unit_ignored_for_stacking(gs4, str(uid7)):
			flagged += 1
	check("5.1b 手动入场 3 枚都免堆叠", flagged, 3)
	check("5.1b 手动入场 3 枚不占堆叠位", gs4.stack_count(hx4, "nato"), 0)
	var normals4: Array = []
	for uid8 in gs4.unit_state:
		if normals4.size() >= 3:
			break
		var st8: Dictionary = gs4.unit_state[uid8]
		if str(gs4.unit_side(str(uid8))) != "nato" or str(st8.get("hex", "")) == "":
			continue
		if bool(st8.get("reinforced", false)):
			continue
		normals4.append(str(uid8))
	for uid8 in normals4:
		gs4.unit_state[uid8]["hex"] = hx4
	var applied4: Dictionary = gs4.apply_overstack("nato", "phase")
	check_true("5.1b 手动入场格阶段末只排队普通单位",
		(applied4.get("pending_hexes", []) as Array).has(hx4))
	var entry4 := {}
	for e4 in gs4.overstack_entries("nato"):
		if str(e4.get("hex", "")) == hx4:
			entry4 = e4
	var only_normals := true
	for uid9 in entry4.get("ids", []):
		if bool(gs4.unit_state.get(str(uid9), {}).get("reinforced", false)):
			only_normals = false
	check_true("5.1b 手动入场增援不在消灭候选里", only_normals)

	# 4.0a：撤退造成的超堆叠，本回合剩下的阶段都不提前结算，
	# 到自己下一个移动阶段末才放行。
	var gs3 = _fresh("10.3")
	var hx3 := _empty_hex(gs3)
	gs3.turn = 3
	gs3._mark_overstack_deferred("nato", hx3)
	gs3.phase = GameState.Phase.COMBAT
	check_true("4.0a 撤退超堆叠本回合不结算", gs3._is_overstack_deferred("nato", hx3, "phase"))
	gs3.turn = 4
	gs3.phase = GameState.Phase.COMBAT
	check_true("4.0a 下一回合战斗阶段仍延后", gs3._is_overstack_deferred("nato", hx3, "phase"))
	gs3.phase = GameState.Phase.MOVEMENT
	check_true("4.0a 下一友军移动阶段末放行", not gs3._is_overstack_deferred("nato", hx3, "phase"))


func _init() -> void:
	_test_stacking_rules()
	_test_entry_reinforcements()
	_test_stack_order_and_1962_top()
	_test_overstack_timing()
	print("IC STACKING  fails=%d" % fails)
	quit(0 if fails == 0 else 1)