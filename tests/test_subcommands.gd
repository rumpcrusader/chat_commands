extends SceneTree
## Headless checks for nested subcommands, recursive help, sorting and debug_only filtering.
##   godot --headless --xr-mode off --path ../.. --script \
##     res://mods/chat_commands/tests/test_subcommands.gd

const ARGUMENT := preload("res://mods/chat_commands/argument.gd")
const COMMAND := preload("res://mods/chat_commands/command.gd")
const API := preload("res://mods/chat_commands/api.gd")
const COMMANDS := preload("res://mods/chat_commands/commands.gd")
const DEBUG_HINT := "Enable debug commands: Settings → Updates ×5."

var _failures := 0


class FakeConsole extends Node:
	var calls: Array = []

	func execute(text: String) -> String:
		calls.append(text)
		return "console:" + text

	func resolve_pony(value: String) -> String:
		var key := value.to_lower()
		if key in ["alpha", "fluttershy", "rarity", "zeta"]:
			return key
		return ""

	func pony_ids() -> Array:
		return ["zeta", "fluttershy", "rarity", "alpha", "fluttershy"]


class UnknownConsole extends Node:
	var calls: Array = []

	func execute(text: String) -> String:
		calls.append(text)
		return "Unknown command. Type help."


class Recorder extends RefCounted:
	var log: Array = []

	func root() -> String:
		log.append(["root", []])
		return "root"

	func choice1(amount) -> String:
		log.append(["choice1", [amount]])
		return "choice1"

	func choice2(first, second) -> String:
		log.append(["choice2", [first, second]])
		return "choice2"

	func show(first, second) -> String:
		log.append(["show", [first, second]])
		return "show"

	func do_set(first, second, value) -> String:
		log.append(["set", [first, second, value]])
		return "set"

	func rooted(who) -> String:
		log.append(["rooted", [who]])
		return "rooted"

	func child_a(who, n, loud) -> String:
		log.append(["a", [who, n, loud]])
		return "a"

	func child_b(who) -> String:
		log.append(["b", [who]])
		return "b"

	func req() -> String:
		return "req"

	func go() -> String:
		return "go"


func _initialize() -> void:
	run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[chat-subcommands] PASS ", text)
	else:
		_failures += 1
		print("[chat-subcommands] FAIL ", text)


func _texts(rows: Array) -> Array:
	var out: Array = []
	for row: Variant in rows:
		out.append(str((row as Dictionary).get("text", "")))
	return out


func _all_row_keys(rows: Array) -> bool:
	for row: Variant in rows:
		if not row is Dictionary:
			return false
		var data: Dictionary = row
		if data.size() != 5:
			return false
		if (
			not data.has("text")
			or not data.has("value")
			or not data.has("kind")
			or not data.has("hint")
			or not data.has("hint_color")
		):
			return false
	return true


func _value(rows: Array, index: int) -> String:
	if index < 0 or index >= rows.size():
		return ""
	return str((rows[index] as Dictionary).get("value", ""))


func _row_by_text(rows: Array, wanted: String) -> Dictionary:
	for row: Variant in rows:
		if str((row as Dictionary).get("text", "")) == wanted:
			return row as Dictionary
	return {}


func _suggest(entries: Array, input: String, console: Node, pos: Vector3) -> Array:
	return COMMANDS.suggestions(entries, input, console, pos, true)


func _execute(entries: Array, line: String, console: Node, pos: Vector3) -> Variant:
	return await COMMANDS.execute(entries, line, console, pos, true)


func _suggest_non_debug(entries: Array, input: String, console: Node, pos: Vector3) -> Array:
	return COMMANDS.suggestions(entries, input, console, pos, false)


func _execute_non_debug(entries: Array, line: String, console: Node, pos: Vector3) -> Variant:
	return await COMMANDS.execute(entries, line, console, pos, false)


func _result(
	entries: Array, line: String, console: Node, pos: Vector3, include_debug: bool = true
) -> Dictionary:
	return await COMMANDS.execute_result(entries, line, console, pos, include_debug)


func _nest(depth: int, leaf: Callable) -> Dictionary:
	var spec: Dictionary = {"callable": leaf}
	for _i in depth:
		spec = {
			"callable": leaf,
			"args": [{
				"name": "next",
				"type": "subcommand",
				"default": "",
				"subcommands": {"go": spec},
			}],
		}
	return spec


