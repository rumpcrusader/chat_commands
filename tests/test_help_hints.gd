extends SceneTree
## Headless checks for builtin /help [command] and source hint colours.
##   godot --headless --xr-mode off --path ../.. --script \
##     res://mods/chat_commands/tests/test_help_hints.gd

const API := preload("res://mods/chat_commands/api.gd")
const COMMANDS := preload("res://mods/chat_commands/commands.gd")

const HELP_TEXT := (
	"weather <kind|next> — change the weather now\n"
	+ "locdebug [on|off|status] — location boxes\n"
	+ "help — console help\n"
)

var _failures := 0


class FakeConsole extends Node:
	func execute(text: String) -> String:
		return "console:" + text


func _initialize() -> void:
	run.call_deferred()


func _suggest(entries: Array, input: String, console: Node, pos: Vector3) -> Array:
	return COMMANDS.suggestions(entries, input, console, pos, true)


func _execute(entries: Array, line: String, console: Node, pos: Vector3) -> Variant:
	return await COMMANDS.execute(entries, line, console, pos, true)


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[chat-help] PASS ", text)
	else:
		_failures += 1
		print("[chat-help] FAIL ", text)


func _texts(rows: Array) -> Array:
	var out: Array = []
	for row: Variant in rows:
		out.append(str((row as Dictionary).get("text", "")))
	return out


func _row(rows: Array, prefix: String) -> Dictionary:
	for row: Variant in rows:
		if str((row as Dictionary).get("text", "")).begins_with(prefix):
			return row as Dictionary
	return {}


func _first_color(name: String) -> Variant:
	var console := FakeConsole.new()
	var entries: Array = COMMANDS.parse_help(HELP_TEXT, console)
	var rows: Array = _suggest(entries, "/" + name, console, Vector3.ZERO)
	console.free()
	return (rows[0] as Dictionary).get("hint_color") if rows.size() == 1 else null


func run() -> void:
	COMMANDS._clear_registered_for_tests()
	var console := FakeConsole.new()
	var entries: Array = COMMANDS.parse_help(HELP_TEXT, console)
	var pos := Vector3.ZERO

	var root_rows: Array = _suggest(entries, "/", console, pos)
	var help_row: Dictionary = _row(root_rows, "/help")
	_check(
		root_rows.size() == entries.size()
		and str(help_row.get("text", "")) == "/help [command]"
		and str(help_row.get("value", "")) == "/help "
		and str(help_row.get("hint", "")) == "builtin"
		and help_row.get("hint_color") == null,
		"builtin help row is listed first with builtin hint and no custom colour"
	)
	var arg_rows: Array = _suggest(entries, "/help ", console, pos)
	_check(
		_texts(arg_rows).has("help") and _texts(arg_rows).has("weather")
		and _texts(arg_rows).has("locdebug"),
		"/help argument suggestions offer combined command names"
	)
	var arg_prefix: Array = _suggest(entries, "/help we", console, pos)
	_check(
		_texts(arg_prefix) == ["weather"]
		and str((arg_prefix[0] as Dictionary).get("value", "")) == "/help weather ",
		"/help argument suggestions filter and complete"
	)

	var regular: String = await _execute(entries, "/help", console, pos)
	_check(
		regular.contains("help [command] —") and regular.contains("weather <kind|next> —"),
		"/help with no argument shows combined help"
	)
	var specific: String = await _execute(entries, "/help weather", console, pos)
	_check(
		specific.contains("/weather <kind|next>")
		and specific.contains("change the weather now"),
		"/help weather shows usage and help text"
	)
	var about_help: String = await _execute(entries, "help help", console, pos)
	_check(about_help.contains("/help [command]"), "/help help describes builtin help")
	var missing: String = await _execute(entries, "/help missing", console, pos)
	_check(missing.contains("No command named"), "/help unknown reports a clear message")
	var too_many: String = await _execute(entries, "/help a b", console, pos)
	_check(too_many == "Usage: /help [command]", "/help rejects more than one command name")

	var mod_help_calls: Array = []
	var mod_help_cb: Callable = func():
		mod_help_calls.append(1)
		return "mod help"
	var reserved: bool = API.register_command("test_mod", "HELP", mod_help_cb)
	_check(not reserved and not COMMANDS.is_registered("help"), "mods cannot override builtin help")
	var still_specific: String = await _execute(entries, "/help weather", console, pos)
	_check(
		still_specific.contains("/weather <kind|next>") and mod_help_calls.is_empty(),
		"builtin help still runs after a rejected override"
	)
	var still_row: Dictionary = _row(
		_suggest(entries, "/help", console, pos), "/help"
	)
	_check(str(still_row.get("hint", "")) == "builtin", "builtin help keeps its builtin hint")

	var color_cb: Callable = func(): return "colour"
	_check(
		API.register_command("test_mod", "htmlcolor", color_cb, [], "c", "#8fd3ff"),
		"HTML colour is accepted"
	)
	var html_row: Dictionary = _row(
		_suggest(entries, "/htmlcolor", console, pos), "/htmlcolor"
	)
	_check(html_row.get("hint_color") == Color.html("#8fd3ff"), "HTML colour applies to hint")
	_check(
		API.register_command("test_mod", "objcolor", color_cb, [], "c", Color(0.2, 0.3, 0.4)),
		"Color value is accepted"
	)
	var obj_row: Dictionary = _row(
		_suggest(entries, "/objcolor", console, pos), "/objcolor"
	)
	_check(obj_row.get("hint_color") == Color(0.2, 0.3, 0.4), "Color object applies to hint")
	_check(
		not API.register_command("test_mod", "badcolor", color_cb, [], "c", "#zzzzzz"),
		"invalid colour is rejected"
	)
	API.register_command("auto_mod", "autoa", color_cb)
	API.register_command("auto_mod", "autob", color_cb)
	var auto_a: Variant = _first_color("autoa")
	var auto_b: Variant = _first_color("autob")
	_check(
		auto_a is Color and auto_b is Color and auto_a == auto_b,
		"omitted colour generates a stable colour from mod id"
	)
	_check(
		_first_color("weather") == null and _first_color("help") == null,
		"legacy and builtin hints keep the default colour"
	)
	COMMANDS._clear_registered_for_tests()
	console.free()
	if _failures == 0:
		print("CHAT_HELP_PASS")
		quit(0)
	else:
		print("[chat-help] %d check(s) failed" % _failures)
		print("CHAT_HELP_FAIL")
		quit(1)
