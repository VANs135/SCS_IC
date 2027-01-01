extends Control

## 「表格」窗：右上角设置菜单 → 表格。窗口顶部一行页签，一页 = 印刷表里的一张表。
## 表名与表头按规则书原表出中文，数值原样照数据（P / ot / 1/2 等缩写在表下注里解释）。
## 只看不用：本窗不参与任何规则判定，地形名与数值一律照 data/works/ic 的图表库。
## 非模态：窗只占右上角一小块、不做背景变暗，盘面照旧可点可看（要一边查表一边移动/决定打不打）；
## 窗只由玩家主动关闭（关闭键 / Esc），点窗外的地图不关也不挡。

signal closed

const TerrainNames = preload("res://scripts/core/terrain_names.gd")

const C_TEXT := Color(0.93, 0.96, 1.0)
const C_MUTED := Color(0.66, 0.75, 0.87)
const C_AMBER := Color(0.52, 0.86, 1.0)
const C_LINE := Color(0.255, 0.395, 0.545)
const C_ROW := Color(0.09, 0.115, 0.205, 0.5)

const HEAD_SIZE := 8.5
const CELL_SIZE := 8.5
## 卡片外框占宽：左右边距 8+8 加卡片描边 1+1（不随页变）。
const CARD_CHROME_W := 18.0
## 折注释行的安全留白：字形量宽与排版可能有 1px 出入，少给 2px 免得最末一字被切。
const NOTE_WRAP_SLACK := 2.0

var _built := false
var _card: PanelContainer
var _head: HBoxContainer
var _title_label: Label
var _subtitle_label: Label
var _tabs: HBoxContainer
var _scroll: ScrollContainer
var _page_box: VBoxContainer
var _note_label: Label
var _close_button: Button
var _specs: Array = []
var _tab_buttons: Array = []
var _page := 0
var _dragging := false
var _drag_off := Vector2.ZERO
## 玩家拖过窗就以拖到的位置为准（关窗再开回默认右上角）；(-1,-1) = 没拖过。
var _pinned := Vector2(-1.0, -1.0)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 窗外一律透过去：不做背景压暗，盘面照旧能点、能看。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 130
	set_process_unhandled_input(true)
	visible = false
	_build()


func _build() -> void:
	if _built:
		return
	_built = true

	var card := PanelContainer.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.048, 0.06, 0.125, 0.97)
	card_style.border_width_left = 1
	card_style.border_width_right = 1
	card_style.border_width_top = 1
	card_style.border_width_bottom = 1
	card_style.border_color = C_LINE
	card_style.set_corner_radius_all(6)
	card_style.shadow_color = Color(0.36, 0.93, 1.0, 0.28)
	card_style.shadow_size = 6
	card.add_theme_stylebox_override("panel", card_style)
	_card = card
	add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_bottom", 5)
	card.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 2)
	margin.add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	# 标题行就是窗把手：按住拖走整张卡（页签、表体、关闭键各管各的）。
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_default_cursor_shape = Control.CURSOR_DRAG
	head.gui_input.connect(_on_head_gui_input)
	root.add_child(head)
	_head = head

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(title_box)

	_title_label = Label.new()
	_title_label.text = "表格"
	_title_label.add_theme_font_size_override("font_size", 12)
	_title_label.add_theme_color_override("font_color", C_AMBER)
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.add_theme_font_size_override("font_size", 7.5)
	_subtitle_label.add_theme_color_override("font_color", C_MUTED)
	_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(_subtitle_label)

	_close_button = Button.new()
	_close_button.text = "关闭"
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.flat = true
	_close_button.custom_minimum_size = Vector2(40, 18)
	_close_button.add_theme_font_size_override("font_size", 8)
	_close_button.add_theme_color_override("font_color", C_TEXT)
	_close_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_close_button.pressed.connect(close)
	head.add_child(_close_button)

	var rule := ColorRect.new()
	rule.color = C_LINE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(rule)

	# 页签排一行：五张表一行放得下，两行反而显得零碎。
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 3)
	root.add_child(_tabs)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(_scroll)

	_page_box = VBoxContainer.new()
	_page_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_box.add_theme_constant_override("separation", 1)
	_scroll.add_child(_page_box)

	_note_label = Label.new()
	# 注释行在 _layout_page 里按内宽手工折行：不用 Label 自适应折行。
	# 自适应折行的最小高度要等下一帧按新宽度重排才准（首帧甚至按 1px 宽折出一千多像素高），
	# 窗高就会先按错值写、下一帧再被撑大——开窗/换页的跳动就是这么来的。
	_note_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_note_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note_label.add_theme_font_size_override("font_size", 8)
	_note_label.add_theme_color_override("font_color", C_MUTED)
	_note_label.add_theme_constant_override("line_spacing", 1)
	_note_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_note_label)