func run() -> void:
	COMMANDS._clear_registered_for_tests()
	var fake := FakeConsole.new()
	var pos := Vector3(12.5, 3.0, -4.0)
	var ok_cb: Callable = func(): return "ok"
	var sub_arg := func(subs: Dictionary, default_value: Variant = "") -> Dictionary:
		var spec := {
			"name": "choice",
			"type": "subcommand",
			"subcommands": subs,
		}
		if default_value != null:
			spec["default"] = default_value
		return spec

	# ------------------------------------------------------------------ validation
	var invalid: Array = [
		["missing subcommands", [{"name": "choice", "type": "subcommand"}]],
		["non-dictionary subcommands", [
			{"name": "choice", "type": "subcommand", "subcommands": []},
		]],
		["empty subcommands", [
			{"name": "choice", "type": "subcommand", "subcommands": {}},
		]],
		["subcommand not last", [
			sub_arg.call({"a": {"callable": ok_cb}}),
			{"name": "after", "type": "string"},
		]],
		["optional before subcommand", [
			{"name": "opt", "type": "string", "default": "x"},
			sub_arg.call({"a": {"callable": ok_cb}}),
		]],
		["bad subcommand default string", [
			sub_arg.call({"a": {"callable": ok_cb}}, "a"),
		]],
		["bad subcommand default null", [
			{
				"name": "choice",
				"type": "subcommand",
				"default": null,
				"subcommands": {"a": {"callable": ok_cb}},
			},
		]],
		["subcommand with choices", [
			{
				"name": "choice",
				"type": "subcommand",
				"choices": ["a"],
				"subcommands": {"a": {"callable": ok_cb}},
			},
		]],
		["subcommands on regular arg", [
			{
				"name": "x",
				"type": "string",
				"subcommands": {"a": {"callable": ok_cb}},
			},
		]],
		["child missing callable", [
			sub_arg.call({"a": {"args": []}}),
		]],
		["child invalid callable", [
			sub_arg.call({"a": {"callable": Callable()}}),
		]],
		["child non-dictionary spec", [
			sub_arg.call({"a": "nope"}),
		]],
		["child non-array args", [
			sub_arg.call({"a": {"callable": ok_cb, "args": "bad"}}),
		]],
		["child unknown key help", [
			sub_arg.call({"a": {"callable": ok_cb, "help": "no"}}),
		]],
		["child unknown key debug_only", [
			sub_arg.call({"a": {"callable": ok_cb, "debug_only": false}}),
		]],
		["child unknown key choices", [
			sub_arg.call({"a": {"callable": ok_cb, "choices": ["x"]}}),
		]],
		["empty branch token", [
			sub_arg.call({"": {"callable": ok_cb}}),
		]],
		["whitespace branch token", [
			sub_arg.call({"a b": {"callable": ok_cb}}),
		]],
		["duplicate branch token case-insensitively", [
			sub_arg.call({"a": {"callable": ok_cb}, "A": {"callable": ok_cb}}),
		]],
		["child subcommand not last", [
			sub_arg.call({
				"a": {
					"callable": ok_cb,
					"args": [
						sub_arg.call({"b": {"callable": ok_cb}}),
						{"name": "after", "type": "string"},
					],
				},
			}),
		]],
		["child optional before nested subcommand", [
			sub_arg.call({
				"a": {
					"callable": ok_cb,
					"args": [
						{"name": "opt", "type": "string", "default": "x"},
						sub_arg.call({"b": {"callable": ok_cb}}),
					],
				},
			}),
		]],
		["child required after optional", [
			sub_arg.call({
				"a": {
					"callable": ok_cb,
					"args": [
						{"name": "opt", "type": "string", "default": "x"},
						{"name": "req", "type": "string"},
					],
				},
			}),
		]],
		["branch token non-string", [
			sub_arg.call({1: {"callable": ok_cb}}),
		]],
	]
	for row: Variant in invalid:
		var label: String = str((row as Array)[0])
		var specs: Array = (row as Array)[1]
		var accepted: bool = API.register_command("test_mod", "bad_tree", ok_cb, specs)
		_check(not accepted, "subcommand validation rejects: " + label)

	var too_deep := _nest(9, ok_cb)
	var deep_ok: bool = API.register_command("test_mod", "deep", ok_cb, [
		sub_arg.call({"go": too_deep}),
	])
	_check(not deep_ok, "subcommand validation rejects nesting past the depth cap")
	COMMANDS._clear_registered_for_tests()

	# ------------------------------------------------------------------ Argument helpers
	var child_a: Variant = COMMAND.new("a", [], "", ok_cb, "a", true)
	var child_b: Variant = COMMAND.new(
		"b", [ARGUMENT.new("n", ARGUMENT.NUMBER)], "", ok_cb, "b <n>", true
	)
	var sub_defs: Dictionary = {"a": child_a, "b": child_b}
	var opt_sub: Variant = ARGUMENT.new("choice", ARGUMENT.SUBCOMMAND, "", [], sub_defs)
	var req_sub: Variant = ARGUMENT.new("choice", ARGUMENT.SUBCOMMAND, null, [], sub_defs)
	var leaf_sub_defs: Dictionary = {
		"x": COMMAND.new("x", [], "", ok_cb, "x", true),
		"y": COMMAND.new("y", [], "", ok_cb, "y", true),
	}
	var leaf_sub: Variant = ARGUMENT.new(
		"mode", ARGUMENT.SUBCOMMAND, "", [], leaf_sub_defs
	)
	_check(
		ARGUMENT.usage(opt_sub) == "[a|b] …" and ARGUMENT.usage(req_sub) == "<a|b> …",
		"subcommand usage lists branch tokens with brackets/angles and ellipsis for child args"
	)
	_check(
		ARGUMENT.usage(leaf_sub) == "[x|y]",
		"subcommand usage omits ellipsis when child nodes have no args"
	)
	_check(
		ARGUMENT.complete(opt_sub, "", fake, pos) == ["a", "b"],
		"subcommand completion returns branch tokens in declaration order"
	)
	_check(
		ARGUMENT.parse(opt_sub, "B", fake, pos).get("value") == "b"
		and not bool(ARGUMENT.parse(opt_sub, "z", fake, pos).get("ok", true)),
		"subcommand parse matches tokens case-insensitively and rejects unknown ones"
	)

	# ------------------------------------------------------------------ tree registration/parsing
	var recorder := Recorder.new()
	var log: Array = recorder.log
	var test_spec: Array = [sub_arg.call({
		"choice1": {
			"callable": Callable(recorder, "choice1"),
			"args": [{"name": "amount", "type": "number"}],
		},
		"choice2": {
			"callable": Callable(recorder, "choice2"),
			"args": [
				{"name": "first", "type": "pony_id"},
				{"name": "second", "type": "pony_id"},
				{
					"name": "mode",
					"type": "subcommand",
					"default": "",
					"subcommands": {
						"show": {"callable": Callable(recorder, "show")},
						"set": {
							"callable": Callable(recorder, "do_set"),
							"args": [{"name": "value", "type": "string"}],
						},
					},
				},
			],
		},
	}, "")]
	var test_ok: bool = API.register_command(
		"test_mod", "test", Callable(recorder, "root"), test_spec, "Test command.", "", false
	)
	_check(test_ok, "nested subcommand tree registers")
	var test_cmd: Variant = COMMANDS._find_command([], "test", true)
	_check(test_cmd != null and not bool(test_cmd.debug_only), "public root flag is false")
	var test_sub: Variant = test_cmd.args[0]
	_check(
		test_sub.subcommands["choice1"].debug_only == false
		and test_sub.subcommands["choice2"].args[2].subcommands["set"].debug_only == false,
		"child nodes inherit the root debug_only flag"
	)
	var test_rows: Array = _suggest([], "/te", fake, pos)
	_check(
		test_rows.size() == 1
		and _texts(test_rows) == ["/test [choice1|choice2] …"]
		and _all_row_keys(test_rows),
		"top-level suggestion row shows compact subcommand usage with ellipsis"
	)

	var cases: Array = [
		["/test", "root", []],
		["/test choice1 5.0", "choice1", [5.0]],
		["/test CHOICE2 Fluttershy Rarity", "choice2", ["fluttershy", "rarity"]],
		["/test choice2 fluttershy rarity show", "show", ["fluttershy", "rarity"]],
		["/test choice2 fluttershy rarity set foo", "set", ["fluttershy", "rarity", "foo"]],
		["/test choice2 FLUTTERSHY RARITY SeT foo", "set", ["fluttershy", "rarity", "foo"]],
	]
	for row: Variant in cases:
		var case_data: Array = row
		log.clear()
		var reply: Variant = await _execute([], str(case_data[0]), fake, pos)
		_check(
			str(reply) == str(case_data[1])
			and log == [[case_data[1], case_data[2]]],
			"parses and executes " + str(case_data[0])
		)
	var parse_errors: Array = [
		["/test unknown", "Unknown subcommand"],
		["/test choice1", "Missing <amount>"],
		["/test choice1 5 extra", "Too many arguments"],
		["/test choice2 fluttershy", "Missing <second>"],
		["/test choice2 fluttershy rarity nope", "Unknown subcommand"],
		["/test choice2 fluttershy rarity set", "Missing <value>"],
		["/test choice2 fluttershy rarity show extra", "Too many arguments"],
	]
	for row: Variant in parse_errors:
		var case_data: Array = row
		log.clear()
		var reply: Variant = await _execute([], str(case_data[0]), fake, pos)
		_check(
			str(reply).contains(str(case_data[1])) and log.is_empty(),
			"parse error for " + str(case_data[0])
		)

	var rooted_ok: bool = API.register_command(
		"test_mod", "rooted", Callable(recorder, "rooted"), [
			{"name": "who", "type": "string"},
			sub_arg.call({
				"a": {
					"callable": Callable(recorder, "child_a"),
					"args": [
						{"name": "n", "type": "number"},
						{"name": "loud", "type": "boolean", "default": false},
					],
				},
				"b": {"callable": Callable(recorder, "child_b")},
			}, ""),
		], "Rooted command.", "", false
	)
	_check(rooted_ok, "subcommand tree with root regular args registers")
	log.clear()
	var rooted_empty: Variant = await _execute([], "rooted alpha", fake, pos)
	_check(
		str(rooted_empty) == "rooted" and log == [["rooted", ["alpha"]]],
		"empty subcommand on root with regular args reuses enclosing callable"
	)
	log.clear()
	var rooted_child: Variant = await _execute([], "/rooted alpha a 7", fake, pos)
	_check(
		str(rooted_child) == "a" and log == [["a", ["alpha", 7.0, false]]],
		"child callable receives ancestor regular args plus own defaults"
	)
	log.clear()
	var rooted_missing: Variant = await _execute([], "rooted", fake, pos)
	_check(
		str(rooted_missing).contains("Missing <who>") and log.is_empty(),
		"missing ancestor regular arg reports before subcommand selection"
	)

	var req_ok: bool = API.register_command(
		"test_mod", "req", Callable(recorder, "req"), [
			sub_arg.call({"go": {"callable": Callable(recorder, "go")}}, null),
		], "Required.", "", true
	)
	_check(req_ok, "required subcommand tree registers")
	var req_cmd: Variant = COMMANDS._find_command([], "req", true)
	_check(
		req_cmd != null and req_cmd.debug_only,
		"default debug_only is true and inherited by children"
	)
	var req_missing: Variant = await _execute([], "req", fake, pos)
	_check(
		str(req_missing).contains("Missing <go>"),
		"required subcommand reports a missing-subcommand error"
	)

	# ------------------------------------------------------------------ completion
	var sub_list: Array = _suggest([], "/test ", fake, pos)
	_check(
		_texts(sub_list) == ["choice1", "choice2"]
		and _all_row_keys(sub_list)
		and str((sub_list[0] as Dictionary).get("kind", "")) == "argument"
		and _value(sub_list, 0) == "/test choice1 ",
		"root subcommand suggestions list branch tokens in order"
	)
	_check(
		_texts(_suggest([], "/test c", fake, pos)) == ["choice1", "choice2"]
		and _texts(_suggest([], "/test choice1 ", fake, pos)).is_empty()
		and _texts(_suggest([], "/test choice1 5 ", fake, pos)).is_empty(),
		"subcommand suggestions filter branches and stop at leaf ends"
	)
	var first_pony: Array = _suggest([], "/test choice2 ", fake, pos)
	_check(
		_texts(first_pony) == ["alpha", "fluttershy", "rarity", "zeta"]
		and _value(first_pony, 0) == "/test choice2 alpha ",
		"branch suggestions offer the first regular argument"
	)
	_check(
		_texts(_suggest([], "/test choice2 fl", fake, pos)) == ["fluttershy"],
		"branch regular argument filters by prefix"
	)
	_check(
		_texts(_suggest([], "/test choice2 fluttershy ", fake, pos))
		== ["alpha", "fluttershy", "rarity", "zeta"],
		"suggestions advance to the second branch argument"
	)
	var nested_list: Array = _suggest(
		[], "/test choice2 fluttershy rarity ", fake, pos
	)
	_check(
		_texts(nested_list) == ["show", "set"]
		and _value(nested_list, 0) == "/test choice2 fluttershy rarity show ",
		"nested subcommand suggestions list non-empty branch tokens"
	)
	_check(
		_texts(_suggest([], "/test choice2 fluttershy rarity sh", fake, pos))
		== ["show"]
		and _texts(_suggest([], "/test choice2 fluttershy rarity se", fake, pos))
		== ["set"],
		"nested subcommand suggestions filter by prefix"
	)
	_check(
		_suggest([], "/test choice2 fluttershy rarity show ", fake, pos).is_empty()
		and _suggest([], "/test choice2 fluttershy rarity set foo ", fake, pos).is_empty(),
		"suggestions stop after the final nested leaf argument"
	)

	# ------------------------------------------------------------------ recursive help
	var help_test: String = await _execute([], "/help test", fake, pos)
	_check(
		help_test.begins_with("/test [choice1|choice2] …\nTest command.\n  (empty)\n")
		and help_test.contains("  choice1 <amount>\n")
		and help_test.contains("  choice2 <first> <second> [show|set] …\n")
		and help_test.contains("    (empty)\n    show\n    set <value>"),
		"recursive /help renders indented subcommand tree with empty markers"
	)
	var help_req: String = await _execute([], "/help req", fake, pos)
	_check(
		help_req.contains("/req <go>\nRequired.\n  go")
		and not help_req.contains("(empty)"),
		"required subcommand help omits the empty marker"
	)
	var full_help: Variant = await _execute([], "/help", fake, pos)
	_check(
		str(full_help).contains("test [choice1|choice2] …")
		and not str(full_help).contains("(empty)")
		and not str(full_help).contains("\n  choice1"),
		"top-level /help stays compact instead of expanding the tree"
	)
	COMMANDS._clear_registered_for_tests()

	# ------------------------------------------------------------------ sorting
	var sort_console := FakeConsole.new()
	var legacy_entries: Array = COMMANDS.parse_help(
		"zeta_legacy — z\nlegacya <x> — a\nlegacyc — c\n", sort_console
	)
	API.register_command("zeta_mod", "zulu", ok_cb, [], "z")
	API.register_command("zeta_mod", "Aardvark", ok_cb, [], "a")
	API.register_command("alpha_mod", "Bravo", ok_cb, [], "b")
	API.register_command("alpha_mod", "alpha", ok_cb, [], "a")
	API.register_command("middle_mod", "mid", ok_cb, [], "m")
	API.register_command("alpha_mod", "legacyc", ok_cb, [], "override")
	var sort_rows: Array = _suggest(legacy_entries, "/", sort_console, pos)
	var sort_names: Array = []
	for row: Variant in sort_rows:
		var row_text := str((row as Dictionary).get("text", ""))
		var slash_end := row_text.find(" ")
		sort_names.append(
			row_text.substr(1) if slash_end < 0 else row_text.substr(1, slash_end - 1)
		)
	_check(
		sort_names == [
			"help", "alpha", "bravo", "legacyc", "mid", "aardvark", "zulu",
			"legacya", "zeta_legacy",
		],
		"commands sort builtin, mod groups by mod_id, then legacy; names alphabetically"
	)
	_check(
		str(_row_by_text(sort_rows, "/help [command]").get("hint", "")) == "builtin"
		and str(_row_by_text(sort_rows, "/alpha").get("hint", "")) == "alpha_mod"
		and str(_row_by_text(sort_rows, "/legacya <x>").get("hint", "")) == "legacy",
		"sorting keeps source hints attached to their commands"
	)
	_check(
		_all_row_keys(sort_rows),
		"suggestion rows keep their text/value/kind/hint/hint_color shape"
	)

	# ------------------------------------------------------------------ debug_only filtering
	COMMANDS._clear_registered_for_tests()
	var debug_console := FakeConsole.new()
	var debug_entries: Array = COMMANDS.parse_help(
		"weather <kind|next> — weather\nlegacyonly — legacy\n", debug_console
	)
	var public_calls: Array = []
	var debug_calls: Array = []
	var public_cb: Callable = func() -> String:
		public_calls.append(1)
		return "public"
	var debug_cb: Callable = func() -> String:
		debug_calls.append(1)
		return "debug"
	var public_ok: bool = API.register_command(
		"public_mod", "public_cmd", public_cb, [], "Public command.", "", false
	)
	var debug_ok: bool = API.register_command(
		"debug_mod", "debug_cmd", debug_cb, [], "Debug command.", "#112233"
	)
	_check(public_ok and debug_ok, "debug_only flag registration accepts booleans")
	_check(
		not API.register_command(
			"public_mod", "badflag", public_cb, [], "", "", "no"
		),
		"debug_only must be a boolean"
	)
	_check(
		not API.register_command("public_mod", "HELP", public_cb, [], "", "", false),
		"builtin help cannot be overridden even by a public command"
	)

	var nd_rows: Array = _suggest_non_debug(debug_entries, "/", debug_console, pos)
	var nd_names: Array = []
	for row: Variant in nd_rows:
		var row_text := str((row as Dictionary).get("text", ""))
		var slash_end := row_text.find(" ")
		nd_names.append(
			row_text.substr(1) if slash_end < 0 else row_text.substr(1, slash_end - 1)
		)
	_check(
		nd_names == ["help", "public_cmd"]
		and _all_row_keys(nd_rows)
		and str(_row_by_text(nd_rows, "/help [command]").get("hint", "")) == "builtin"
		and _row_by_text(nd_rows, "/help [command]").get("hint_color") == null
		and str(_row_by_text(nd_rows, "/public_cmd").get("hint", "")) == "public_mod",
		"non-debug suggestions list builtin help and public commands only"
	)
	_check(
		_suggest_non_debug(debug_entries, "/debug", debug_console, pos).is_empty()
		and _suggest_non_debug(debug_entries, "/weather ", debug_console, pos).is_empty(),
		"non-debug suggestions hide debug_only and legacy commands"
	)
	var nd_help_args: Array = _suggest_non_debug(
		debug_entries, "/help ", debug_console, pos
	)
	_check(
		_texts(nd_help_args) == ["help", "public_cmd"],
		"non-debug /help argument suggestions hide debug commands"
	)

	var nd_help: String = await _execute_non_debug(debug_entries, "/help", debug_console, pos)
	_check(
		nd_help.contains("help [command]")
		and nd_help.contains("public_cmd")
		and not nd_help.contains("debug_cmd")
		and not nd_help.contains("weather")
		and nd_help.contains(DEBUG_HINT)
		and nd_help.ends_with(DEBUG_HINT),
		"non-debug /help lists only public commands and appends the debug hint"
	)
	var nd_help_public: String = await _execute_non_debug(
		debug_entries, "/help public_cmd", debug_console, pos
	)
	_check(
		nd_help_public.contains("/public_cmd") and nd_help_public.contains("Public command."),
		"non-debug /help resolves public commands"
	)
	var nd_help_debug: String = await _execute_non_debug(
		debug_entries, "/help debug_cmd", debug_console, pos
	)
	var nd_help_legacy: String = await _execute_non_debug(
		debug_entries, "/help weather", debug_console, pos
	)
	var nd_help_unknown: String = await _execute_non_debug(
		debug_entries, "/help missing", debug_console, pos
	)
	_check(
		nd_help_debug.contains("No command named '/debug_cmd'.")
		and nd_help_debug.contains(DEBUG_HINT)
		and nd_help_legacy.contains(DEBUG_HINT)
		and nd_help_unknown.contains(DEBUG_HINT),
		"non-debug /help hides debug and unknown commands with the concise hint"
	)

	public_calls.clear()
	var nd_public_reply: Variant = await _execute_non_debug(
		debug_entries, "public_cmd", debug_console, pos
	)
	_check(
		str(nd_public_reply) == "public" and public_calls == [1],
		"non-debug execution runs public commands"
	)
	debug_calls.clear()
	var nd_debug_reply: Variant = await _execute_non_debug(
		debug_entries, "debug_cmd", debug_console, pos
	)
	_check(
		str(nd_debug_reply).contains("No command named '/debug_cmd'.")
		and str(nd_debug_reply).contains(DEBUG_HINT)
		and debug_calls.is_empty(),
		"non-debug execution rejects debug_only commands with the concise hint"
	)
	debug_console.calls.clear()
	var nd_legacy_reply: Variant = await _execute_non_debug(
		debug_entries, "weather clear", debug_console, pos
	)
	_check(
		str(nd_legacy_reply).contains(DEBUG_HINT)
		and debug_console.calls.is_empty(),
		"non-debug execution rejects legacy debug commands without calling the console"
	)
	debug_console.calls.clear()
	var nd_unknown_reply: Variant = await _execute_non_debug(
		debug_entries, "mystery arg", debug_console, pos
	)
	_check(
		str(nd_unknown_reply).contains("No command named '/mystery'.")
		and str(nd_unknown_reply).contains(DEBUG_HINT)
		and debug_console.calls.is_empty(),
		"non-debug unknown commands cannot bypass filtering through console.execute"
	)

	var all_rows: Array = _suggest(debug_entries, "/", debug_console, pos)
	_check(
		_texts(all_rows).has("/debug_cmd") and _texts(all_rows).has("/weather <kind|next>")
		and _texts(all_rows).has("/public_cmd"),
		"debug-enabled suggestions include every command"
	)
	debug_calls.clear()
	debug_console.calls.clear()
	var dbg_reply: Variant = await _execute(
		debug_entries, "debug_cmd", debug_console, pos
	)
	var legacy_reply: Variant = await _execute(
		debug_entries, "weather clear", debug_console, pos
	)
	_check(
		str(dbg_reply) == "debug"
		and debug_calls == [1]
		and str(legacy_reply) == "console:weather clear"
		and debug_console.calls == ["weather clear"],
		"debug-enabled execution runs debug_only and legacy commands"
	)
	var full_debug_help: String = await _execute(
		debug_entries, "/help", debug_console, pos
	)
	_check(
		full_debug_help.contains("debug_cmd")
		and full_debug_help.contains("weather <kind|next>")
		and not full_debug_help.contains(DEBUG_HINT),
		"debug-enabled /help lists everything without the hint footer"
	)
	var debug_row: Dictionary = _row_by_text(all_rows, "/debug_cmd")
	_check(
		debug_row.get("hint_color") == Color.html("#112233")
		and str(debug_row.get("hint", "")) == "debug_mod",
		"debug filtering keeps custom hint colours and source names"
	)

	# ------------------------------------------------------------------ execute_result ok flags
	var go_cb: Callable = func(n) -> String: return "ok"
	var result_spec: Array = [sub_arg.call({
		"go": {
			"callable": go_cb,
			"args": [{"name": "n", "type": "number"}],
		},
	}, null)]
	_check(
		API.register_command(
			"result_mod", "result_cmd", ok_cb, result_spec, "Result test.", "", false
		),
		"result test command registers"
	)
	var ok_result: Dictionary = await _result([], "/result_cmd go 5", debug_console, pos)
	_check(
		bool(ok_result.get("ok", false))
		and str(ok_result.get("text", "")) == "ok"
		and typeof(ok_result.get("text")) == TYPE_STRING
		and ok_result.size() == 2,
		"execute_result returns ok=true and exactly ok/text for success"
	)
	var public_result: Dictionary = await _result([], "public_cmd", debug_console, pos)
	_check(
		bool(public_result.get("ok", false))
		and str(public_result.get("text", "")) == "public",
		"execute_result ok=true for public command success"
	)
	var missing_result: Dictionary = await _result([], "/result_cmd", debug_console, pos)
	var unknown_sub_result: Dictionary = await _result(
		[], "/result_cmd nope", debug_console, pos
	)
	var missing_arg_result: Dictionary = await _result(
		[], "/result_cmd go", debug_console, pos
	)
	var extra_result: Dictionary = await _result(
		[], "/result_cmd go 5 extra", debug_console, pos
	)
	var bad_arg_result: Dictionary = await _result(
		[], "/result_cmd go nope", debug_console, pos
	)
	_check(
		not bool(missing_result.get("ok", true))
		and str(missing_result.get("text", "")).contains("Missing <go>"),
		"execute_result ok=false for missing subcommand"
	)
	_check(
		not bool(unknown_sub_result.get("ok", true))
		and str(unknown_sub_result.get("text", "")).contains("Unknown subcommand"),
		"execute_result ok=false for unknown subcommand"
	)
	_check(
		not bool(missing_arg_result.get("ok", true))
		and str(missing_arg_result.get("text", "")).contains("Missing <n>"),
		"execute_result ok=false for missing argument"
	)
	_check(
		not bool(extra_result.get("ok", true))
		and str(extra_result.get("text", "")).contains("Too many arguments"),
		"execute_result ok=false for extra arguments"
	)
	_check(
		not bool(bad_arg_result.get("ok", true))
		and str(bad_arg_result.get("text", "")).contains("Usage: /result_cmd"),
		"execute_result ok=false for invalid argument value"
	)
	var debug_ok_result: Dictionary = await _result(
		debug_entries, "debug_cmd", debug_console, pos, true
	)
	var legacy_ok_result: Dictionary = await _result(
		debug_entries, "weather clear", debug_console, pos, true
	)
	var console_ok_result: Dictionary = await _result(
		debug_entries, "mystery", debug_console, pos, true
	)
	_check(
		bool(debug_ok_result.get("ok", false))
		and str(debug_ok_result.get("text", "")) == "debug"
		and bool(legacy_ok_result.get("ok", false))
		and str(legacy_ok_result.get("text", "")) == "console:weather clear"
		and bool(console_ok_result.get("ok", false))
		and str(console_ok_result.get("text", "")) == "console:mystery",
		"execute_result ok=true for debug callable, legacy and console replies"
	)
	var unknown_console := UnknownConsole.new()
	var unknown_reported: Dictionary = await _result(
		debug_entries, "mystery", unknown_console, pos, true
	)
	var unknown_raw: Variant = await _execute(
		debug_entries, "mystery", unknown_console, pos
	)
	_check(
		not bool(unknown_reported.get("ok", true))
		and str(unknown_reported.get("text", "")) == "Unknown command. Type help."
		and str(unknown_raw) == "Unknown command. Type help."
		and unknown_console.calls == ["mystery", "mystery"],
		"execute_result ok=false for forwarded console unknown-command replies"
	)
	unknown_console.free()
	var hidden_result: Dictionary = await _result(
		debug_entries, "debug_cmd", debug_console, pos, false
	)
	var hidden_legacy_result: Dictionary = await _result(
		debug_entries, "weather clear", debug_console, pos, false
	)
	var unknown_result: Dictionary = await _result(
		debug_entries, "mystery arg", debug_console, pos, false
	)
	_check(
		not bool(hidden_result.get("ok", true))
		and str(hidden_result.get("text", "")).contains("No command named '/debug_cmd'.")
		and str(hidden_result.get("text", "")).contains(DEBUG_HINT)
		and not bool(hidden_legacy_result.get("ok", true))
		and str(hidden_legacy_result.get("text", "")).contains(DEBUG_HINT),
		"execute_result ok=false for hidden debug_only commands in non-debug mode"
	)
	_check(
		not bool(unknown_result.get("ok", true))
		and str(unknown_result.get("text", "")).contains("No command named '/mystery'.")
		and str(unknown_result.get("text", "")).contains(DEBUG_HINT),
		"execute_result ok=false for unknown commands rejected in non-debug mode"
	)
	var help_usage_result: Dictionary = await _result(
		debug_entries, "/help a b", debug_console, pos
	)
	var help_unknown_result: Dictionary = await _result(
		debug_entries, "/help missing", debug_console, pos, false
	)
	var help_hidden_result: Dictionary = await _result(
		debug_entries, "/help debug_cmd", debug_console, pos, false
	)
	var help_ok_result: Dictionary = await _result(
		debug_entries, "/help public_cmd", debug_console, pos, false
	)
	_check(
		not bool(help_usage_result.get("ok", true))
		and str(help_usage_result.get("text", "")) == "Usage: /help [command]",
		"execute_result ok=false for /help usage errors"
	)
	_check(
		not bool(help_unknown_result.get("ok", true))
		and str(help_unknown_result.get("text", "")).contains("No command named '/missing'.")
		and not bool(help_hidden_result.get("ok", true))
		and str(help_hidden_result.get("text", "")).contains(
			"No command named '/debug_cmd'."
		)
		and bool(help_ok_result.get("ok", false))
		and str(help_ok_result.get("text", "")).contains("/public_cmd"),
		"execute_result ok=false for /help unknown or hidden commands"
	)
	var empty_result: Dictionary = await _result([], "   ", debug_console, pos)
	var no_console_result: Dictionary = await _result([], "mystery", null, pos, true)
	_check(
		bool(empty_result.get("ok", false))
		and str(empty_result.get("text", "")) == ""
		and not bool(no_console_result.get("ok", true))
		and str(no_console_result.get("text", ""))
		== "No command console is available.",
		"execute_result handles empty lines and missing console"
	)
	_check(
		await _execute([], "/result_cmd go 5", debug_console, pos) == "ok"
		and await _execute(debug_entries, "debug_cmd", debug_console, pos) == "debug",
		"execute wrapper still returns normal reply text"
	)

	COMMANDS._clear_registered_for_tests()
	fake.free()
	sort_console.free()
	debug_console.free()
	if _failures == 0:
		print("CHAT_SUBCOMMANDS_PASS")
		quit(0)
	else:
		print("[chat-subcommands] %d check(s) failed" % _failures)
		print("CHAT_SUBCOMMANDS_FAIL")
		quit(1)
