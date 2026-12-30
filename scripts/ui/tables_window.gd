extends Control

## 「表格」窗：右上角设置菜单 → 表格。窗口顶部一行页签，一页 = 印刷表里的一张表。
## 表名与表头按规则书原表出中文，数值原样照数据（P / ot / 1/2 等缩写在表下注里解释）。
## 只看不用：本窗不参与任何规则判定，地形名与数值一律照 data/works/ic 的图表库。
## 只能由玩家主动关闭（关闭键 / Esc）：点暗色遮罩不关，免得看表时误触丢版面。

signal closed

const TerrainNames = preload("res://scripts/core/terrain_names.gd")

const C_TEXT := Color(0.93, 0.96, 1.0)
const C_MUTED := Color(0.66, 0.75, 0.87)
const C_AMBER := Color(0.52, 0.86, 1.0)
const C_LINE := Color(0.255, 0.395, 0.545)
const C_ROW := Color(0.09, 0.115, 0.205, 0.62)

const HEAD_SIZE := 9.5
const CELL_SIZE := 9.5

var _built := false
var _card: PanelContainer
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
var _fit_rev := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 130
	set_process_unhandled_input(true)
	visible = false
	_build()


func _build() -> void:
	if _built:
		return
	_built = true

	# 遮罩只挡输入，不做“点外面就关”：本窗要玩家自己关。
	var dim := ColorRect.new()
	dim.color = Color(0.028, 0.036, 0.082, 0.74)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_dim_input)
	add_child(dim)

	var card := PanelContainer.new()
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.5
	card.anchor_bottom = 0.5
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.048, 0.06, 0.125, 0.985)
	card_style.border_width_left = 1
	card_style.border_width_right = 1
	card_style.border_width_top = 1
	card_style.border_width_bottom = 1
	card_style.border_color = C_LINE
	card_style.set_corner_radius_all(8)
	card_style.shadow_color = Color(0.36, 0.93, 1.0, 0.35)
	card_style.shadow_size = 10
	card.add_theme_stylebox_override("panel", card_style)
	_card = card
	add_child(card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	card.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	margin.add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	root.add_child(head)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	head.add_child(title_box)

	_title_label = Label.new()
	_title_label.text = "表格"
	_title_label.add_theme_font_size_override("font_size", 14)
	_title_label.add_theme_color_override("font_color", C_AMBER)
	title_box.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.add_theme_font_size_override("font_size", 8.5)
	_subtitle_label.add_theme_color_override("font_color", C_MUTED)
	title_box.add_child(_subtitle_label)

	_close_button = Button.new()
	_close_button.text = "关闭"
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.flat = true
	_close_button.custom_minimum_size = Vector2(44, 24)
	_close_button.add_theme_font_size_override("font_size", 9)
	_close_button.add_theme_color_override("font_color", C_TEXT)
	_close_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_close_button.pressed.connect(close)
	head.add_child(_close_button)

	var rule := ColorRect.new()
	rule.color = C_LINE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(rule)

	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 2)
	root.add_child(_tabs)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(_scroll)

	_page_box = VBoxContainer.new()
	_page_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_box.add_theme_constant_override("separation", 3)
	_scroll.add_child(_page_box)

	_note_label = Label.new()
	_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note_label.add_theme_font_size_override("font_size", 8.5)
	_note_label.add_theme_color_override("font_color", C_MUTED)
	_note_label.add_theme_constant_override("line_spacing", 2)
	root.add_child(_note_label)


## charts 是图表库原文的字典（tem / tec45 / tec62 / crt45 / crt62 / nuclear / chemical / air_loss），
## 缺哪张就不开哪一页。era_name 只用来写副标题。
func open(charts: Dictionary, era_name: String = "") -> void:
	if not _built:
		_build()
	_specs = _specs_from(charts)
	if _specs.is_empty():
		return
	_subtitle_label.text = "印刷表格 · 中文"
	if era_name != "":
		_subtitle_label.text += " · " + era_name
	_rebuild_tabs()
	visible = true
	_show_page(0)
	_fit_card()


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
func _fit_card() -> void:
	if _card == null:
		return
	var vp := get_viewport_rect().size
	if vp.x <= 1.0 or vp.y <= 1.0:
		vp = Vector2(1280, 900)
	var w := minf(vp.x - 48.0, 872.0)
	_card.offset_left = -w * 0.5
	_card.offset_right = w * 0.5
	_fit_height()


## 页与页的行数差得远（地形移动 15 行、空中损失 3 行），高度按当前页内容收，
## 免得留一大片空板盖住盘面。
func _fit_height() -> void:
	if _card == null:
		return
	_fit_rev += 1
	var rev := _fit_rev
	await get_tree().process_frame
	await get_tree().process_frame
	if rev != _fit_rev or not visible or _card == null:
		return
	var vp := get_viewport_rect().size
	if vp.y <= 1.0:
		vp = Vector2(1280, 900)
	var tabs_h := _tabs.size.y if _tabs != null else 26.0
	var rows_h := _page_box.get_combined_minimum_size().y
	var note_h := 0.0
	if _note_label != null:
		note_h = _note_label.size.y
		if note_h <= 0.0:
			note_h = _note_label.get_combined_minimum_size().y
	var chrome := 20.0 + 34.0 + 1.0 + tabs_h + 18.0
	var target := clampf(chrome + rows_h + note_h + 12.0, 200.0, maxf(220.0, vp.y - 48.0))
	_card.offset_top = -target * 0.5
	_card.offset_bottom = target * 0.5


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
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 4
		style.content_margin_bottom = 4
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
	var notes: Array = spec.get("notes", [])
	_note_label.text = "\n".join(notes)
	if _scroll != null:
		_scroll.scroll_vertical = 0
	if visible:
		_fit_height()


