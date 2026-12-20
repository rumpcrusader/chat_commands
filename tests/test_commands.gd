extends SceneTree
## Headless checks for chat_commands parsing, completion, API registration and dispatch.
##   godot --headless --xr-mode off --path ../.. --script \
##     res://mods/chat_commands/tests/test_commands.gd

const ARGUMENT := preload("res://mods/chat_commands/argument.gd")
const COMMAND := preload("res://mods/chat_commands/command.gd")
const API := preload("res://mods/chat_commands/api.gd")
const COMMANDS := preload("res://mods/chat_commands/commands.gd")
const WEATHER := preload("res://world/weather/weather.gd")

const HELP_TEXT := (
	"spawn <pony id or name> — bring that pony nearby (spawn alone lists every id)\n"
	+ "bits [amount] — add that many bits\n"
	+ "show [tomorrow] — Trixie puts on a stage show now (or tomorrow at 17:00)\n"
	+ "season <spring|summer|autumn|winter|next> — change the season now\n"
	+ "weather <kind|next> — change the weather now (weather alone: next kind)\n"
	+ "help — show commands\n"
	+ "clear — clear output\n"
	+ "close — close console\n"
	+ "locdebug [on|off|boxes|places|regions|spots|life|goals|labels"
	+ "|radius N|dump [pony]|status] — location boxes and AI location/goal labels\n"
	+ "tp <number | place | pony | x y z> — teleport there\n"
	+ "places [word] — list places to teleport to\n"
	+ "is list [word] — list every item (word: only those matching)\n"
	+ "is add <item> [count] — put an item in the briefcase\n"
	+ "is list [word] — duplicate line is skipped\n"
	+ "tail list | tail <motion> [pony] | tail all [pony] | tail stop [pony] — play a motion\n"
	+ "tail perf [seconds] — measure what tails cost\n"
	+ "mane info|reset [pony] | mane on|off | mane show on|off — hair chains\n"
	+ "season <spring|summer|autumn|winter|next> — duplicate season line\n"
	+ "close — duplicate close line\n"
	+ "coords <x> <y> <z> — move by coordinates\n"
	+ "time <hour> — set the clock\n"
	+ "toggle <true|false> — set a flag\n"
	+ "Ponies: alpha, beta\n"
	+ "Ponies: alpha — not a command\n"
	+ "not-a-command — ignored\n"
	+ "9lives? — ignored"
)

var _failures := 0


class FakeConsole extends Node:
	var calls: Array = []

	func execute(text: String) -> String:
		calls.append(text)
		return "console:" + text

	func resolve_pony(value: String) -> String:
		var key := value.to_lower().replace(" ", "").replace("_", "").replace("-", "")
		if key == "alpha" or key == "alphap":
			return "alpha"
		if key == "beta":
			return "beta"
		if key == "drwhooves":
			return "drwhooves"
		return ""

	func pony_ids() -> Array:
		return ["zeta", "alpha", "beta", "alpha"]


class ExecuteProxy extends Node:
	var console: Node
	var calls: Array = []

	func execute(text: String) -> String:
		calls.append(text)
		return "proxy:" + str(console.call("execute", text))


func _initialize() -> void:
	run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[chat-commands] PASS ", text)
	else:
		_failures += 1
		print("[chat-commands] FAIL ", text)


func _find_command(entries: Array, name: String) -> Variant:
	for item: Variant in entries:
		if item != null and str(item.name) == name:
			return item
	return null


func _strings(values: Variant) -> Array:
	var out: Array = []
	if values is Array:
		for value: Variant in (values as Array):
			out.append(str(value))
	return out


func _texts(rows: Array) -> Array:
	var out: Array = []
	for row: Variant in rows:
		out.append(str((row as Dictionary).get("text", "")))
	return out


func _all_kind(rows: Array, kind: String) -> bool:
	for row: Variant in rows:
		if not row is Dictionary or str((row as Dictionary).get("kind", "")) != kind:
			return false
	return true


func _all_row_keys(rows: Array) -> bool:
	for row: Variant in rows:
		if not row is Dictionary:
			return false
		var data: Dictionary = row
		if data.size() != 4:
			return false
		if (
			not data.has("text")
			or not data.has("value")
			or not data.has("kind")
			or not data.has("hint")
		):
			return false
	return true


func _all_values_trail_space(rows: Array) -> bool:
	for row: Variant in rows:
		if not row is Dictionary or not str((row as Dictionary).get("value", "")).ends_with(" "):
			return false
	return true


func _all_defaults_null(commands: Array) -> bool:
	for command: Variant in commands:
		for arg: Variant in command.args:
			if arg.default != null:
				return false
	return true


func _number_is(value: Variant, expected: float) -> bool:
	var kind := typeof(value)
	return (kind == TYPE_FLOAT or kind == TYPE_INT) and is_equal_approx(float(value), expected)


