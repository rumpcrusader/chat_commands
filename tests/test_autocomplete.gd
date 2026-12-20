extends SceneTree
## Headless checks for custom argument autocomplete handlers.
##   godot --headless --xr-mode off --path ../.. --script \
##     res://mods/chat_commands/tests/test_autocomplete.gd

const API := preload("res://mods/chat_commands/api.gd")
const COMMANDS := preload("res://mods/chat_commands/commands.gd")

var _failures := 0


class FakeConsole extends Node:
	func execute(text: String) -> String:
		return "console:" + text

	func resolve_pony(value: String) -> String:
		var key := value.to_lower()
		if key == "fluttershy" or key == "rarity":
			return key
		return ""

	func pony_ids() -> Array:
		return ["rarity", "fluttershy"]


class Recorder extends RefCounted:
	var calls: Array = []

	func first(raw) -> Array:
		calls.append([raw])
		return ["first-result"]

	func second(first_arg, raw) -> Array:
		calls.append([first_arg, raw])
		return ["2.5"]

	func third(first_arg, second_arg, raw) -> Array:
		calls.append([first_arg, second_arg, raw])
		return ["true"]

	func fourth(first_arg, second_arg, third_arg, raw) -> Array:
		calls.append([first_arg, second_arg, third_arg, raw])
		return ["1"]

	func nested(root_arg, number_arg, flag, raw) -> Array:
		calls.append([root_arg, number_arg, flag, raw])
		return ["done"]

	func subcommand(who, raw) -> Array:
		calls.append([who, raw])
		return ["custom"]

	func mixed(_raw) -> Array:
		return ["ok", "", "bad space", 5, "ok", &"named", null]

	func packed(_raw) -> PackedStringArray:
		return PackedStringArray(["one", "two"])

	func bad_string(_raw) -> String:
		return "not an array"

	func bad_dict(_raw) -> Dictionary:
		return {}


func _initialize() -> void:
	run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[chat-autocomplete] PASS ", text)
	else:
		_failures += 1
		print("[chat-autocomplete] FAIL ", text)


func _texts(rows: Array) -> Array:
	var out: Array = []
	for row: Variant in rows:
		out.append(str((row as Dictionary).get("text", "")))
	return out


func _suggest(input: String, console: Node) -> Array:
	return COMMANDS.suggestions([], input, console, Vector3.ZERO, true)