## charts 是图表库原文的字典（tem / tec45 / tec62 / crt45 / crt62 / nuclear / chemical），
## 缺哪张就不开哪一页（五张表一行页签正好放得下）。era_name 只用来写副标题。
## era / era_split 给的是本局年代：早于分界只开早期那套表，之后只开后期那套表
## （另一套在本局根本用不上，白占一排页签、还把窗撑宽）。给 0 时两套都开。
func open(charts: Dictionary, era_name: String = "", era: int = 0, era_split: int = 0) -> void:
	if not _built:
		_build()
	var mode := ""
	if era > 0 and era_split > 0:
		mode = "early" if era <= era_split else "late"
	_specs = _specs_from(charts, mode)
	if _specs.is_empty():
		return
	_subtitle_label.text = "印刷表格 · 中文"
	if era_name != "":
		_subtitle_label.text += " · " + era_name
	_rebuild_tabs()
	_dragging = false
	_pinned = Vector2(-1.0, -1.0)
	visible = true
	# _show_page 同步把卡片尺寸与位置写定（不等帧），首帧画出来就是最终样子。
	_show_page(0)


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func page_count() -> int:
	return _specs.size()


func page_titles() -> Array:
	var out: Array = []
	for spec in _specs:
		out.append(str(spec.get("tab", spec.get("title", ""))))
	return out


func current_page() -> int:
	return _page


## 当前页的表头与行（测试和目检都从这里读，别去翻节点树）。
func page_table(index: int = -1) -> Dictionary:
	var i := _page if index < 0 else index
	if i < 0 or i >= _specs.size():
		return {}
	return _specs[i]


func show_page(index: int) -> void:
	if index >= 0 and index < _specs.size():
		_show_page(index)


# ---------------------------------------------------------------- layout
## 窗只占屏幕右上角一小块：宽按当前页内容收（不拉满屏），高按内容收、
## 超过八成就把超出的行交给滚动框。盘面既不变暗也不被整块挡住。
## 整个布局在换页的同一拍算完并写定 _card 尺寸与位置（不 await 帧）：
## 以前要等两帧才量尺寸，量的时候注释还没按新宽度折行、滚动条也还没出现，
## 于是开窗先在左上角以旧尺寸闪一两帧再跳到右上角；换页则先撑大再缩回。
func _layout_page(spec: Dictionary) -> void:
	if _card == null:
		return
	var vp := get_viewport_rect().size
	if vp.x <= 1.0 or vp.y <= 1.0:
		vp = Vector2(1280, 900)
	var cap_h := maxf(200.0, vp.y - 96.0)
	# 内宽 = 本页最宽的那条：表体、页签行、标题行里取最大；注释按这个宽折行，不参与撑宽。
	var inner_w := maxf(_page_box.get_combined_minimum_size().x, _tabs.get_combined_minimum_size().x)
	inner_w = floorf(maxf(inner_w, _head.get_combined_minimum_size().x))
	var notes: Array = spec.get("notes", [])
	_note_label.text = _wrap_note("\n".join(notes), maxf(24.0, inner_w - NOTE_WRAP_SLACK))
	_note_label.custom_minimum_size = Vector2(inner_w, 0.0)
	# 先把滚动框最小高度清零，量出来的就是「标题 + 页签 + 注释」的固定高度。
	_scroll.custom_minimum_size.y = 0.0
	var fixed_h := _card.get_combined_minimum_size().y
	var rows_h := _page_box.get_combined_minimum_size().y
	var room := rows_h
	if fixed_h + rows_h > cap_h:
		# 行数多的那一页（地形移动 15 行）：只把滚动框压到剩下这点高度，
		# 窗高封在屏高以内。
		room = maxf(60.0, cap_h - fixed_h)
	_scroll.custom_minimum_size.y = room
	# 滚动条宽度一律先留出来（不管这一页眼下用不用滚动）：滚动条出现/消失会让
	# ScrollContainer 的最小宽在 inner_w 与 inner_w + 条宽之间来回变，窗宽跟着两态跳、
	# 右对齐的左边缘也会抖；固定留出这一条，页宽与窗位就与滚动条状态无关。
	var bar_w := _scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var w := minf(inner_w + bar_w + CARD_CHROME_W, vp.x - 24.0)
	var h := minf(fixed_h + room, cap_h)
	_card.size = Vector2(w, h)
	# 默认贴右上角；玩家拖过就留在拖到的位置（换页、改尺寸都跟着走，不弹回角落）。
	if _pinned.x >= 0.0:
		_card.position = _clamp_pos(_pinned, vp)
	else:
		_card.position = Vector2(maxf(12.0, vp.x - w - 14.0), 52.0)


