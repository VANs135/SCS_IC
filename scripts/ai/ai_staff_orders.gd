extends RefCounted

## 共用行军校验与执行：把指令台/参谋室批准的行军命令交给规则层逐条落子。

static func can_march(s: GameState) -> bool:
	return not s.game_over and not s.setup_active and s.phase in [GameState.Phase.MOVEMENT, GameState.Phase.EXPLOITATION] \
		and s.bridge_pending().is_empty() and not s.reinforcement_hold_pending


static func _ready_unit(s: GameState, uid: String) -> bool:
	if not s.is_on_map(uid) or s.unit_side(uid) != s.active_side or s.movement_block_reason(uid) != "" \
			or float(s.unit_state[uid].get("mp_spent", 0)) > 0.001:
		return false
	return not s.profile.has_method("movement_bundle") or s.profile.movement_bundle(s, uid) == [uid]


## 批准后逐条重算，出现桥梁决策、容量不足或路线变化立即交还指挥权。
static func execute(s: GameState, plan: Dictionary, first_only := false) -> Dictionary:
	var result := {"done": 0, "focus": "", "reason": ""}
	if not can_march(s) or plan.get("side") != s.active_side or s.state_revision != plan.revision \
			or s.turn != plan.turn or s.phase != plan.phase:
		result.reason = "局面已变，请重新拟案"
		return result
	for m in plan.moves:
		var uid := str(m.uid)
		if not _ready_unit(s, uid) or s.unit_state[uid].hex != m.from:
			result.reason = "部队状态已变"
			break
		var field := s.walk_field(uid)
		if s.path_from(field, m.to) != m.path or (not s.is_exit_hex(m.to) and s.stack_room_at(m.to, s.active_side) < 1) \
				or not s.move_unit(uid, m.to, field.dist, field):
			result.reason = "原路线或落点不可用"
			break
		if s.is_on_map(uid):
			s.finish_move([uid])
		result.done += 1
		result.focus = m.focus
		if not s.bridge_pending().is_empty():
			result.reason = "请先处理桥梁判定"
			break
		if first_only or s.game_over:
			break
	return result