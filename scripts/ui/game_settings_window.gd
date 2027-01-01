extends Control

## 局内「设置」窗：右上角 ≡ 菜单 → 设置。改完即时生效，不用为了改设置退出对局。
## 与主菜单「设置」页共用 AppSettings（同一份 settings.cfg），两边改的是同一处。
## 非模态：窗只占右上角一小块、不做背景变暗，盘面照旧能看能点（一边调填色一边看效果）；
## 窗只由玩家主动关闭（关闭 / 完成 / Esc），点窗外的地图不关也不挡。

signal closed
## 任何一项改完都发一次，让盘面按新设置重画（填色档位改了要立刻看到差别）。
signal changed

## 音量改了要当场套到正在播的那只 BgmPlayer 上（和主菜单一样走 preload，不靠全局类缓存）。
const BgmPlayerScript = preload("res://scripts/ui/bgm_player.gd")

const C_TEXT := Color(0.93, 0.96, 1.0)
const C_MUTED := Color(0.66, 0.75, 0.87)
const C_AMBER := Color(0.52, 0.86, 1.0)
const C_LINE := Color(0.255, 0.395, 0.545)
const C_SEG_ON := Color(0.075, 0.19, 0.32, 1.0)
const C_SEG_OFF := Color(0.045, 0.055, 0.135, 1.0)

const ROW_TITLES := ["全屏", "界面缩放", "音乐音量", "盘面填色", "参谋（测试中）"]

var _built := false
var _card: PanelContainer
var _close_button: Button
var _full_btn: Button
var _scale_buttons := {}
var _fill_buttons := {}
var _staff_btn: Button
var _vol_slider: HSlider
var _vol_label: Label
var _reset_btn: Button
var _done_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 132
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
	root.add_theme_constant_override("separation", 3)
	margin.add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	root.add_child(head)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(title_box)

	var title := Label.new()
	title.text = "设置"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", C_AMBER)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "局内即时生效 · 自动保存"
	subtitle.add_theme_font_size_override("font_size", 7.5)
	subtitle.add_theme_color_override("font_color", C_MUTED)
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(subtitle)

	_close_button = Button.new()
	_close_button.text = "关闭"
	_close_button.name = "SettingsClose"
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

	# 全屏：开关一枚，按下即切。
	var full_row := _row(root, "全屏")
	_full_btn = _seg("关", 52)
	_full_btn.name = "SettingsFullscreen"
	_full_btn.pressed.connect(func() -> void:
		AppSettings.set_fullscreen(not AppSettings.fullscreen)
		AppSettings.apply(get_window())
		_sync())
	full_row.add_child(_full_btn)

	# 界面缩放：盘面与菜单一起缩放，和主菜单那三档一致。
	var scale_row := _row(root, "界面缩放")
	for i in AppSettings.SCALES.size():
		var scale_value := float(AppSettings.SCALES[i])
		var seg := _seg("%d%%" % int(round(scale_value * 100.0)), 46)
		seg.name = "SettingsScale_%d" % int(round(scale_value * 100.0))
		seg.pressed.connect(func() -> void:
			AppSettings.set_ui_scale(scale_value)
			AppSettings.apply(get_window())
			_sync())
		_scale_buttons[scale_value] = seg
		scale_row.add_child(seg)

	# 音乐音量：进局后主菜单那份背景音乐照常在播（主菜单节点不销毁），所以改完必须当场
	# 套到那只播放器上；存的和主菜单设置页是同一份 AppSettings.bgm_volume。
	var vol_row := _row(root, "音乐音量")
	_vol_label = Label.new()
	_vol_label.add_theme_font_size_override("font_size", 9)
	_vol_label.add_theme_color_override("font_color", C_TEXT)
	_vol_label.custom_minimum_size = Vector2(34, 0)
	_vol_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_vol_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vol_row.add_child(_vol_label)

	_vol_slider = HSlider.new()
	_vol_slider.name = "SettingsVolume"
	_vol_slider.min_value = 0.0
	_vol_slider.max_value = 100.0
	_vol_slider.step = 5.0
	_vol_slider.value = float(AppSettings.bgm_volume)
	_vol_slider.custom_minimum_size = Vector2(132, 18)
	_vol_slider.focus_mode = Control.FOCUS_NONE
	_vol_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.035, 0.045, 0.1, 1.0)
	track.border_width_left = 1
	track.border_width_right = 1
	track.border_width_top = 1
	track.border_width_bottom = 1
	track.border_color = C_LINE
	track.set_corner_radius_all(5)
	track.content_margin_top = 6.0
	track.content_margin_bottom = 6.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = C_AMBER
	fill.set_corner_radius_all(5)
	fill.content_margin_top = 6.0
	fill.content_margin_bottom = 6.0
	_vol_slider.add_theme_stylebox_override("slider", track)
	_vol_slider.add_theme_stylebox_override("grabber_area", fill)
	_vol_slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	_vol_slider.value_changed.connect(func(v: float) -> void:
		AppSettings.set_bgm_volume(v)
		_vol_label.text = "%d%%" % int(AppSettings.bgm_volume)
		BgmPlayerScript.volume_refresh()
		changed.emit())
	vol_row.add_child(_vol_slider)

	# 盘面填色：可移动范围 / 增援格 / 撤离格 / 撤退·推进落点共用这一档。
	var fill_row := _row(root, "盘面填色")
	for i in AppSettings.FILL_STYLES.size():
		var style_key := str(AppSettings.FILL_STYLES[i])
		var seg := _seg(str(AppSettings.FILL_STYLE_LABELS.get(style_key, style_key)), 48)
		seg.name = "SettingsFill_" + style_key
		seg.pressed.connect(func() -> void:
			AppSettings.set_fill_style(style_key)
			_sync())
		_fill_buttons[style_key] = seg
		fill_row.add_child(seg)

	# 参谋：功能还在测试中，默认关闭。开着才有右下角参谋立绘（军情 / 拟案 / 托管），
	# 关着时对局里连入口都不出现；在这一局里改完当场生效，不用退出去重开。
	var staff_row := _row(root, "参谋（测试中）", 96)
	_staff_btn = _seg("关", 52)
	_staff_btn.name = "SettingsStaff"
	_staff_btn.tooltip_text = "测试中 · 默认关闭；开启后右下角出现参谋立绘与托管入口，本局即时生效"
	_staff_btn.pressed.connect(func() -> void:
		AppSettings.set_staff_enabled(not AppSettings.staff_enabled)
		_sync())
	staff_row.add_child(_staff_btn)

	var tail := HBoxContainer.new()
	tail.add_theme_constant_override("separation", 6)
	tail.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(tail)

	_reset_btn = _seg("恢复默认", 82)
	_reset_btn.name = "SettingsReset"
	_reset_btn.pressed.connect(func() -> void:
		AppSettings.reset()
		AppSettings.apply(get_window())
		_sync())
	tail.add_child(_reset_btn)

	_done_btn = _seg("完成", 52)
	_done_btn.name = "SettingsDone"
	_done_btn.pressed.connect(close)
	tail.add_child(_done_btn)

	_sync()


