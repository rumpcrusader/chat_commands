extends Control
## Chat Commands overlay: the autocomplete suggestion list and the command output panel shown above
## the desktop chat box (world/ui/chat_box.gd). Built as children of the chat's CanvasLayer.
## Suggestion rows never take keyboard focus; the chat LineEdit keeps it. Panels join the
## caption_clearance group while visible so speech captions sit above them.

signal accepted(value: String)
signal selection_changed(index: int)

const THEME := preload("res://world/ui/readable_text_theme.gd")
const CLEARANCE := "caption_clearance"
const BASE_WIDTH := 660.0
const STACK_BOTTOM := -150.0
const MAX_VISIBLE_ROWS := 7
const ROW_HEIGHT := 32.0
const FONT_SIZE := 18
const COMMAND_COLOR := Color(0.96, 0.97, 0.98)
const ARGUMENT_COLOR := Color(0.96, 0.97, 0.98, 0.7)
const HINT_FONT_SIZE := 14
const HINT_COLOR := Color(0.72, 0.78, 0.86)
const HINT_GAP := 12.0
const OUTPUT_HEIGHT := 140.0
const OUTPUT_CAP := 12000
const OUTPUT_KEEP := 8000
const OUTPUT_COLOR := Color(0.96, 0.97, 0.98, 0.7)
const OUTPUT_ERROR_COLOR := Color(1.0, 0.35, 0.35, 0.7)
const OUTPUT_WHEEL_LINES := 3.0
const OUTPUT_LINE_HEIGHT := 26.0
const CONTENT_MARGIN := 8.0
const ROW_PADDING := 16.0
const SCROLLBAR_ROOM := 24.0

var _stack: VBoxContainer
var _output_panel: PanelContainer
var _output: RichTextLabel
var _suggestion_panel: PanelContainer
var _scroll: ScrollContainer
var _list: VBoxContainer
var _row_normal: StyleBoxFlat
var _row_selected: StyleBoxFlat
var _rows: Array = []
var _row_nodes: Array[Control] = []
var _selected: int = -1
var _scroll_queued: bool = false
var _output_entries: Array = []   # {"text": String, "error": bool}


func _init() -> void:
	name = "ChatCommandsOverlay"
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = THEME.make()
	_build_row_styles()
	_build_stack()
	_build_output_panel()
	_build_suggestion_panel()


func _build_stack() -> void:
	_stack = VBoxContainer.new()
	_stack.name = "Stack"
	_stack.anchor_left = 0.5
	_stack.anchor_right = 0.5
	_stack.anchor_top = 1.0
	_stack.anchor_bottom = 1.0
	_stack.offset_left = 0.0
	_stack.offset_right = 0.0
	_stack.offset_top = STACK_BOTTOM
	_stack.offset_bottom = STACK_BOTTOM
	_stack.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_stack.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_stack.add_theme_constant_override("separation", 0)
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack.focus_mode = Control.FOCUS_NONE
	add_child(_stack)


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.1, 0.88)
	style.set_corner_radius_all(8)
	style.content_margin_left = CONTENT_MARGIN
	style.content_margin_right = CONTENT_MARGIN
	style.content_margin_top = CONTENT_MARGIN
	style.content_margin_bottom = CONTENT_MARGIN
	return style


func _build_output_panel() -> void:
	_output_panel = PanelContainer.new()
	_output_panel.name = "CommandOutput"
	_output_panel.add_theme_stylebox_override("panel", _panel_style())
	_output_panel.custom_minimum_size = Vector2(BASE_WIDTH, 0.0)
	_output_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_output_panel.focus_mode = Control.FOCUS_NONE
	_output_panel.gui_input.connect(_on_output_gui_input.bind(_output_panel))
	_output_panel.visible = false
	_stack.add_child(_output_panel)
	_output = RichTextLabel.new()
	_output.name = "Text"
	_output.bbcode_enabled = false
	_output.scroll_following = false
	_output.scroll_active = true
	_output.focus_mode = Control.FOCUS_NONE
	_output.mouse_filter = Control.MOUSE_FILTER_STOP
	_output.custom_minimum_size = Vector2(0.0, OUTPUT_HEIGHT)
	_output.add_theme_font_size_override("normal_font_size", FONT_SIZE)
	_output.add_theme_color_override("default_color", OUTPUT_COLOR)
	_output.gui_input.connect(_on_output_gui_input.bind(_output))
	_output_panel.add_child(_output)
	var bar := _output.get_v_scroll_bar()
	if bar != null:
		bar.focus_mode = Control.FOCUS_NONE