func run() -> void:
	COMMANDS._clear_registered_for_tests()
	var console := FakeConsole.new()
	var recorder := Recorder.new()
	var calls: Array = recorder.calls
	var ok_cb: Callable = func(): return "ok"

	# ------------------------------------------------------------------ validation
	var invalid_handlers: Array = [
		["string", "autocomplete"],
		["invalid callable", Callable()],
		["null", null],
		["array", ["not", "callable"]],
	]
	for row: Variant in invalid_handlers:
		var data: Array = row
		var accepted: bool = API.register_command("auto_mod", "bad_handler", ok_cb, [
			{"name": "word", "type": "string", "autocomplete": data[1]},
		])
		_check(not accepted, "rejects " + str(data[0]) + " autocomplete handler")
	var child_bad: bool = API.register_command("auto_mod", "bad_child_handler", ok_cb, [{
		"name": "mode",
		"type": "subcommand",
		"subcommands": {
			"go": {
				"callable": ok_cb,
				"args": [{"name": "word", "type": "string", "autocomplete": Callable()}],
			},
		},
	}])
	_check(not child_bad, "rejects invalid autocomplete handler on nested child argument")

	var all_types: Array = [
		{"name": "flag", "type": "boolean", "autocomplete": Callable(recorder, "first")},
		{"name": "amount", "type": "number", "autocomplete": Callable(recorder, "first")},
		{"name": "x", "type": "coordinate", "autocomplete": Callable(recorder, "first")},
		{"name": "word", "type": "string", "autocomplete": Callable(recorder, "first")},
		{"name": "who", "type": "pony_id", "autocomplete": Callable(recorder, "first")},
		{
			"name": "style",
			"type": "choice",
			"choices": ["calm"],
			"autocomplete": Callable(recorder, "first"),
		},
		{
			"name": "mode",
			"type": "subcommand",
			"default": "",
			"autocomplete": Callable(recorder, "first"),
			"subcommands": {"go": {"callable": ok_cb}},
		},
	]
	var types_ok: bool = API.register_command("auto_mod", "all_types", ok_cb, all_types)
	_check(types_ok, "accepts autocomplete handlers on every argument type and subcommands")
	var child_ok: bool = API.register_command("auto_mod", "child_handler", ok_cb, [{
		"name": "mode",
		"type": "subcommand",
		"subcommands": {
			"go": {
				"callable": ok_cb,
				"args": [{
					"name": "word",
					"type": "string",
					"autocomplete": Callable(recorder, "first"),
				}],
			},
		},
	}])
	_check(child_ok, "accepts autocomplete handler on a child argument")
	COMMANDS._clear_registered_for_tests()

	# ------------------------------------------------------------------ replacement and results
	API.register_command("auto_mod", "first_arg", ok_cb, [{
		"name": "word",
		"type": "string",
		"autocomplete": Callable(recorder, "first"),
	}])
	calls.clear()
	var rows: Array = _suggest("/first_arg ab", console)
	_check(
		calls == [["ab"]] and _texts(rows) == ["first-result"]
		and str((rows[0] as Dictionary).get("value", "")) == "/first_arg first-result "
		and str((rows[0] as Dictionary).get("kind", "")) == "argument",
		"first argument handler gets only raw input and replaces built-in candidates"
	)
	calls.clear()
	_suggest("/first_arg abc", console)
	_check(
		calls == [["abc"]],
		"handler is invoked again on the next keystroke with the updated raw input"
	)

	API.register_command("auto_mod", "mixed_arg", ok_cb, [{
		"name": "word",
		"type": "string",
		"autocomplete": Callable(recorder, "mixed"),
	}])
	_check(
		_texts(_suggest("/mixed_arg x", console)) == ["ok", "named"],
		"handler results drop blanks, whitespace, non-strings and exact duplicates"
	)
	API.register_command("auto_mod", "packed_arg", ok_cb, [{
		"name": "word",
		"type": "string",
		"autocomplete": Callable(recorder, "packed"),
	}])
	_check(
		_texts(_suggest("/packed_arg x", console)) == ["one", "two"],
		"handler may return a PackedStringArray"
	)
	for row: Array in [
		["string", "bad_string"],
		["dict", "bad_dict"],
	]:
		var method_name: String = str(row[1])
		API.register_command("auto_mod", "bad_" + str(row[0]), ok_cb, [{
			"name": "word",
			"type": "string",
			"autocomplete": Callable(recorder, method_name),
		}])
		_check(
			_suggest("/bad_" + str(row[0]) + " x", console).is_empty(),
			"invalid " + str(row[0]) + " handler result yields no suggestions"
		)
	API.register_command("auto_mod", "builtin_arg", ok_cb, [{
		"name": "style",
		"type": "choice",
		"choices": ["calm", "excited"],
	}])
	_check(
		_texts(_suggest("/builtin_arg c", console)) == ["calm"],
		"arguments without a handler keep built-in prefix-filtered completion"
	)
	API.register_command("auto_mod", "fuzzy_arg", ok_cb, [{
		"name": "word",
		"type": "string",
		"autocomplete": func(raw):
			return ["zebra", "zesty"] if raw == "z" else ["zzz"],
	}])
	_check(
		_texts(_suggest("/fuzzy_arg z", console)) == ["zebra", "zesty"],
		"handler controls matching, ordering and fuzzy results without prefix filtering"
	)

	# ------------------------------------------------------------------ positional values
	API.register_command("auto_mod", "positional", ok_cb, [
		{"name": "target", "type": "pony_id"},
		{"name": "amount", "type": "number", "autocomplete": Callable(recorder, "second")},
		{"name": "loud", "type": "boolean", "autocomplete": Callable(recorder, "third")},
		{"name": "x", "type": "coordinate", "autocomplete": Callable(recorder, "fourth")},
	])
	calls.clear()
	var amount_rows: Array = _suggest("/positional FLUTTERSHY 2", console)
	_check(
		calls == [["fluttershy", "2"]]
		and _texts(amount_rows) == ["2.5"]
		and str((amount_rows[0] as Dictionary).get("value", ""))
		== "/positional FLUTTERSHY 2.5 ",
		"second argument handler receives canonical first value then raw input"
	)
	calls.clear()
	_suggest("/positional fluttershy 2.5 ", console)
	_check(
		calls == [["fluttershy", 2.5, ""]]
		and typeof((calls[0] as Array)[1]) == TYPE_FLOAT,
		"third argument handler receives parsed value types and empty raw input"
	)
	calls.clear()
	_suggest("/positional fluttershy 2.5 TRUE tr", console)
	var fourth_call: Array = calls[0] if calls.size() == 1 else []
	_check(
		fourth_call.size() == 4 and fourth_call[0] == "fluttershy"
		and typeof(fourth_call[1]) == TYPE_FLOAT and is_equal_approx(fourth_call[1], 2.5)
		and typeof(fourth_call[2]) == TYPE_BOOL and fourth_call[2] == true
		and fourth_call[3] == "tr",
		"later handler receives all preceding parsed values then case-preserved raw input"
	)
	calls.clear()
	_suggest("/positional nope ", console)
	_check(calls.is_empty(), "handler is not called when an earlier argument fails to parse")

	API.register_command("auto_mod", "fallback_after_bad", ok_cb, [
		{"name": "amount", "type": "number"},
		{"name": "style", "type": "choice", "choices": ["a", "b"]},
	])
	_check(
		_texts(_suggest("/fallback_after_bad nope ", console)) == ["a", "b"],
		"built-in completion still advances after an invalid earlier token"
	)

	# ------------------------------------------------------------------ nested subcommands
	API.register_command("auto_mod", "nested", ok_cb, [
		{"name": "root_arg", "type": "string"},
		{
			"name": "mode",
			"type": "subcommand",
			"subcommands": {
				"branch": {
					"callable": ok_cb,
					"args": [
						{"name": "n", "type": "number"},
						{
							"name": "deep",
							"type": "subcommand",
							"default": "",
							"subcommands": {
								"go": {
									"callable": ok_cb,
									"args": [
										{"name": "flag", "type": "boolean"},
										{
											"name": "label",
											"type": "string",
											"autocomplete": Callable(recorder, "nested"),
										},
									],
								},
							},
						},
					],
				},
			},
		},
	])
	calls.clear()
	var nested_rows: Array = _suggest("/nested hello branch 4 GO true lab", console)
	_check(
		calls.size() == 1 and (calls[0] as Array).size() == 4
		and calls[0][0] == "hello" and typeof(calls[0][1]) == TYPE_FLOAT
		and is_equal_approx(calls[0][1], 4.0) and calls[0][2] == true
		and calls[0][3] == "lab" and _texts(nested_rows) == ["done"]
		and str((nested_rows[0] as Dictionary).get("value", ""))
		== "/nested hello branch 4 GO true done ",
		"nested handler receives flattened ancestor values without subcommand tokens"
	)

	API.register_command("auto_mod", "subh", ok_cb, [
		{"name": "who", "type": "string"},
		{
			"name": "mode",
			"type": "subcommand",
			"default": "",
			"autocomplete": Callable(recorder, "subcommand"),
			"subcommands": {
				"a": {"callable": ok_cb},
				"b": {"callable": ok_cb},
			},
		},
	])
	calls.clear()
	var sub_rows: Array = _suggest("/subh alice c", console)
	_check(
		calls == [["alice", "c"]] and _texts(sub_rows) == ["custom"]
		and str((sub_rows[0] as Dictionary).get("value", "")) == "/subh alice custom ",
		"subcommand argument handler replaces built-in branch tokens"
	)
	var bad_result: Dictionary = await COMMANDS.execute_result(
		[], "/subh alice custom", console, Vector3.ZERO, true
	)
	_check(
		not bool(bad_result.get("ok", true))
		and str(bad_result.get("text", "")).contains("Unknown subcommand"),
		"dispatching a non-branch custom suggestion still fails normal validation"
	)

	COMMANDS._clear_registered_for_tests()
	console.free()
	if _failures == 0:
		print("CHAT_AUTOCOMPLETE_PASS")
	else:
		print("CHAT_AUTOCOMPLETE_FAIL %d" % _failures)
	quit(0 if _failures == 0 else 1)