func run() -> void:
	COMMANDS._clear_registered_for_tests()
	var fake := FakeConsole.new()
	var pos := Vector3(12.5, 3.0, -4.0)

	# ------------------------------------------------------------------ parse_help
	var entries: Array = COMMANDS.parse_help(HELP_TEXT, fake)
	var names: Array = []
	var all_commands := true
	for item: Variant in entries:
		names.append(str(item.name))
		if item.get_script() != COMMAND:
			all_commands = false
	_check(all_commands, "parse_help produces Command definitions")
	var expected_names := [
		"bits", "clear", "close", "coords", "help", "is", "locdebug", "mane",
		"places", "season", "show", "spawn", "tail", "time", "toggle", "tp", "weather",
	]
	_check(names == expected_names, "help entries are sorted by lowercase command name")
	_check(entries.size() == expected_names.size(), "non-command and duplicate lines are skipped")
	_check(_all_defaults_null(entries), "help-derived arguments have no concrete defaults")

	var is_cmd: Variant = _find_command(entries, "is")
	_check(str(is_cmd.usage) == "is list [word]", "is keeps its first usage")
	_check(
		str(is_cmd.help).contains("list every item")
		and str(is_cmd.help).contains("put an item in the briefcase")
		and not str(is_cmd.help).contains("duplicate"),
		"is groups unique descriptions and skips duplicate lines"
	)
	var is_args: Array = is_cmd.args
	_check(
		is_args.size() == 1
		and str(is_args[0].name) == "word"
		and str(is_args[0].type) == ARGUMENT.STRING
		and is_args[0].default == null
		and (is_args[0].choices as Array).is_empty(),
		"is parses its placeholder as a required string argument"
	)

	var tail_cmd: Variant = _find_command(entries, "tail")
	var tail_usage := (
		"tail list | tail <motion> [pony] | tail all [pony] "
		+ "| tail stop [pony]"
	)
	_check(str(tail_cmd.usage) == tail_usage, "tail keeps the full usage line")
	_check(
		str(tail_cmd.help).contains("play a motion")
		and str(tail_cmd.help).contains("measure what tails cost"),
		"tail groups descriptions from its second usage line"
	)
	var tail_args: Array = tail_cmd.args
	_check(
		tail_args.size() >= 2
		and str(tail_args[0].name) == "motion"
		and str(tail_args[0].type) == ARGUMENT.STRING
		and str(tail_args[1].type) == ARGUMENT.PONY_ID,
		"tail parses motion and pony arguments"
	)

	var season_cmd: Variant = _find_command(entries, "season")
	var season_args: Array = season_cmd.args
	_check(
		str(season_cmd.usage) == "season <spring|summer|autumn|winter|next>",
		"season keeps its original usage"
	)
	_check(
		season_args.size() == 1
		and str(season_args[0].type) == ARGUMENT.CHOICE
		and _strings(season_args[0].choices)
		== ["spring", "summer", "autumn", "winter", "next"]
		and season_args[0].default == null
		and str(season_cmd.help) == "change the season now",
		"season parses choices and skips duplicate lines"
	)

	var close_cmd: Variant = _find_command(entries, "close")
	_check(
		str(close_cmd.usage) == "close"
		and (close_cmd.args as Array).is_empty()
		and str(close_cmd.help) == "close console",
		"close has no arguments and keeps its first description"
	)

	var loc_cmd: Variant = _find_command(entries, "locdebug")
	var loc_usage := (
		"locdebug [on|off|boxes|places|regions|spots|life|goals|labels"
		+ "|radius N|dump [pony]|status]"
	)
	_check(str(loc_cmd.usage) == loc_usage, "locdebug usage keeps nested brackets and spaces")
	var loc_args: Array = loc_cmd.args
	_check(
		loc_args.size() == 1
		and str(loc_args[0].type) == ARGUMENT.CHOICE
		and _strings(loc_args[0].choices)
		== ["on", "off", "boxes", "places", "regions", "spots", "life", "goals", "labels", "status"],
		"locdebug parses its simple choices"
	)

	var bits_cmd: Variant = _find_command(entries, "bits")
	var bits_args: Array = bits_cmd.args
	_check(
		str(bits_cmd.usage) == "bits [amount]"
		and bits_args.size() == 1
		and str(bits_args[0].name) == "amount"
		and str(bits_args[0].type) == ARGUMENT.NUMBER
		and bits_args[0].default == null,
		"bits amount parses as an optional-looking number with no help default"
	)

	var spawn_cmd: Variant = _find_command(entries, "spawn")
	var spawn_args: Array = spawn_cmd.args
	_check(
		str(spawn_cmd.usage) == "spawn <pony id or name>"
		and spawn_args.size() == 1
		and str(spawn_args[0].name) == "pony"
		and str(spawn_args[0].type) == ARGUMENT.PONY_ID,
		"spawn parses a pony id argument"
	)

	var show_cmd: Variant = _find_command(entries, "show")
	var show_args: Array = show_cmd.args
	_check(
		str(show_cmd.usage) == "show [tomorrow]"
		and show_args.size() == 1
		and str(show_args[0].type) == ARGUMENT.CHOICE
		and _strings(show_args[0].choices) == ["tomorrow"],
		"show parses the special tomorrow choice"
	)

	var weather_cmd: Variant = _find_command(entries, "weather")
	var weather_args: Array = weather_cmd.args
	var weather_choices := _strings(weather_args[0].choices)
	_check(
		str(weather_cmd.usage) == "weather <kind|next>"
		and weather_args.size() == 1
		and str(weather_args[0].type) == ARGUMENT.CHOICE
		and weather_choices.has("clear")
		and weather_choices.has("blizzard")
		and weather_choices.has("next")
		and weather_choices.size() == WEATHER.KINDS.size() + 1,
		"weather parses KINDS plus next"
	)

	var time_cmd: Variant = _find_command(entries, "time")
	var time_args: Array = time_cmd.args
	_check(
		str(time_args[0].name) == "hour" and str(time_args[0].type) == ARGUMENT.NUMBER,
		"time hour parses as a number"
	)

	var toggle_cmd: Variant = _find_command(entries, "toggle")
	var toggle_args: Array = toggle_cmd.args
	_check(
		toggle_args.size() == 1
		and str(toggle_args[0].type) == ARGUMENT.BOOLEAN
		and (toggle_args[0].choices as Array).is_empty(),
		"true|false parses as a boolean"
	)

	var coords_cmd: Variant = _find_command(entries, "coords")
	var coords_args: Array = coords_cmd.args
	_check(
		coords_args.size() == 3
		and str(coords_args[0].name) == "x"
		and str(coords_args[1].name) == "y"
		and str(coords_args[2].name) == "z"
		and str(coords_args[0].type) == ARGUMENT.COORDINATE
		and str(coords_args[1].type) == ARGUMENT.COORDINATE
		and str(coords_args[2].type) == ARGUMENT.COORDINATE,
		"x y z placeholders parse as coordinate arguments"
	)

	var tp_cmd: Variant = _find_command(entries, "tp")
	var tp_args: Array = tp_cmd.args
	_check(
		str(tp_cmd.usage) == "tp <number | place | pony | x y z>"
		and tp_args.size() == 1
		and str(tp_args[0].type) == ARGUMENT.CHOICE
		and _strings(tp_args[0].choices) == ["number", "place", "pony"],
		"tp parses simple top-level choices"
	)

	var mane_cmd: Variant = _find_command(entries, "mane")
	var mane_args: Array = mane_cmd.args
	_check(
		str(mane_cmd.usage).begins_with("mane info|reset [pony]")
		and mane_args.size() == 1
		and str(mane_args[0].type) == ARGUMENT.PONY_ID,
		"mane groups under its name and parses its pony argument"
	)

	_check(COMMANDS.parse_help("", fake).is_empty(), "empty help has no entries")
	var caseless: Array = COMMANDS.parse_help("Close — upper-case command", fake)
	_check(
		caseless.size() == 1
		and str(caseless[0].name) == "close"
		and str(caseless[0].usage) == "Close"
		and str(caseless[0].help) == "upper-case command",
		"command names are lowercased while usage and help are preserved"
	)

	fake.calls.clear()
	var weather_reply: Variant = await weather_cmd.callable.call("clear")
	_check(
		str(weather_reply) == "console:weather clear"
		and fake.calls == ["weather clear"],
		"help-derived callable forwards command and raw argument text"
	)
	fake.calls.clear()
	await weather_cmd.callable.call("")
	_check(fake.calls == ["weather"], "help-derived callable forwards a bare command")
	fake.calls.clear()
	await spawn_cmd.callable.call("  Dr  Whooves  ")
	_check(
		fake.calls == ["spawn Dr  Whooves"],
		"help-derived callable trims edges and keeps internal raw text"
	)

	# ------------------------------------------------------------------ API validation/registration
	var greet_calls: Array = []
	var api_greet: Callable = func(who, loud, style) -> String:
		greet_calls.append([who, loud, style])
		return "hi %s %s %s" % [who, str(loud), style]
	var accepted: bool = API.register_command("test_mod", "greet", api_greet, [
		{"name": "who", "type": "string"},
		{"name": "loud", "type": "boolean", "default": false},
		{
			"name": "style",
			"type": "choice",
			"choices": ["calm", "excited"],
			"default": "calm",
		},
	], "Greet someone.")
	_check(accepted, "api.register_command accepts a valid definition")

	var greet_rows: Array = COMMANDS.suggestions(entries, "/gre", fake, pos)
	_check(
		greet_rows.size() == 1
		and str((greet_rows[0] as Dictionary).get("text", ""))
		== "/greet <who> [loud] [calm|excited]"
		and str((greet_rows[0] as Dictionary).get("value", "")) == "/greet "
		and str((greet_rows[0] as Dictionary).get("hint", "")) == "test_mod"
		and _all_kind(greet_rows, "command"),
		"registered command appears in suggestions with generated usage and source hint"
	)
	var help_with_registered: String = COMMANDS.help_text(entries)
	_check(
		help_with_registered.contains("greet <who> [loud] [calm|excited] — Greet someone.")
		and help_with_registered.contains("bits [amount] — add that many bits"),
		"help_text combines registered commands and debug-console help"
	)
	greet_calls.clear()
	fake.calls.clear()
	var greet_reply: Variant = await COMMANDS.execute(entries, "greet alpha", fake, pos)
	_check(
		str(greet_reply) == "hi alpha false calm"
		and greet_calls == [["alpha", false, "calm"]]
		and fake.calls.is_empty(),
		"registered command runs its callable with default values passed positionally"
	)
	greet_calls.clear()
	var greet_all: Variant = await COMMANDS.execute(entries, "greet alpha TRUE CALM", fake, pos)
	_check(
		str(greet_all) == "hi alpha true calm"
		and greet_calls == [["alpha", true, "calm"]],
		"registered command parses and canonicalizes all arguments"
	)
	var greet_missing: Variant = await COMMANDS.execute(entries, "greet", fake, pos)
	_check(
		str(greet_missing).contains("Missing <who>")
		and str(greet_missing).contains("Usage: /greet <who> [loud] [calm|excited]")
		and greet_calls == [["alpha", true, "calm"]],
		"registered command parse errors return usage text without invoking the callable"
	)

	var valid_cb: Callable = func() -> String:
		return "ok"
	var empty_cb := Callable()
	var invalid_cases: Array = [
		["empty mod_id", [ "", "validname", valid_cb ]],
		["non-string mod_id", [ 7, "validname", valid_cb ]],
		["empty command name", [ "test_mod", "", valid_cb ]],
		["non-string command name", [ "test_mod", 7, valid_cb ]],
		["command name with space", [ "test_mod", "bad name", valid_cb ]],
		["command name with punctuation", [ "test_mod", "bad/name", valid_cb ]],
		["null callable", [ "test_mod", "validname", null ]],
		["non-callable", [ "test_mod", "validname", "nope" ]],
		["invalid Callable", [ "test_mod", "validname", empty_cb ]],
		["non-string help", [ "test_mod", "validname", valid_cb, [], 12 ]],
		["non-array args", [ "test_mod", "validname", valid_cb, "bad" ]],
		["non-dictionary arg", [ "test_mod", "validname", valid_cb, ["bad"] ]],
		["unknown arg key optional", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "string", "optional": true}],
		]],
		["missing arg name", [
			"test_mod", "validname", valid_cb, [{"type": "string"}],
		]],
		["empty arg name", [
			"test_mod", "validname", valid_cb, [{"name": "", "type": "string"}],
		]],
		["arg name with space", [
			"test_mod", "validname", valid_cb, [{"name": "bad name", "type": "string"}],
		]],
		["missing arg type", [
			"test_mod", "validname", valid_cb, [{"name": "x"}],
		]],
		["non-string arg type", [
			"test_mod", "validname", valid_cb, [{"name": "x", "type": 1}],
		]],
		["unknown arg type", [
			"test_mod", "validname", valid_cb, [{"name": "x", "type": "int"}],
		]],
		["coordinate wrong name", [
			"test_mod", "validname", valid_cb, [{"name": "pos", "type": "coordinate"}],
		]],
		["choice without choices", [
			"test_mod", "validname", valid_cb, [{"name": "x", "type": "choice"}],
		]],
		["choice empty choices", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "choice", "choices": []}],
		]],
		["choice non-array choices", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "choice", "choices": "a"}],
		]],
		["choice non-string choice", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "choice", "choices": [1]}],
		]],
		["choice empty string choice", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "choice", "choices": [""]}],
		]],
		["choice whitespace choice", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "choice", "choices": ["a b"]}],
		]],
		["choices on non-choice", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "string", "choices": ["a"]}],
		]],
		["boolean default wrong type", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "boolean", "default": "yes"}],
		]],
		["boolean default int", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "boolean", "default": 0}],
		]],
		["number default wrong type", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "number", "default": "5"}],
		]],
		["number default bool", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "number", "default": true}],
		]],
		["number default infinite", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "number", "default": INF}],
		]],
		["coordinate default wrong type", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "coordinate", "default": "~"}],
		]],
		["string default wrong type", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "string", "default": 42}],
		]],
		["pony_id default empty", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "pony_id", "default": ""}],
		]],
		["pony_id default wrong type", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "pony_id", "default": 5}],
		]],
		["choice default not in choices", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "choice", "choices": ["a"], "default": "b"}],
		]],
		["choice default wrong type", [
			"test_mod", "validname", valid_cb,
			[{"name": "x", "type": "choice", "choices": ["a"], "default": 1}],
		]],
		["required after optional", [
			"test_mod", "validname", valid_cb,
			[
				{"name": "opt", "type": "string", "default": "x"},
				{"name": "req", "type": "string"},
			],
		]],
	]
	for case: Variant in invalid_cases:
		var row: Array = case
		var label: String = str(row[0])
		var call_args: Array = row[1]
		var ok: bool = API.register_command(
			call_args[0], call_args[1], call_args[2],
			call_args[3] if call_args.size() > 3 else [],
			call_args[4] if call_args.size() > 4 else ""
		)
		_check(not ok, "api rejects: " + label)
	_check(
		COMMANDS.suggestions(entries, "/validname", fake, pos).is_empty(),
		"rejected registrations are not stored"
	)

	var valid_coords: bool = API.register_command("test_mod", "coord_ok", func(x, y, z): return x, [
		{"name": "x", "type": "coordinate", "default": 0.0},
		{"name": "y", "type": "coordinate", "default": 0.0},
		{"name": "z", "type": "coordinate", "default": 0.0},
	], "Coords.")
	_check(valid_coords, "api accepts x y z coordinate arguments with numeric defaults")
	var valid_later_optional: bool = API.register_command("test_mod", "later_opt", valid_cb, [
		{"name": "req", "type": "string"},
		{"name": "opt", "type": "string", "default": "x"},
		{"name": "flag", "type": "boolean", "default": false},
	], "Optional defaults.")
	_check(valid_later_optional, "api accepts defaults on trailing arguments only")

	var first_calls: Array = []
	var second_calls: Array = []
	var first_cb: Callable = func():
		first_calls.append(1)
		return "first"
	var second_cb: Callable = func():
		second_calls.append(1)
		return "second"
	API.register_command("test_mod", "dup", first_cb)
	API.register_command("other_mod", "DUP", second_cb)
	var dup_rows: Array = COMMANDS.suggestions(entries, "/dup", fake, pos)
	_check(
		dup_rows.size() == 1
		and str((dup_rows[0] as Dictionary).get("value", "")) == "/dup "
		and str((dup_rows[0] as Dictionary).get("hint", "")) == "other_mod",
		"re-registering a name keeps one lowercased row with the latest source hint"
	)
	var long_cb: Callable = func(): return "long"
	API.register_command("a_very_long_mod_id", "longsource", long_cb)
	var long_rows: Array = COMMANDS.suggestions(entries, "/longsource", fake, pos)
	var long_hint: String = (
		str((long_rows[0] as Dictionary).get("hint", "")) if long_rows.size() == 1 else ""
	)
	_check(
		long_hint == "a_very_lo…" and long_hint.length() <= 10,
		"source hint truncates long mod ids to 10 characters"
	)
	var dup_reply: Variant = await COMMANDS.execute(entries, "dup", fake, pos)
	_check(
		str(dup_reply) == "second" and first_calls.is_empty() and second_calls == [1],
		"re-registering replaces the prior command callable"
	)
	var choice_default_cb: Callable = func(style): return style
	API.register_command("test_mod", "style_default", choice_default_cb, [
		{"name": "style", "type": "choice", "choices": ["summer", "winter"], "default": "SUMMER"},
	], "Choice default.")
	_check(
		str(await COMMANDS.execute(entries, "style_default", fake, pos)) == "summer",
		"choice defaults are canonicalized to the declared choice"
	)

	COMMANDS._clear_registered_for_tests()
	_check(
		COMMANDS.suggestions(entries, "/greet", fake, pos).is_empty()
		and COMMANDS.suggestions(entries, "/dup", fake, pos).is_empty(),
		"private clear helper removes registered commands"
	)

	# ------------------------------------------------------------------ dispatch and override
	var dispatch := FakeConsole.new()
	var dispatch_entries: Array = COMMANDS.parse_help(HELP_TEXT, dispatch)
	dispatch.calls.clear()
	var weather_dispatch: Variant = await COMMANDS.execute(
		dispatch_entries, "weather clear", dispatch, pos
	)
	_check(
		str(weather_dispatch) == "console:weather clear"
		and dispatch.calls == ["weather clear"],
		"help-derived command dispatch forwards raw text to the console"
	)
	var exec_proxy := ExecuteProxy.new()
	exec_proxy.console = dispatch
	var proxy_entries: Array = COMMANDS.parse_help(HELP_TEXT, exec_proxy)
	var proxy_dispatch: Variant = await COMMANDS.execute(
		proxy_entries, "weather clear", exec_proxy, pos
	)
	_check(
		str(proxy_dispatch) == "proxy:console:weather clear"
		and exec_proxy.calls == ["weather clear"],
		"debug-console forwarding stays on the original console proxy"
	)
	dispatch.calls.clear()
	await COMMANDS.execute(dispatch_entries, "/spawn alpha beta", dispatch, pos)
	_check(
		dispatch.calls == ["spawn alpha beta"],
		"dispatch accepts a leading slash and preserves multi-word raw arguments"
	)
	dispatch.calls.clear()
	var unknown_reply: Variant = await COMMANDS.execute(
		dispatch_entries, "mystery one two", dispatch, pos
	)
	_check(
		str(unknown_reply) == "console:mystery one two"
		and dispatch.calls == ["mystery one two"],
		"unknown commands still go to console.execute"
	)
	_check(
		str(await COMMANDS.execute(dispatch_entries, "mystery", null, pos))
		== "No command console is available.",
		"unknown command without a console fails quietly"
	)

	var override_calls: Array = []
	var override_cb: Callable = func(kind) -> String:
		override_calls.append(kind)
		return "api:" + str(kind)
	API.register_command("test_mod", "weather", override_cb, [
		{"name": "kind", "type": "choice", "choices": ["clear", "rain"]},
	], "API weather.")
	dispatch.calls.clear()
	override_calls.clear()
	var override_reply: Variant = await COMMANDS.execute(
		dispatch_entries, "weather clear", dispatch, pos
	)
	_check(
		str(override_reply) == "api:clear"
		and override_calls == ["clear"]
		and dispatch.calls.is_empty(),
		"registered command overrides help-derived command dispatch"
	)
	_check(
		COMMANDS.is_registered("weather") and COMMANDS.is_registered("WEATHER"),
		"is_registered reports mod-registered overrides case-insensitively"
	)
	var override_rows: Array = COMMANDS.suggestions(dispatch_entries, "/wea", dispatch, pos)
	_check(
		override_rows.size() == 1
		and str((override_rows[0] as Dictionary).get("text", "")) == "/weather <clear|rain>",
		"registered command overrides help-derived suggestion usage"
	)
	var override_help: String = COMMANDS.help_text(dispatch_entries)
	_check(
		override_help.contains("weather <clear|rain> — API weather.")
		and not override_help.contains("weather <kind|next>"),
		"registered override replaces the help-derived help line"
	)
	var override_missing: Variant = await COMMANDS.execute(dispatch_entries, "weather", dispatch, pos)
	_check(
		str(override_missing).contains("Missing <clear|rain>")
		and str(override_missing).contains("Usage: /weather <clear|rain>")
		and override_calls == ["clear"]
		and dispatch.calls.is_empty(),
		"registered override parse errors stay in the API path"
	)
	COMMANDS._clear_registered_for_tests()
	_check(
		(await COMMANDS.execute(dispatch_entries, "weather clear", dispatch, pos))
		== "console:weather clear"
		and not COMMANDS.is_registered("weather"),
		"clearing registered commands restores help-derived dispatch"
	)

	# ------------------------------------------------------------------ suggestions
	var all_rows: Array = COMMANDS.suggestions(entries, "/", fake, pos)
	_check(all_rows.size() == entries.size(), "empty '/' returns every help command")
	_check(_all_kind(all_rows, "command"), "command rows are tagged command")
	_check(_all_row_keys(all_rows), "suggestion rows keep text/value/kind/hint")
	var console_hints := true
	for row: Variant in all_rows:
		if str((row as Dictionary).get("hint", "")) != "console":
			console_hints = false
	_check(console_hints, "help-derived command rows use the console source hint")
	_check(
		all_rows.size() > 0
		and str((all_rows[0] as Dictionary).get("text", "")) == "/bits [amount]"
		and str((all_rows[0] as Dictionary).get("value", "")) == "/bits ",
		"command row text is /usage and value is /name plus a space"
	)
	var wea_rows: Array = COMMANDS.suggestions(entries, "/wea", fake, pos)
	_check(
		wea_rows.size() == 1
		and str((wea_rows[0] as Dictionary).get("text", "")) == "/weather <kind|next>"
		and str((wea_rows[0] as Dictionary).get("value", "")) == "/weather "
		and _all_kind(wea_rows, "command"),
		"prefix narrows command rows"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/WE", fake, pos)) == ["/weather <kind|next>"],
		"command prefix matching is case-insensitive"
	)
	_check(
		COMMANDS.suggestions(entries, "/zz", fake, pos).is_empty(),
		"unmatched command prefix returns no rows"
	)
	_check(
		COMMANDS.suggestions(entries, "weather", fake, pos).is_empty(),
		"input without '/' returns no rows"
	)
	_check(
		COMMANDS.suggestions(entries, "", fake, pos).is_empty(),
		"empty input returns no rows"
	)
	_check(
		COMMANDS.suggestions(entries, "/season", fake, pos).size() == 1
		and _all_kind(COMMANDS.suggestions(entries, "/season", fake, pos), "command"),
		"no argument rows appear before a space"
	)

	var season_s: Array = COMMANDS.suggestions(entries, "/season s", fake, pos)
	_check(
		_texts(season_s) == ["spring", "summer"]
		and _all_kind(season_s, "argument")
		and _all_row_keys(season_s)
		and _all_values_trail_space(season_s)
		and str((season_s[0] as Dictionary).get("value", "")) == "/season spring ",
		"season prefix filters choices and completes with a trailing space"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/season S", fake, pos)) == ["spring", "summer"],
		"argument prefix matching is case-insensitive"
	)
	var season_blank: Array = COMMANDS.suggestions(entries, "/season ", fake, pos)
	_check(
		_texts(season_blank) == ["spring", "summer", "autumn", "winter", "next"]
		and season_blank.size() == 5
		and str((season_blank[0] as Dictionary).get("value", "")) == "/season spring ",
		"blank argument lists all choices"
	)
	_check(
		COMMANDS.suggestions(entries, "/season spring ", fake, pos).is_empty(),
		"position past the last argument returns no rows"
	)
	var weather_r: Array = COMMANDS.suggestions(entries, "/weather r", fake, pos)
	_check(
		_texts(weather_r) == ["rain"]
		and str((weather_r[0] as Dictionary).get("value", "")) == "/weather rain ",
		"weather suggests and completes a kind"
	)
	var weather_all := _texts(COMMANDS.suggestions(entries, "/weather ", fake, pos))
	_check(
		weather_all.has("clear") and weather_all.has("blizzard") and weather_all.has("next")
		and not weather_all.has(""),
		"weather offers KINDS plus next"
	)
	var show_t: Array = COMMANDS.suggestions(entries, "/show t", fake, pos)
	_check(
		_texts(show_t) == ["tomorrow"]
		and str((show_t[0] as Dictionary).get("value", "")) == "/show tomorrow ",
		"show suggests tomorrow"
	)
	var spawn_all: Array = COMMANDS.suggestions(entries, "/spawn ", fake, pos)
	_check(
		_texts(spawn_all) == ["alpha", "beta", "zeta"]
		and str((spawn_all[0] as Dictionary).get("value", "")) == "/spawn alpha ",
		"spawn completes sorted unique pony ids"
	)
	var spawn_be: Array = COMMANDS.suggestions(entries, "/spawn be", fake, pos)
	_check(
		_texts(spawn_be) == ["beta"]
		and str((spawn_be[0] as Dictionary).get("value", "")) == "/spawn beta ",
		"spawn filters pony ids by prefix"
	)
	_check(
		COMMANDS.suggestions(entries, "/spawn a", null, pos).is_empty(),
		"spawn without a console offers no rows"
	)
	var blank := Node.new()
	_check(
		COMMANDS.suggestions(entries, "/spawn a", blank, pos).is_empty(),
		"spawn guards a console without pony_ids"
	)
	var loc_o: Array = COMMANDS.suggestions(entries, "/locdebug o", fake, pos)
	_check(
		_texts(loc_o) == ["on", "off"]
		and str((loc_o[0] as Dictionary).get("value", "")) == "/locdebug on ",
		"locdebug prefix filters its simple help choices"
	)
	var loc_blank := _texts(COMMANDS.suggestions(entries, "/locdebug ", fake, pos))
	_check(
		loc_blank
		== ["on", "off", "boxes", "places", "regions", "spots", "life", "goals", "labels", "status"]
		and not loc_blank.has("radius N")
		and not loc_blank.has("dump [pony]"),
		"locdebug lists simple choices and skips nested/free-form ones"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/toggle ", fake, pos)) == ["true", "false"],
		"help-derived boolean completes true and false"
	)
	_check(
		COMMANDS.suggestions(entries, "/bits ", fake, pos).is_empty(),
		"help-derived number completes no fixed rows"
	)
	_check(
		COMMANDS.suggestions(entries, "/is ", fake, pos).is_empty(),
		"help-derived string completes no fixed rows"
	)
	_check(
		COMMANDS.suggestions(entries, "/unknown ", fake, pos).is_empty()
		and COMMANDS.suggestions(entries, "/unknown x", fake, pos).is_empty(),
		"unknown commands have no argument rows"
	)

	var coord_x: Array = COMMANDS.suggestions(entries, "/coords ", fake, pos)
	_check(
		_texts(coord_x) == ["~", "12.5", "~+1", "~-1"]
		and str((coord_x[0] as Dictionary).get("value", "")) == "/coords ~ ",
		"coordinate argument at the first position completes x"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/coords 1", fake, pos)) == ["12.5"],
		"coordinate completion filters by prefix"
	)
	var coord_y: Array = COMMANDS.suggestions(entries, "/coords 12.5 ", fake, pos)
	_check(
		_texts(coord_y) == ["~", "3", "~+1", "~-1"]
		and str((coord_y[0] as Dictionary).get("value", "")) == "/coords 12.5 ~ ",
		"suggestions work at the second coordinate position"
	)
	var coord_z: Array = COMMANDS.suggestions(entries, "/coords 12.5 3 ", fake, pos)
	_check(
		_texts(coord_z) == ["~", "-4", "~+1", "~-1"]
		and str((coord_z[0] as Dictionary).get("value", "")) == "/coords 12.5 3 ~ ",
		"suggestions work at the third coordinate position"
	)

	var multi_calls: Array = []
	var multi_cb: Callable = func(style, x, flag, target):
		multi_calls.append([style, x, flag, target])
		return "multi ok"
	API.register_command("test_mod", "multi", multi_cb, [
		{"name": "style", "type": "choice", "choices": ["calm", "excited"]},
		{"name": "x", "type": "coordinate"},
		{"name": "flag", "type": "boolean"},
		{"name": "target", "type": "pony_id"},
	], "Multiple arguments.")
	var multi_style: Array = COMMANDS.suggestions(entries, "/multi ", fake, pos)
	_check(
		_texts(multi_style) == ["calm", "excited"]
		and str((multi_style[0] as Dictionary).get("value", "")) == "/multi calm ",
		"registered command completes its first argument"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/multi c", fake, pos)) == ["calm"],
		"registered command filters first argument by prefix"
	)
	var multi_coord: Array = COMMANDS.suggestions(entries, "/multi calm ", fake, pos)
	_check(
		_texts(multi_coord) == ["~", "12.5", "~+1", "~-1"]
		and str((multi_coord[0] as Dictionary).get("value", "")) == "/multi calm ~ ",
		"registered command completes its second argument"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/multi calm ~", fake, pos))
		== ["~", "~+1", "~-1"],
		"coordinate prefix filtering keeps tilde candidates"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/multi calm ~+", fake, pos)) == ["~+1"]
		and str(
			(
				(COMMANDS.suggestions(entries, "/multi calm ~+", fake, pos)[0] as Dictionary)
				.get("value", "")
			)
		) == "/multi calm ~+1 ",
		"coordinate candidate completes with the full preceding input"
	)
	var multi_bool: Array = COMMANDS.suggestions(entries, "/multi calm 12.5 ", fake, pos)
	_check(
		_texts(multi_bool) == ["true", "false"]
		and str((multi_bool[0] as Dictionary).get("value", "")) == "/multi calm 12.5 true ",
		"registered command completes its third argument"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/multi calm 12.5 tr", fake, pos)) == ["true"],
		"boolean prefix filtering works at a later position"
	)
	var multi_pony: Array = COMMANDS.suggestions(entries, "/multi calm 12.5 true ", fake, pos)
	_check(
		_texts(multi_pony) == ["alpha", "beta", "zeta"]
		and str((multi_pony[0] as Dictionary).get("value", ""))
		== "/multi calm 12.5 true alpha ",
		"registered command completes its fourth argument"
	)
	_check(
		_texts(COMMANDS.suggestions(entries, "/multi calm 12.5 true be", fake, pos)) == ["beta"],
		"pony_id prefix filtering works at a later position"
	)
	_check(
		COMMANDS.suggestions(entries, "/multi calm 12.5 true beta ", fake, pos).is_empty(),
		"suggestions stop after the final registered argument"
	)
	multi_calls.clear()
	var multi_reply: Variant = await COMMANDS.execute(
		entries, "multi excited 12.5 true alpha", fake, pos
	)
	_check(
		str(multi_reply) == "multi ok"
		and multi_calls == [["excited", 12.5, true, "alpha"]],
		"registered multi-argument command executes with parsed positional values"
	)
	var async_ok: bool = API.register_command("test_mod", "async_add", Callable(self, "_async_add"), [
		{"name": "a", "type": "number"},
		{"name": "b", "type": "number"},
	], "Async add.")
	var async_sum: Variant = await COMMANDS.execute(entries, "async_add 2.5 3.5", fake, pos)
	_check(
		async_ok and _number_is(async_sum, 6.0),
		"execute awaits an async registered command callable"
	)

	COMMANDS._clear_registered_for_tests()
	fake.free()
	blank.free()
	exec_proxy.free()
	dispatch.free()

	if _failures == 0:
		print("CHAT_COMMANDS_PASS")
		quit(0)
	else:
		print("[chat-commands] %d check(s) failed" % _failures)
		print("CHAT_COMMANDS_FAIL")
		quit(1)


func _async_add(a: float, b: float) -> float:
	await process_frame
	return a + b