func _make_row(cells: Array, widths: Array, is_head: bool, striped: bool = false) -> Control:
	var holder := PanelContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_head or striped:
		var bg := StyleBoxFlat.new()
		bg.bg_color = C_ROW if not is_head else Color(0.12, 0.16, 0.29, 0.92)
		bg.set_corner_radius_all(2)
		holder.add_theme_stylebox_override("panel", bg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(row)
	for i in cells.size():
		var w: float = float(widths[i]) if i < widths.size() else 96.0
		var label := Label.new()
		label.text = str(cells[i])
		label.custom_minimum_size = Vector2(w, 0)
		label.size_flags_horizontal = Control.SIZE_FILL
		label.add_theme_font_size_override("font_size", HEAD_SIZE if is_head else CELL_SIZE)
		label.add_theme_color_override("font_color", C_AMBER if is_head else C_TEXT)
		row.add_child(label)
	return holder


func _on_dim_input(_event: InputEvent) -> void:
	# 遮罩吃掉点击，但不当“关闭”用：本窗只由玩家按关闭键 / Esc 收。
	pass


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 表数据 → 页面
func _specs_from(charts: Dictionary) -> Array:
	var out: Array = []
	var tem: Dictionary = charts.get("tem", {})
	if not tem.is_empty():
		out.append(_tem_spec(tem))
	var tec45: Dictionary = charts.get("tec45", {})
	if not tec45.is_empty():
		out.append(_tec_spec(tec45, "地形战斗 · 1945", "地形战斗 1945", "1945 地形战斗效果表"))
	var tec62: Dictionary = charts.get("tec62", {})
	if not tec62.is_empty():
		out.append(_tec_spec(tec62, "地形战斗 · 1962–1989", "地形战斗 62–89", "1962–1989 地形战斗效果表"))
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
	var air_loss: Dictionary = charts.get("air_loss", {})
	if not air_loss.is_empty():
		out.append(_air_loss_spec(air_loss))
	return out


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
		"widths": [250.0, 170.0, 170.0],
		"rows": rows,
		"notes": [
			"P = 禁止通行：非空运单位除经渡口 / 道路 / 铁路外不得跨该格边（也不得跨该格边攻击）；空运单位不受此限。",
			"— = 无效果；ot = 依格内其他地形取价；1/2 = 半点；+n = 在该格消耗上再加 n 点。",
			"表列之外的地形对移动无影响；主要 / 次要道路的区分见 3.1h。",
		],
	}


func _tec_spec(tec: Dictionary, title: String, tab: String, label: String) -> Dictionary:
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
		"header": ["地形类型", "防御方地形", "不退地形", "空袭成功值"],
		"widths": [250.0, 210.0, 140.0, 140.0],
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
	var widths: Array = [70.0]
	for i in cols.size():
		if i == 0:
			continue
		header.append(_odds(str(cols[i])))
		widths.append(112.0)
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
		"header": ["比值", "攻方损失骰", "守方损失骰", "不退", "退 1 格", "退 2 格", "退 3 格"],
		"widths": [176.0, 128.0, 128.0, 96.0, 96.0, 96.0, 96.0],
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
		"widths": [160.0, 200.0, 200.0],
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
		"widths": [140.0, 150.0, 190.0, 190.0],
		"rows": rows,
		"notes": [
			"打击 1-3 无损失 / 4-6 损一步；北约单位入格 1-4 无损失 / 5-6 损一步；华约单位入格 1-5 无损失 / 6 损一步（7.5c）。",
			"化武不参与 8.3 胜利归属判定（8.3b）。",
		],
	}


func _air_loss_spec(air_loss: Dictionary) -> Dictionary:
	var rows: Array = []
	for row in air_loss.get("rows", []):
		if not row is Dictionary:
			continue
		rows.append([
			str(row.get("roll", "")),
			_air_loss_text(str(row.get("result", ""))),
		])
	return {
		"tab": "空中损失",
		"title": "空中潜在损失结算",
		"header": ["骰点", "结果"],
		"widths": [110.0, 600.0],
		"rows": rows,
		"notes": [
			"7.3e：空战中落到潜在损失的一方按本表结算；恢复（Recovery）的单位在若干回合后作为增援回到可用盒。",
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


func _air_loss_text(raw: String) -> String:
	var s := raw.strip_edges()
	if s.begins_with("Air Unit Destroyed"):
		return "空中单位被消灭"
	if s.begins_with("Recovery"):
		return "恢复：再掷一骰，该空中单位在若干回合后作为增援返回"
	if s.begins_with("No Effect"):
		return "无效果：放回可用盒"
	return s