## 注释按给定宽度逐字折行（中英混排、保留原有换行）。量宽用标签自己的字体与字号，
## 这样折出来的行数与标签自己的最小高度一致，窗高一步到位。
func _wrap_note(text_value: String, width: float) -> String:
	if text_value == "":
		return ""
	var font := _note_label.get_theme_font("font")
	var fsize := _note_label.get_theme_font_size("font_size")
	if font == null:
		return text_value
	var out: Array = []
	for para in text_value.split("\n"):
		var line := ""
		for ch in para:
			var cand := line + ch
			if line != "" and font.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x > width:
				out.append(line)
				line = ch
			else:
				line = cand
		out.append(line)
	return "\n".join(out)


## 拖动时不许把窗拖出屏：至少留 44 宽的标题能抓回来。
func _clamp_pos(p: Vector2, vp: Vector2) -> Vector2:
	var w := _card.size.x if _card != null else 0.0
	var h := _card.size.y if _card != null else 0.0
	var keep := minf(44.0, w)
	return Vector2(
		clampf(p.x, keep - w, maxf(keep - w, vp.x - keep)),
		clampf(p.y, 0.0, maxf(0.0, vp.y - minf(24.0, h))))


## 标题行上的拖动：按下记下抓点偏移，移动时整卡跟着鼠标走。
func _on_head_gui_input(event: InputEvent) -> void:
	if _card == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_off = get_global_mouse_position() - _card.global_position
		else:
			_dragging = false
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_move_card_to(get_global_mouse_position() - _drag_off)
		accept_event()


func _move_card_to(global_top_left: Vector2) -> void:
	if _card == null:
		return
	var vp := get_viewport_rect().size
	var local := global_top_left - global_position
	_pinned = _clamp_pos(local, vp)
	_card.position = _pinned


## 测试与外部摆位用：直接给窗的左上角（本控件坐标系）。
func move_card_to(pos: Vector2) -> void:
	if _card == null:
		return
	var vp := get_viewport_rect().size
	_pinned = _clamp_pos(pos, vp)
	_card.position = _pinned


func card_position() -> Vector2:
	return _card.position if _card != null else Vector2.ZERO


func _rebuild_tabs() -> void:
	for c in _tabs.get_children():
		_tabs.remove_child(c)
		c.queue_free()
	_tab_buttons = []
	for i in _specs.size():
		var spec: Dictionary = _specs[i]
		var b := Button.new()
		b.text = str(spec.get("tab", spec.get("title", "")))
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_size_override("font_size", 9)
		b.pressed.connect(_show_page.bind(i))
		_tabs.add_child(b)
		_tab_buttons.append(b)
	_restyle_tabs()


func _restyle_tabs() -> void:
	for i in _tab_buttons.size():
		var b: Button = _tab_buttons[i]
		if b == null or not is_instance_valid(b):
			continue
		var active := i == _page
		var style := StyleBoxFlat.new()
		style.bg_color = C_LINE if active else Color(0.075, 0.095, 0.185, 0.75)
		style.border_color = C_LINE if active else Color(C_LINE, 0.45)
		style.set_border_width_all(1)
		style.set_corner_radius_all(4)
		style.content_margin_left = 4
		style.content_margin_right = 4
		style.content_margin_top = 1
		style.content_margin_bottom = 1
		b.add_theme_stylebox_override("normal", style)
		var hover := style.duplicate() as StyleBoxFlat
		hover.bg_color = C_LINE.lightened(0.12) if active else C_LINE.darkened(0.15)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", hover)
		b.add_theme_color_override("font_color", Color.WHITE if active else C_MUTED)
		b.add_theme_color_override("font_hover_color", Color.WHITE)