func _build_suggestion_panel() -> void:
	_suggestion_panel = PanelContainer.new()
	_suggestion_panel.name = "CommandSuggestions"
	_suggestion_panel.add_theme_stylebox_override("panel", _panel_style())
	_suggestion_panel.custom_minimum_size = Vector2(BASE_WIDTH, 0.0)
	_suggestion_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_suggestion_panel.focus_mode = Control.FOCUS_NONE
	_suggestion_panel.visible = false
	_suggestion_panel.gui_input.connect(_on_panel_gui_input)
	_stack.add_child(_suggestion_panel)
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.focus_mode = Control.FOCUS_NONE
	_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_suggestion_panel.add_child(_scroll)
	var bar := _scroll.get_v_scroll_bar()
	if bar != null:
		bar.focus_mode = Control.FOCUS_NONE
	_list = VBoxContainer.new()
	_list.name = "Rows"
	_list.add_theme_constant_override("separation", 0)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.focus_mode = Control.FOCUS_NONE
	_scroll.add_child(_list)


func _build_row_styles() -> void:
	_row_normal = StyleBoxFlat.new()
	_row_normal.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	_row_normal.set_corner_radius_all(6)
	_row_normal.content_margin_left = 8.0
	_row_normal.content_margin_right = 8.0
	_row_normal.content_margin_top = 0.0
	_row_normal.content_margin_bottom = 0.0
	_row_selected = StyleBoxFlat.new()
	_row_selected.bg_color = Color(0.24, 0.36, 0.52, 0.95)
	_row_selected.set_corner_radius_all(6)
	_row_selected.border_width_left = 3
	_row_selected.border_color = Color(0.62, 0.78, 0.96, 0.95)
	_row_selected.content_margin_left = 8.0
	_row_selected.content_margin_right = 8.0
	_row_selected.content_margin_top = 0.0
	_row_selected.content_margin_bottom = 0.0


func _notification(what: int) -> void:
	if (
		what == NOTIFICATION_RESIZED
		and is_instance_valid(_suggestion_panel)
		and is_instance_valid(_output_panel)
	):
		_update_layout()


# ------------------------------------------------------------------ suggestions

## Replace the suggestion rows. Rows are {"text", "value", "kind"} dictionaries; selection
## clears (no row highlighted) and the list scrolls back to the top.
func set_suggestions(rows: Array) -> void:
	if rows.is_empty():
		hide_suggestions()
		return
	_rows = rows.duplicate()
	_selected = -1
	_rebuild_rows()
	_update_layout()
	_update_rows_height()
	_set_panel_shown(_suggestion_panel, true)
	_scroll.scroll_vertical = 0
	_restyle_all()


func hide_suggestions() -> void:
	_rows.clear()
	_selected = -1
	_clear_rows()
	_set_panel_shown(_suggestion_panel, false)


func suggestions_visible() -> bool:
	return is_instance_valid(_suggestion_panel) and _suggestion_panel.visible and not _rows.is_empty()


func has_suggestions() -> bool:
	return not _rows.is_empty()


func selected_index() -> int:
	return _selected


func move_selection(delta: int) -> void:
	if _rows.is_empty() or delta == 0:
		return
	var count := _rows.size()
	var old := _selected
	var next := 0
	if _selected < 0 or _selected >= count:
		next = 0 if delta > 0 else count - 1
	else:
		next = posmod(_selected + delta, count)
	if next == _selected:
		return
	_selected = next
	_restyle_row(old)
	_restyle_row(_selected)
	_ensure_selected_visible()
	selection_changed.emit(_selected)


## The highlighted row's replacement chat-field text, or "" when nothing is highlighted.
func accept_selected() -> String:
	if _selected < 0 or _selected >= _rows.size():
		return ""
	var row: Dictionary = _rows[_selected]
	return str(row.get("value", ""))


