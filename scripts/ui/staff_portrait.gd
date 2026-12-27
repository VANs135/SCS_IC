extends Button

signal actor_changed

## 替换显示层即可接入 Live2D。按钮、触摸区域和命令确认不依赖角色资源。
## SCS_IC 只带 IC 一本：参谋立绘按 阵营（nato/wp）× 年代（1945/1962+）选一张，
## 未知作品/阵营/剧本落回默认参谋图。
const DEFAULT_TEXTURE := preload("res://assets/staff/advisor.jpg")
const TEXTURES := {
	"us_armor_colonel_1945": preload("res://assets/staff/portraits/us_armor_colonel_1945.png"),
	"us_armor_colonel_1989": preload("res://assets/staff/portraits/us_armor_colonel_1989.png"),
	"soviet_armor_colonel_1945": preload("res://assets/staff/portraits/soviet_armor_colonel_1945.png"),
	"soviet_armor_colonel_1989": preload("res://assets/staff/portraits/soviet_armor_colonel_1989.png"),
}
const LABELS := {
	"us_armor_colonel_1945": "美军装甲兵上校 · 1945",
	"us_armor_colonel_1989": "美军装甲兵上校 · 1989",
	"soviet_armor_colonel_1945": "苏军装甲兵上校 · 1945",
	"soviet_armor_colonel_1989": "苏军装甲兵上校 · 1989",
}
## IC 10.1 / 10.2 是 1945 年，其余剧本（10.3–10.8）都是 1962 及以后。
const SCENARIO_1945 := ["10.1", "10.2"]
const FAMILY_BY_SIDE := {"nato": "us", "wp": "soviet"}
# 批次44：立绘名牌同对局内合成器皮肤（深靛底 + 霓虹青描边），旧暖棕/黄铜色作废。
const INK := Color(0.048, 0.06, 0.125, 0.96)
const BRASS := Color(0.52, 0.86, 1.0)
const TAG_HEIGHT := 15.0
var actor_slot := Control.new()
var portrait_id := ""
var portrait_texture: Texture2D = DEFAULT_TEXTURE
var _speaking := false


## Work / scenario / viewed side -> portrait id. Empty means the fallback advisor
## image is used (unknown work, side or scenario).
static func select_id(work_id: String, scenario_id: String, side: String, _seed_value: int = 0) -> String:
	if work_id != "iron-curtain":
		return ""
	var family := str(FAMILY_BY_SIDE.get(side, ""))
	if family == "":
		return ""
	var era_tag := "1945" if scenario_id in SCENARIO_1945 else "1989"
	var id := "%s_armor_colonel_%s" % [family, era_tag]
	return id if TEXTURES.has(id) else ""


static func label_for(id: String) -> String:
	return str(LABELS.get(id, "参谋"))


static func has_portrait(id: String) -> bool:
	return TEXTURES.has(id)


static func texture_for(id: String) -> Texture2D:
	return TEXTURES.get(id, DEFAULT_TEXTURE)


static func portrait_ids() -> Array:
	return TEXTURES.keys()


static func default_texture() -> Texture2D:
	return DEFAULT_TEXTURE


func _ready() -> void:
	name = "StaffPortrait"
	tooltip_text = "参谋室 · 汇报军情、拟订行军方案"
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for key in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(key, StyleBoxEmpty.new())
	actor_slot.name = "ActorSlot"
	actor_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actor_slot.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	add_child(actor_slot)
	actor_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)


func set_portrait(id: String) -> void:
	var next_id := id if has_portrait(id) else ""
	if next_id == portrait_id:
		return
	portrait_id = next_id
	portrait_texture = texture_for(next_id) if next_id != "" else DEFAULT_TEXTURE
	queue_redraw()


func install_actor(actor: Control) -> void:
	for child in actor_slot.get_children():
		actor_slot.remove_child(child)
		child.queue_free()
	if actor != null:
		actor_slot.add_child(actor)
		actor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		actor_slot.move_to_front()
		set_speaking(_speaking)
	actor_changed.emit()
	queue_redraw()


func set_speaking(value: bool) -> void:
	_speaking = value
	for actor in actor_slot.get_children():
		if actor.has_method("set_speaking"):
			actor.call("set_speaking", value)
	queue_redraw()


func _draw() -> void:
	if actor_slot.get_child_count() > 0:
		return
	var edge := Color(0.8, 0.98, 1.0) if is_hovered() or _speaking else BRASS
	var area := Rect2(0.0, 0.0, size.x, maxf(1.0, size.y - TAG_HEIGHT))
	if portrait_texture != null:
		var tex_size := portrait_texture.get_size()
		if tex_size.x > 0.0 and tex_size.y > 0.0:
			var ratio := minf(area.size.x / tex_size.x, area.size.y / tex_size.y)
			var draw_size := tex_size * ratio
			var pos := Vector2(
				roundf(area.position.x + (area.size.x - draw_size.x) * 0.5),
				roundf(area.end.y - draw_size.y))
			var tint := Color(1.08, 1.08, 1.08) if is_hovered() or _speaking else Color.WHITE
			draw_texture_rect(portrait_texture, Rect2(pos, draw_size), false, tint)
	var tag := StyleBoxFlat.new()
	tag.bg_color = INK
	tag.border_color = edge
	tag.set_border_width_all(1)
	tag.set_corner_radius_all(4)
	var x := roundf(size.x * 0.5)
	draw_style_box(tag, Rect2(x - 18, size.y - TAG_HEIGHT, 36, TAG_HEIGHT))
	draw_string(get_theme_default_font(),
		Vector2(x - 18, size.y - 4), "参谋", HORIZONTAL_ALIGNMENT_CENTER, 36, 10, edge)