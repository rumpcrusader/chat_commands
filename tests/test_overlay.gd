extends SceneTree
## Headless checks for overlay cyclic selection and colored output entry rendering.
##   godot --headless --xr-mode off --path ../.. --script \
##     res://mods/chat_commands/tests/test_overlay.gd

const OVERLAY := preload("res://mods/chat_commands/overlay.gd")

var _failures := 0
var _signals: Array = []


func _initialize() -> void:
	run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[chat-overlay] PASS ", text)
	else:
		_failures += 1
		print("[chat-overlay] FAIL ", text)


func _row(text: String) -> Dictionary:
	return {
		"text": text,
		"value": text + " ",
		"kind": "command",
		"hint": "",
		"hint_color": null,
	}


func _on_selection_changed(index: int) -> void:
	_signals.append(index)


func _entries(overlay: Control) -> Array:
	return overlay.get("_output_entries")


func _rendered(overlay: Control) -> String:
	var output: RichTextLabel = overlay.get("_output")
	return output.get_parsed_text()


func run() -> void:
	var overlay: Control = OVERLAY.new()
	root.add_child(overlay)
	overlay.connect("selection_changed", _on_selection_changed)
	overlay.set_suggestions([_row("/one"), _row("/two"), _row("/three")])
	_check(
		overlay.selected_index() == -1 and overlay.selected_kind() == ""
		and overlay.accept_selected() == "",
		"suggestions start with no highlighted row"
	)
	_check(
		overlay.accept_tab_value() == "/one ",
		"Tab fallback completes the first row when nothing is highlighted"
	)
	overlay.move_selection(1)
	_check(
		overlay.selected_index() == 0 and _signals == [0],
		"Down with no selection selects the first row and emits selection_changed"
	)
	_check(
		overlay.accept_tab_value() == "/one " and overlay.selected_kind() == "command",
		"Tab uses the highlighted row when one is selected"
	)
	overlay.move_selection(-1)
	_check(
		overlay.selected_index() == 2 and _signals == [0, 2],
		"Up from the first row wraps to the last row"
	)
	overlay.move_selection(1)
	_check(
		overlay.selected_index() == 0 and _signals == [0, 2, 0],
		"Down from the last row wraps to the first row"
	)
	overlay.move_selection(1)
	_check(
		overlay.selected_index() == 1 and overlay.accept_selected() == "/two ",
		"Down moves to the next row and accepts its value"
	)
	overlay.move_selection(-1)
	_check(
		overlay.selected_index() == 0 and _signals == [0, 2, 0, 1, 0],
		"cyclic Up/Down keeps styling and signals unchanged between bounds"
	)
	overlay.set_suggestions([_row("/one"), _row("/two"), _row("/three")])
	_check(
		overlay.selected_index() == -1 and _signals == [0, 2, 0, 1, 0],
		"refreshing suggestions clears the previous selection"
	)
	overlay.move_selection(-1)
	_check(
		overlay.selected_index() == 2 and _signals == [0, 2, 0, 1, 0, 2],
		"Up with no selection selects the last row"
	)
	overlay.set("_selected", -1)
	overlay.move_selection(1)
	_check(overlay.selected_index() == 0, "invalid negative selection selects the first row")
	overlay.set("_selected", 99)
	overlay.move_selection(-1)
	_check(overlay.selected_index() == 2, "invalid oversized selection selects the last row")
	_check(
		OVERLAY.OUTPUT_COLOR == Color(0.96, 0.97, 0.98, 0.7)
		and OVERLAY.OUTPUT_ERROR_COLOR == Color(1.0, 0.35, 0.35, 0.7),
		"output colors are 70% normal and 70% red error"
	)
	var output: RichTextLabel = overlay.get("_output")
	overlay.call("append_output", "/help [command]", false)
	overlay.call("append_output", "Usage: /show [show|set]", true)
	var entries: Array = _entries(overlay)
	var rendered := _rendered(overlay)
	_check(
		entries.size() == 2
		and not bool((entries[0] as Dictionary).get("error", true))
		and bool((entries[1] as Dictionary).get("error", false)),
		"append_output retains normal and error entries with their flags"
	)
	_check(
		rendered == "/help [command]\nUsage: /show [show|set]\n",
		"literal square brackets render through add_text without BBCode parsing"
	)
	_check(
		output.get_theme_color("default_color") == OVERLAY.OUTPUT_COLOR,
		"output RichTextLabel uses the 70% normal text color"
	)
	overlay.call("append_output", "a".repeat(9000), false)
	overlay.call("append_output", "b".repeat(4000), true)
	entries = _entries(overlay)
	rendered = _rendered(overlay)
	_check(
		entries.size() == 2
		and not bool((entries[0] as Dictionary).get("error", true))
		and str((entries[0] as Dictionary).get("text", "")).length() == 3999
		and bool((entries[1] as Dictionary).get("error", false))
		and str((entries[1] as Dictionary).get("text", "")).length() == 4001
		and rendered.length() == 8000
		and rendered.begins_with("aaa")
		and rendered.ends_with("bbbb\n"),
		"12000/8000 cap trims entries and preserves normal/error flags"
	)
	overlay.call("clear_output")
	_check(
		_entries(overlay).is_empty() and _rendered(overlay) == "",
		"clear_output clears retained entries and rendered text"
	)
	overlay.call("append_output", "c".repeat(13000), true)
	entries = _entries(overlay)
	rendered = _rendered(overlay)
	_check(
		entries.size() == 1
		and bool((entries[0] as Dictionary).get("error", false))
		and rendered.length() == 8000
		and rendered == "c".repeat(7999) + "\n",
		"cap partially trims a single oversized error entry and keeps its color flag"
	)
	overlay.call("reset_session")
	_check(_entries(overlay).is_empty(), "reset_session clears retained entries")
	await process_frame
	overlay.queue_free()
	await process_frame
	if _failures == 0:
		print("CHAT_OVERLAY_PASS")
		quit(0)
	else:
		print("[chat-overlay] %d check(s) failed" % _failures)
		print("CHAT_OVERLAY_FAIL")
		quit(1)