## Tab completion value: the highlighted row, or the first row when nothing is highlighted.
func accept_tab_value() -> String:
	var value := accept_selected()
	if not value.is_empty():
		return value
	if _rows.is_empty():
		return ""
	return str((_rows[0] as Dictionary).get("value", ""))


## The highlighted row's kind ("command", "argument", or "" when nothing is highlighted).
func selected_kind() -> String:
	if _selected < 0 or _selected >= _rows.size():
		return ""
	var row: Dictionary = _rows[_selected]
	return str(row.get("kind", ""))


## Scroll the suggestions by a number of wheel steps (negative is up).
func scroll_suggestions(steps: int) -> void:
	if not is_instance_valid(_scroll) or not _suggestion_panel.visible:
		return
	_scroll.scroll_vertical += steps * int(ROW_HEIGHT * 3.0)


## Global screen rect of the suggestion panel while it is visible.
func suggestions_global_rect() -> Rect2:
	if is_instance_valid(_suggestion_panel) and _suggestion_panel.visible:
		return _suggestion_panel.get_global_rect()
	return Rect2()


func _rebuild_rows() -> void:
	_clear_rows()
	for i in _rows.size():
		var data: Dictionary = _rows[i]
		var row := PanelContainer.new()
		row.name = "Row%d" % i
		row.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.focus_mode = Control.FOCUS_NONE
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", int(HINT_GAP))
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.focus_mode = Control.FOCUS_NONE
		row.add_child(line)
		var content := HBoxContainer.new()
		content.add_theme_constant_override("separation", 0)
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.focus_mode = Control.FOCUS_NONE
		content.clip_contents = true
		line.add_child(content)
		var text := str(data.get("text", ""))
		if str(data.get("kind", "")) == "command":
			var split := _first_space(text)
			if split < 0:
				content.add_child(_make_row_label(text, COMMAND_COLOR, true, false))
			else:
				content.add_child(
					_make_row_label(text.substr(0, split), COMMAND_COLOR, false, false)
				)
				content.add_child(
					_make_row_label(text.substr(split), ARGUMENT_COLOR, true, true)
				)
		else:
			content.add_child(_make_row_label(text, ARGUMENT_COLOR, true, true))
		var hint_text := str(data.get("hint", ""))
		if not hint_text.is_empty():
			var hint := Label.new()
			hint.text = hint_text
			hint.add_theme_font_size_override("font_size", HINT_FONT_SIZE)
			var hint_color: Variant = data.get("hint_color")
			hint.add_theme_color_override(
				"font_color", hint_color if hint_color is Color else HINT_COLOR
			)
			hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			hint.size_flags_horizontal = Control.SIZE_SHRINK_END
			hint.size_flags_vertical = Control.SIZE_EXPAND_FILL
			hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hint.focus_mode = Control.FOCUS_NONE
			line.add_child(hint)
		row.gui_input.connect(_on_row_gui_input.bind(i, row))
		_list.add_child(row)
		_row_nodes.append(row)


func _first_space(text: String) -> int:
	for i in text.length():
		if text.unicode_at(i) == 32:
			return i
	return -1


func _make_row_label(text: String, color: Color, expand: bool, clip: bool) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", FONT_SIZE)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = clip
	label.text_overrun_behavior = (
		TextServer.OVERRUN_TRIM_ELLIPSIS if clip else TextServer.OVERRUN_NO_TRIMMING
	)
	if not clip:
		label.custom_minimum_size.x = THEME.REGULAR.get_string_size(
			text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE
		).x
	label.size_flags_horizontal = (
		Control.SIZE_EXPAND_FILL if expand else Control.SIZE_SHRINK_BEGIN
	)
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.focus_mode = Control.FOCUS_NONE
	return label


func _clear_rows() -> void:
	for node: Node in _list.get_children():
		_list.remove_child(node)
		node.queue_free()
	_row_nodes.clear()


func _restyle_all() -> void:
	for i in _row_nodes.size():
		_restyle_row(i)