func _show_page(index: int) -> void:
	if index < 0 or index >= _specs.size():
		return
	_page = index
	_restyle_tabs()
	for c in _page_box.get_children():
		_page_box.remove_child(c)
		c.queue_free()
	var spec: Dictionary = _specs[index]
	var header: Array = spec.get("header", [])
	var widths: Array = spec.get("widths", [])
	var rows: Array = spec.get("rows", [])
	_page_box.add_child(_make_row(header, widths, true))
	for i in rows.size():
		_page_box.add_child(_make_row(rows[i], widths, false, i % 2 == 1))
	if _scroll != null:
		_scroll.scroll_vertical = 0
	_layout_page(spec)


func _make_row(cells: Array, widths: Array, is_head: bool, striped: bool = false) -> Control:
	var holder := PanelContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_head or striped:
		var bg := StyleBoxFlat.new()
		bg.bg_color = C_ROW if not is_head else Color(0.12, 0.16, 0.29, 0.92)
		bg.set_corner_radius_all(2)
		bg.content_margin_left = 2
		bg.content_margin_right = 2
		bg.content_margin_top = 1
		bg.content_margin_bottom = 1
		holder.add_theme_stylebox_override("panel", bg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(row)
	for i in cells.size():
		var w: float = float(widths[i]) if i < widths.size() else 72.0
		var label := Label.new()
		label.text = str(cells[i])
		label.custom_minimum_size = Vector2(w, 0)
		label.size_flags_horizontal = Control.SIZE_FILL
		label.add_theme_font_size_override("font_size", HEAD_SIZE if is_head else CELL_SIZE)
		label.add_theme_color_override("font_color", C_AMBER if is_head else C_TEXT)
		row.add_child(label)
	return holder


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 表数据 → 页面
## mode："" 两套都开；"early" 只开早期那套；"late" 只开后期那套。
## 每页可带 "era" 标记，没标记的（地形移动、核 / 化）任何年代都开。
func _specs_from(charts: Dictionary, mode: String = "") -> Array:
	var out: Array = []
	var tem: Dictionary = charts.get("tem", {})
	if not tem.is_empty():
		out.append(_tem_spec(tem))
	var tec45: Dictionary = charts.get("tec45", {})
	if not tec45.is_empty():
		out.append(_tec_spec(tec45, "地形战斗 · 1945", "地形战斗 1945", "1945 地形战斗效果表", "early"))
	var tec62: Dictionary = charts.get("tec62", {})
	if not tec62.is_empty():
		out.append(_tec_spec(tec62, "地形战斗 · 1962–1989", "地形战斗 62–89", "1962–1989 地形战斗效果表", "late"))
	var crt45: Dictionary = charts.get("crt45", {})
	if not crt45.is_empty():
		out.append(_crt45_spec(crt45))
	var crt62: Dictionary = charts.get("crt62", {})
	if not crt62.is_empty():
		out.append(_crt62_spec(crt62))
	var nuclear: Dictionary = charts.get("nuclear", {})
	if not nuclear.is_empty():
		out.append(_nuclear_spec(nuclear))
	var chemical: Dictionary = charts.get("chemical", {})
	if not chemical.is_empty():
		out.append(_chemical_spec(chemical))
	if mode == "":
		return out
	var kept: Array = []
	for spec in out:
		var tag := str(spec.get("era", ""))
		if tag == "" or tag == mode:
			kept.append(spec)
	return kept


func _tem_spec(tem: Dictionary) -> Dictionary:
	var rows: Array = []
	for row in tem.get("rows", []):
		if not row is Dictionary:
			continue
		rows.append([
			_terrain(str(row.get("terrain", ""))),
			_mp(str(row.get("mp_mech", ""))),
			_mp(str(row.get("mp_leg", ""))),
		])
	return {
		"tab": "地形移动",
		"title": "地形移动效果表",
		"header": ["地形类型", "摩托化移动消耗", "徒步移动消耗"],
		"widths": [96.0, 84.0, 84.0],
		"rows": rows,
		"notes": [
			"P = 禁止通行：非空运单位除经渡口 / 道路 / 铁路外不得跨该格边（也不得跨该格边攻击）；空运单位不受此限。",
			"— = 无效果；ot = 依格内其他地形取价；1/2 = 半点；+n = 在该格消耗上再加 n 点。",
			"表列之外的地形对移动无影响；主要 / 次要道路的区分见 3.1h。",
		],
	}


func _tec_spec(tec: Dictionary, title: String, tab: String, label: String, era: String = "") -> Dictionary:
	var rows: Array = []
	for row in tec.get("rows", []):
		if not row is Dictionary:
			continue
		rows.append([
			_terrain(str(row.get("terrain", ""))),
			_flag(str(row.get("defender_terrain", ""))),
			_flag(str(row.get("no_retreat", ""))),
			_flag(str(row.get("airstrike_success", ""))),
		])
	return {
		"tab": tab,
		"title": title,
		"era": era,
		"header": ["地形类型", "防御方地形", "不退地形", "空袭成功值"],
		"widths": [86.0, 88.0, 46.0, 52.0],
		"rows": rows,
		"notes": [
			"是 = 防御方享地形修正（战斗向守方移一列）；不退 = 不退地形（该格不掷撤退骰）；空袭成功值 = 7.3 空袭判定所需掷骰值。",
			"[1] 格边地形：仅当全部攻方单位都跨该格边（或其他格边地形）攻击时才作为地形生效。[2] 只有该格边可由道路或铁路通过时才允许跨该特征攻击。",
			"— = 无效果；表列之外的地形对空袭、战斗、撤退均无效果。（" + label + "）",
		],
	}


func _crt45_spec(crt: Dictionary) -> Dictionary:
	var cols: Array = crt.get("columns", [])
	var header: Array = ["骰点"]
	var widths: Array = [26.0]
	for i in cols.size():
		if i == 0:
			continue
		header.append(_odds(str(cols[i])))
		widths.append(50.0)
	var rows: Array = []
	for row in crt.get("rows", []):
		if not row is Dictionary:
			continue
		var cells: Array = [_whole(row.get("die", ""))]
		for i in cols.size():
			if i == 0:
				continue
			cells.append(_crt45_result(str(row.get(str(cols[i]), ""))))
		rows.append(cells)
	return {
		"tab": "战斗结果 1945",
		"title": "1945 战斗结果表",
		"era": "early",
		"header": header,
		"widths": widths,
		"rows": rows,
		"notes": [
			"两骰求和查行、按比值查列；守方有地形时向守方一侧移一列。",
			"攻 n = 攻方受 n 步损失；守 n = 守方受 n 步损失；退 = 守方撤退 3 格（不退地形时忽略该“退”）；无效果 = ne。",
			"DRM 只用一个，且两列同时生效；低于表列允许比值时按 SCS 7.4 记 A1。",
		],
	}


func _crt62_spec(crt: Dictionary) -> Dictionary:
	var rows: Array = []
	for row in crt.get("rows", []):
		if not row is Dictionary:
			continue
		rows.append([
			_odds(str(row.get("odds", ""))),
			_dash(str(row.get("attacker_loss", ""))),
			_dash(str(row.get("defender_loss", ""))),
			_dash(str(row.get("retreat_none", ""))),
			_dash(str(row.get("retreat_1hex", ""))),
			_dash(str(row.get("retreat_2hex", ""))),
			_dash(str(row.get("retreat_3hex", ""))),
		])
	return {
		"tab": "战斗结果 62–89",
		"title": "1962–1989 战斗结果表",
		"era": "late",
		"header": ["比值", "攻方损失骰", "守方损失骰", "不退", "退 1 格", "退 2 格", "退 3 格"],
		"widths": [46.0, 58.0, 58.0, 32.0, 38.0, 38.0, 38.0],
		"rows": rows,
		"notes": [
			"守方有地形时整行下移一行（有格 / 有格边 / 兼有都只挪一行）。",
			"先行掷攻方每堆一次损失骰（只损堆顶层），再对守方堆内每个单位各掷一次损失骰，最后用同一行掷一次撤退骰。",
			"(1-3) 表示：损失骰掷出 1 则重掷一次，重掷落在 1-3 才算损失。",
			"目标格为不退地形时不掷撤退骰；守方被消灭时可直接推进进其原格。",
		],
	}


func _nuclear_spec(nuclear: Dictionary) -> Dictionary:
	var rows: Array = []
	for row in nuclear.get("rows", []):
		if not row is Dictionary:
			continue
		rows.append([
			str(row.get("one_die", "")),
			_step(str(row.get("strike", ""))),
			_step(str(row.get("entry", ""))),
		])
	return {
		"tab": "核武",
		"title": "核武表",
		"header": ["骰点", "打击", "入格"],
		"widths": [34.0, 54.0, 54.0],
		"rows": rows,
		"notes": [
			"打击 = 对目标格掷骰；入格 = 单位进入核标记格时掷骰（不看标记归属，7.5d）。",
			"损一步 = 该单位受 1 步损失；消灭 = 该单位被消灭；— = 无效果。",
			"核标记一旦放置永不移除；每枚标记只允许一次同类型打击（7.5a / 7.5b）。",
		],
	}


func _chemical_spec(chemical: Dictionary) -> Dictionary:
	var rows: Array = []
	for row in chemical.get("rows", []):
		if not row is Dictionary:
			continue
		rows.append([
			str(row.get("one_die", "")),
			_step(str(row.get("strike", ""))),
			_step(str(row.get("entry_nato", ""))),
			_step(str(row.get("entry_wp", ""))),
		])
	return {
		"tab": "化武",
		"title": "化学武器表",
		"header": ["骰点", "打击", "北约单位入格", "华约单位入格"],
		"widths": [34.0, 50.0, 66.0, 66.0],
		"rows": rows,
		"notes": [
			"打击 1-3 无损失 / 4-6 损一步；北约单位入格 1-4 无损失 / 5-6 损一步；华约单位入格 1-5 无损失 / 6 损一步（7.5c）。",
			"化武不参与 8.3 胜利归属判定（8.3b）。",
		],
	}


# ---------------------------------------------------------------- 单元格中文
func _terrain(raw: String) -> String:
	var s := raw.strip_edges()
	if s.begins_with("Ferry (hex "):
		var inner := s.substr(11).strip_edges()
		if inner.ends_with(")"):
			inner = inner.substr(0, inner.length() - 1)
		return "渡口（%s 格）" % inner
	return TerrainNames.zh(s)


func _flag(raw: String) -> String:
	var s := raw.strip_edges()
	if s == "":
		return "—"
	var base := s
	var tail := ""
	var at := s.find("[")
	if at >= 0:
		base = s.substr(0, at).strip_edges()
		tail = s.substr(at)
	match base:
		"-":
			return "—"
		"Yes":
			return "是" + tail
		"No":
			return "否" + tail
		"Attack Not Allowed Across":
			return "禁止跨此格边攻击" + tail
		"Attack Not Allowed":
			return "禁止攻击" + tail
	return base + tail


func _mp(raw: String) -> String:
	var s := raw.strip_edges()
	if s == "":
		return "—"
	var base := s
	var tail := ""
	var at := s.find("[")
	if at >= 0:
		base = s.substr(0, at).strip_edges()
		tail = s.substr(at)
	match base:
		"-":
			return "—" + tail
		"P":
			return "禁止通行" + tail
		"ot":
			return "依格内其他地形" + tail
	return s


func _dash(raw: String) -> String:
	var s := raw.strip_edges()
	return "—" if s == "-" or s == "" else s


func _step(raw: String) -> String:
	var s := raw.strip_edges()
	match s:
		"":
			return "—"
		"-":
			return "—"
		"Step":
			return "损一步"
		"Elim":
			return "消灭"
	return s


func _odds(raw: String) -> String:
	var s := raw.strip_edges()
	if s.ends_with(" or more"):
		return s.substr(0, s.length() - 8).strip_edges() + " 及以上"
	if s.ends_with(" or less"):
		return s.substr(0, s.length() - 7).strip_edges() + " 及以下"
	if s.find("(Shift Only)") >= 0:
		return s.replace("(Shift Only)", "（仅左移）").replace(" （", "（").strip_edges()
	return s


## JSON 数字在 Godot 里落地是 float，整数要按整数印（骰点 5，不是 5.0）。
func _whole(value) -> String:
	if value is int:
		return str(value)
	if value is float:
		var f := float(value)
		if is_equal_approx(f, roundf(f)):
			return str(int(roundf(f)))
		return str(f)
	return str(value)


func _crt45_result(raw: String) -> String:
	var s := raw.strip_edges()
	if s == "" or s == "-":
		return "—"
	if s == "ne":
		return "无效果"
	var parts: PackedStringArray = PackedStringArray()
	var i := 0
	while i < s.length():
		var ch := s[i]
		if ch == "A" or ch == "D":
			var num := ""
			var j := i + 1
			while j < s.length() and s[j].is_valid_int():
				num += s[j]
				j += 1
			parts.append(("攻" if ch == "A" else "守") + num)
			i = j
		elif ch == "r":
			parts.append("退")
			i += 1
		else:
			i += 1
	return "·".join(parts) if parts.size() > 0 else s