## 一行：左边固定宽的名字，右边控件靠右排。
func _row(parent: Node, title: String, label_width := 60.0) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_END
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 9.5)
	label.add_theme_color_override("font_color", C_TEXT)
	label.custom_minimum_size = Vector2(label_width, 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	parent.add_child(row)
	return row


func _seg(text_value: String, width: float) -> Button:
	var b := Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(width, 20)
	b.add_theme_font_size_override("font_size", 8.5)
	b.add_theme_color_override("font_color", C_TEXT)
	return b


## 选中态用实心块 + 亮边，未选中用暗底细边，和盘面其它开关一个形制。
func _paint_seg(b: Button, on: bool) -> void:
	if b == null:
		return
	var s := StyleBoxFlat.new()
	s.bg_color = C_SEG_ON if on else C_SEG_OFF
	s.border_width_left = 1
	s.border_width_right = 1
	s.border_width_top = 1
	s.border_width_bottom = 1
	s.border_color = C_AMBER if on else C_LINE
	s.set_corner_radius_all(5)
	s.content_margin_left = 4
	s.content_margin_right = 4
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	b.add_theme_stylebox_override("normal", s)
	b.add_theme_stylebox_override("hover", s)
	b.add_theme_stylebox_override("pressed", s)
	b.add_theme_color_override("font_color", C_TEXT if on else C_MUTED)


## 把窗上的显示对齐到 AppSettings 现值（改一项就整体刷一遍，省得各处记状态）。
func _sync() -> void:
	if _full_btn != null:
		_full_btn.text = "开" if AppSettings.fullscreen else "关"
		_paint_seg(_full_btn, AppSettings.fullscreen)
	for key in _scale_buttons:
		_paint_seg(_scale_buttons[key], absf(float(key) - AppSettings.ui_scale) < 0.01)
	for key in _fill_buttons:
		_paint_seg(_fill_buttons[key], str(key) == AppSettings.fill_style)
	if _staff_btn != null:
		_staff_btn.text = "开" if AppSettings.staff_enabled else "关"
		_paint_seg(_staff_btn, AppSettings.staff_enabled)
	if _vol_label != null:
		_vol_label.text = "%d%%" % int(AppSettings.bgm_volume)
	if _vol_slider != null:
		_vol_slider.set_value_no_signal(float(AppSettings.bgm_volume))
		# 开窗对齐 / 「恢复默认」后也把正在播的那只播放器刷成同一个音量。
		BgmPlayerScript.volume_refresh()
	changed.emit()
	# 改界面缩放会换掉整屏的逻辑尺寸，窗得跟着重新贴回右上角，不然会跑到屏外。
	if visible:
		_fit_card()


func open() -> void:
	if not _built:
		_build()
	_sync()
	visible = true
	_fit_card()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


# ---------------------------------------------------------------- layout
## 宽高都按内容收：它只是几行设置，不该占屏、也不该压暗盘面。
func _fit_card() -> void:
	if _card == null:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if not visible or _card == null:
		return
	var vp := get_viewport_rect().size
	if vp.x <= 1.0 or vp.y <= 1.0:
		vp = Vector2(1280, 900)
	var need := _card.get_combined_minimum_size()
	var w := minf(need.x, vp.x - 24.0)
	var h := minf(need.y, maxf(120.0, vp.y - 96.0))
	_card.size = Vector2(w, h)
	_card.position = Vector2(maxf(12.0, vp.x - w - 14.0), 52.0)


func card_size() -> Vector2:
	return _card.size if _card != null else Vector2.ZERO


func card_position() -> Vector2:
	return _card.position if _card != null else Vector2.ZERO


## 测试与目检入口：按名字取控件，别去翻节点树。
func fullscreen_button() -> Button:
	return _full_btn


func scale_button(value: float) -> Button:
	return _scale_buttons.get(value)


func fill_button(key: String) -> Button:
	return _fill_buttons.get(key)


func volume_slider() -> HSlider:
	return _vol_slider


func staff_button() -> Button:
	return _staff_btn


func reset_button() -> Button:
	return _reset_btn


func done_button() -> Button:
	return _done_btn


func row_titles() -> Array:
	return ROW_TITLES.duplicate()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