func _restyle_row(index: int) -> void:
	if index < 0 or index >= _row_nodes.size():
		return
	var row := _row_nodes[index]
	row.add_theme_stylebox_override("panel", _row_selected if index == _selected else _row_normal)


func _update_rows_height() -> void:
	var visible_rows := mini(MAX_VISIBLE_ROWS, _rows.size())
	_scroll.custom_minimum_size = Vector2(0.0, ROW_HEIGHT * float(visible_rows))


func _update_layout() -> void:
	if not is_instance_valid(_suggestion_panel) or not is_instance_valid(_output_panel):
		return
	var view_width := 1600.0
	if is_inside_tree():
		view_width = get_viewport_rect().size.x
	var max_width := maxf(240.0, view_width - 16.0)
	var base_width := minf(BASE_WIDTH, max_width)
	_output_panel.custom_minimum_size = Vector2(base_width, 0.0)
	if _rows.is_empty():
		_suggestion_panel.custom_minimum_size = Vector2(base_width, 0.0)
		return
	var need := base_width
	var font: Font = THEME.REGULAR
	for row_data: Dictionary in _rows:
		var text := str(row_data.get("text", ""))
		var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var hint := str(row_data.get("hint", ""))
		var hint_width := 0.0
		if not hint.is_empty():
			hint_width = (
				font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, HINT_FONT_SIZE).x
				+ HINT_GAP
			)
		need = maxf(need, text_width + hint_width + ROW_PADDING + CONTENT_MARGIN * 2.0 + SCROLLBAR_ROOM)
	var width := clampf(ceilf(need), base_width, max_width)
	_suggestion_panel.custom_minimum_size = Vector2(width, 0.0)


func _ensure_selected_visible() -> void:
	if _selected < 0 or _selected >= _rows.size() or not is_instance_valid(_scroll):
		return
	var view_height := _scroll.size.y
	if view_height <= 0.0:
		view_height = _scroll.custom_minimum_size.y
	if view_height <= 0.0:
		return
	var top := float(_selected) * ROW_HEIGHT
	var bottom := top + ROW_HEIGHT
	var scroll := float(_scroll.scroll_vertical)
	if top < scroll:
		_scroll.scroll_vertical = int(top)
	elif bottom > scroll + view_height:
		_scroll.scroll_vertical = int(ceilf(bottom - view_height))


func _on_row_gui_input(event: InputEvent, index: int, row: Control) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse := event as InputEventMouseButton
	if not mouse.pressed:
		return
	if mouse.button_index == MOUSE_BUTTON_LEFT:
		row.accept_event()
		if index < 0 or index >= _rows.size():
			return
		_selected = index
		_restyle_all()
		selection_changed.emit(_selected)
		var data: Dictionary = _rows[index]
		accepted.emit(str(data.get("value", "")))
	elif mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
		scroll_suggestions(-1)
		row.accept_event()
	elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		scroll_suggestions(1)
		row.accept_event()


func _on_panel_gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse := event as InputEventMouseButton
	if not mouse.pressed:
		return
	if mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
		scroll_suggestions(-1)
		_suggestion_panel.accept_event()
	elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		scroll_suggestions(1)
		_suggestion_panel.accept_event()


# ------------------------------------------------------------------ output

## Append a reply, echo or error line to the retained output. Entries are stored as
## {"text": String, "error": bool} and rendered with push_color/add_text so literal square
## brackets stay intact. Hidden panels are shown; retained text is bounded the same way as the
## debug console (over 12000 chars keeps the last 8000) by trimming entries and re-rendering.
## Every append (a command run, hint or error) scrolls the output to the bottom after layout.
func append_output(text: String, is_error: bool = false) -> void:
	if text.is_empty() or not is_instance_valid(_output):
		return
	var entry_text := text + ("" if text.ends_with("\n") else "\n")
	_output_entries.append({"text": entry_text, "error": is_error})
	_trim_output_entries()
	_render_output()
	_update_layout()
	_show_output_panel()
	_queue_scroll_output_to_bottom()


func _trim_output_entries() -> void:
	var total := 0
	for entry: Variant in _output_entries:
		total += str((entry as Dictionary).get("text", "")).length()
	if total <= OUTPUT_CAP:
		return
	var kept: Array = []
	var remaining := OUTPUT_KEEP
	var index := _output_entries.size() - 1
	while index >= 0 and remaining > 0:
		var entry: Dictionary = _output_entries[index]
		var entry_text := str(entry.get("text", ""))
		if entry_text.length() <= remaining:
			kept.append(entry)
			remaining -= entry_text.length()
		else:
			kept.append({
				"text": entry_text.right(remaining),
				"error": bool(entry.get("error", false)),
			})
			remaining = 0
		index -= 1
	kept.reverse()
	_output_entries = kept


func _render_output() -> void:
	if not is_instance_valid(_output):
		return
	_output.clear()
	for entry: Variant in _output_entries:
		var data: Dictionary = entry
		var color := OUTPUT_ERROR_COLOR if bool(data.get("error", false)) else OUTPUT_COLOR
		_output.push_color(color)
		_output.add_text(str(data.get("text", "")))
		_output.pop()


## Show the output panel; schedules a bottom scroll when it transitions from hidden to visible.
func _show_output_panel() -> bool:
	if not is_instance_valid(_output_panel):
		return false
	var was_visible: bool = _output_panel.visible
	_set_panel_shown(_output_panel, true)
	if was_visible:
		return false
	_queue_scroll_output_to_bottom()
	return true


## Coalesce bottom-scroll requests until the next frame so layout has updated first.
func _queue_scroll_output_to_bottom() -> void:
	if _scroll_queued:
		return
	_scroll_queued = true
	_scroll_output_to_bottom.call_deferred()


func _scroll_output_to_bottom() -> void:
	await get_tree().process_frame
	_scroll_queued = false
	if (
		not is_instance_valid(self)
		or not is_inside_tree()
		or not is_instance_valid(_output)
		or not is_instance_valid(_output_panel)
		or not _output_panel.visible
	):
		return
	if _output.get_line_count() > 0:
		_output.scroll_to_line(_output.get_line_count() - 1)
	var bar := _output.get_v_scroll_bar()
	if bar != null:
		bar.value = maxf(bar.min_value, bar.max_value - bar.page)


func _on_output_gui_input(event: InputEvent, target: Control) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse := event as InputEventMouseButton
	if not mouse.pressed:
		return
	if mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
		_scroll_output(-1)
		_keep_chat_focus()
		if is_instance_valid(target):
			target.accept_event()
	elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_scroll_output(1)
		_keep_chat_focus()
		if is_instance_valid(target):
			target.accept_event()
	else:
		_keep_chat_focus()


func _scroll_output(direction: int) -> void:
	if direction == 0 or not is_instance_valid(_output):
		return
	var bar := _output.get_v_scroll_bar()
	if bar == null:
		return
	var limit := maxf(bar.min_value, bar.max_value - bar.page)
	var step := OUTPUT_WHEEL_LINES * OUTPUT_LINE_HEIGHT
	bar.value = clampf(bar.value + step * float(direction), bar.min_value, limit)


func _keep_chat_focus() -> void:
	_restore_chat_focus.call_deferred()


func _restore_chat_focus() -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var chat := get_parent()
	if not is_instance_valid(chat) or chat.get("visible") != true:
		return
	var field_value: Variant = chat.get("field")
	if not field_value is LineEdit:
		return
	var field := field_value as LineEdit
	if (
		not is_instance_valid(field)
		or not field.is_inside_tree()
		or not field.is_visible_in_tree()
	):
		return
	field.grab_focus()


func clear_output() -> void:
	_output_entries.clear()
	if is_instance_valid(_output):
		_output.clear()
	_set_panel_shown(_output_panel, false)


## Fresh chat session: hide suggestions and empty/hide the output panel.
func reset_session() -> void:
	hide_suggestions()
	clear_output()


func _set_panel_shown(panel: Control, shown: bool) -> void:
	if not is_instance_valid(panel):
		return
	panel.visible = shown
	if shown:
		if not panel.is_in_group(CLEARANCE):
			panel.add_to_group(CLEARANCE)
	elif panel.is_in_group(CLEARANCE):
		panel.remove_from_group(CLEARANCE)


func teardown() -> void:
	hide_suggestions()
	clear_output()
	queue_free()
