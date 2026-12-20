extends SceneTree
## Headless checks for chat_commands argument parsing, completion, proxies and Command helpers.
##   godot --headless --xr-mode off --path ../.. --script \
##     res://mods/chat_commands/tests/test_arguments.gd

const ARGUMENT := preload("res://mods/chat_commands/argument.gd")
const COMMAND := preload("res://mods/chat_commands/command.gd")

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


class PonyIdsOnlyConsole extends Node:
	func pony_ids() -> Array:
		return ["alpha", "beta"]


class ProxyConsole extends Node:
	var console: Node

	func execute(text: String) -> String:
		return str(console.call("execute", text))


func _initialize() -> void:
	run.call_deferred()


func _check(ok: bool, text: String) -> void:
	if ok:
		print("[chat-commands] PASS ", text)
	else:
		_failures += 1
		print("[chat-commands] FAIL ", text)


func _parse_ok(result: Dictionary) -> bool:
	return bool(result.get("ok", false))


func _parse_fails(result: Dictionary) -> bool:
	return not bool(result.get("ok", true)) and not str(result.get("error", "")).is_empty()


func _number_is(value: Variant, expected: float) -> bool:
	var kind := typeof(value)
	return (kind == TYPE_FLOAT or kind == TYPE_INT) and is_equal_approx(float(value), expected)


func _int(
	name: String, type: String, default_value: Variant = null, choices: Array = []
) -> Variant:
	return ARGUMENT.new(name, type, default_value, choices)


func run() -> void:
	var fake := FakeConsole.new()
	var pos := Vector3(12.5, 3.0, -4.0)

	# ------------------------------------------------------------------ argument usage/completion
	var console := fake
	_check(ARGUMENT.usage(_int("who", ARGUMENT.STRING)) == "<who>", "string usage is required")
	_check(
		ARGUMENT.usage(_int("loud", ARGUMENT.BOOLEAN, false)) == "[loud]",
		"supplied default renders optional usage"
	)
	_check(
		ARGUMENT.usage(_int("season", ARGUMENT.CHOICE, null, ["spring", "summer"]))
		== "<spring|summer>",
		"required choice usage shows its choices"
	)
	_check(
		ARGUMENT.usage(_int("toggle", ARGUMENT.CHOICE, "off", ["on", "off"]))
		== "[on|off]",
		"optional choice usage shows choices in brackets"
	)

	_check(
		ARGUMENT.complete(_int("flag", ARGUMENT.BOOLEAN), "", console, pos) == ["true", "false"],
		"boolean completes true and false"
	)
	_check(
		ARGUMENT.complete(_int("style", ARGUMENT.CHOICE, null, ["calm", "excited"]), "", console, pos)
		== ["calm", "excited"],
		"choice completes its declared values"
	)
	_check(
		ARGUMENT.complete(_int("target", ARGUMENT.PONY_ID), "", console, pos)
		== ["alpha", "beta", "zeta"],
		"pony_id completes sorted unique pony ids"
	)
	_check(
		ARGUMENT.complete(_int("target", ARGUMENT.PONY_ID), "", null, pos).is_empty(),
		"pony_id without a console offers no rows"
	)
	_check(
		ARGUMENT.complete(_int("x", ARGUMENT.COORDINATE), "", console, pos)
		== ["~", "12.5", "~+1", "~-1"],
		"coordinate x completes tilde, current x and relative steps"
	)
	_check(
		ARGUMENT.complete(_int("y", ARGUMENT.COORDINATE), "", console, pos)
		== ["~", "3", "~+1", "~-1"],
		"coordinate y formats its current value as a number"
	)
	_check(
		ARGUMENT.complete(_int("z", ARGUMENT.COORDINATE), "", console, pos)
		== ["~", "-4", "~+1", "~-1"],
		"coordinate z uses the z axis"
	)
	_check(
		ARGUMENT.complete(_int("amount", ARGUMENT.NUMBER), "", console, pos).is_empty(),
		"number has no fixed completion candidates"
	)
	_check(
		ARGUMENT.complete(_int("word", ARGUMENT.STRING), "", console, pos).is_empty(),
		"string has no fixed completion candidates"
	)

	# ------------------------------------------------------------------ argument parse
	var bool_arg: Variant = _int("loud", ARGUMENT.BOOLEAN)
	var bool_true: Dictionary = ARGUMENT.parse(bool_arg, "TRUE", console, pos)
	var bool_false: Dictionary = ARGUMENT.parse(bool_arg, "False", console, pos)
	_check(
		_parse_ok(bool_true) and bool_true.get("value") == true,
		"boolean parse accepts case-insensitive true"
	)
	_check(
		_parse_ok(bool_false) and bool_false.get("value") == false,
		"boolean parse accepts case-insensitive false"
	)
	_check(
		_parse_fails(ARGUMENT.parse(bool_arg, "yes", console, pos)),
		"boolean parse rejects other tokens"
	)

	var number_arg: Variant = _int("amount", ARGUMENT.NUMBER)
	var parsed_number: Dictionary = ARGUMENT.parse(number_arg, "3", console, pos)
	var parsed_negative: Dictionary = ARGUMENT.parse(number_arg, "-2.5", console, pos)
	var parsed_plus: Dictionary = ARGUMENT.parse(number_arg, "+1.5", console, pos)
	var parsed_exp: Dictionary = ARGUMENT.parse(number_arg, "1e3", console, pos)
	_check(
		_parse_ok(parsed_number)
		and typeof(parsed_number.get("value")) == TYPE_FLOAT
		and _number_is(parsed_number.get("value"), 3.0),
		"number parse returns a float"
	)
	_check(
		_parse_ok(parsed_negative) and _number_is(parsed_negative.get("value"), -2.5),
		"number parse accepts negative decimals"
	)
	_check(
		_parse_ok(parsed_plus) and _number_is(parsed_plus.get("value"), 1.5),
		"number parse accepts leading plus"
	)
	_check(
		_parse_ok(parsed_exp) and _number_is(parsed_exp.get("value"), 1000.0),
		"number parse accepts scientific notation"
	)
	_check(
		_parse_fails(ARGUMENT.parse(number_arg, "abc", console, pos)),
		"number parse rejects non-numbers"
	)
	_check(
		_parse_fails(ARGUMENT.parse(number_arg, "", console, pos)),
		"number parse rejects an empty token"
	)
	_check(
		_parse_fails(ARGUMENT.parse(number_arg, "inf", console, pos)),
		"number parse rejects infinite values"
	)

	var x_arg: Variant = _int("x", ARGUMENT.COORDINATE)
	var y_arg: Variant = _int("y", ARGUMENT.COORDINATE)
	var z_arg: Variant = _int("z", ARGUMENT.COORDINATE)
	_check(
		_number_is(ARGUMENT.parse(x_arg, "5", console, pos).get("value"), 5.0),
		"coordinate parse accepts an absolute number"
	)
	_check(
		_number_is(ARGUMENT.parse(x_arg, "~", console, pos).get("value"), 12.5),
		"coordinate parse resolves bare tilde against x"
	)
	_check(
		_number_is(ARGUMENT.parse(x_arg, "~2", console, pos).get("value"), 14.5),
		"coordinate parse adds an unsigned tilde offset"
	)
	_check(
		_number_is(ARGUMENT.parse(x_arg, "~+2.5", console, pos).get("value"), 15.0),
		"coordinate parse accepts ~+N"
	)
	_check(
		_number_is(ARGUMENT.parse(x_arg, "~-2", console, pos).get("value"), 10.5),
		"coordinate parse accepts ~-N"
	)
	_check(
		_number_is(ARGUMENT.parse(y_arg, "~", console, pos).get("value"), 3.0),
		"coordinate parse resolves bare tilde against y"
	)
	_check(
		_number_is(ARGUMENT.parse(z_arg, "~+1", console, pos).get("value"), -3.0),
		"coordinate parse resolves relative offsets against z"
	)
	_check(
		_parse_fails(ARGUMENT.parse(x_arg, "~x", console, pos)),
		"coordinate parse rejects a bad tilde offset"
	)
	_check(
		_parse_fails(ARGUMENT.parse(x_arg, "here", console, pos)),
		"coordinate parse rejects non-numbers"
	)

	var string_arg: Variant = _int("word", ARGUMENT.STRING)
	_check(
		_parse_ok(ARGUMENT.parse(string_arg, "hello", console, pos))
		and str(ARGUMENT.parse(string_arg, "hello", console, pos).get("value")) == "hello",
		"string parse accepts any non-empty token"
	)
	_check(
		_parse_fails(ARGUMENT.parse(string_arg, "", console, pos)),
		"string parse rejects an empty token"
	)

	var pony_arg: Variant = _int("pony", ARGUMENT.PONY_ID)
	var pony_alpha: Dictionary = ARGUMENT.parse(pony_arg, "Alpha P", console, pos)
	_check(
		_parse_ok(pony_alpha) and str(pony_alpha.get("value")) == "alpha",
		"pony_id parse resolves to a canonical id"
	)
	_check(
		_parse_ok(ARGUMENT.parse(pony_arg, "dr whooves", console, pos))
		and str(ARGUMENT.parse(pony_arg, "dr whooves", console, pos).get("value")) == "drwhooves",
		"pony_id parse resolves names through resolve_pony"
	)
	_check(
		_parse_fails(ARGUMENT.parse(pony_arg, "nobody", console, pos)),
		"pony_id parse rejects unknown ponies"
	)
	_check(
		_parse_fails(ARGUMENT.parse(pony_arg, "alpha", null, pos)),
		"pony_id parse rejects without a console"
	)
	var pony_only := PonyIdsOnlyConsole.new()
	_check(
		_parse_ok(ARGUMENT.parse(pony_arg, "ALPHA", pony_only, pos))
		and str(ARGUMENT.parse(pony_arg, "ALPHA", pony_only, pos).get("value")) == "alpha",
		"pony_id parse falls back to pony_ids when resolve_pony is absent"
	)
	var proxy := ProxyConsole.new()
	proxy.console = fake
	_check(
		ARGUMENT.complete(_int("target", ARGUMENT.PONY_ID), "", proxy, pos)
		== ["alpha", "beta", "zeta"],
		"pony_id completes through a console proxy"
	)
	var proxy_pony: Dictionary = ARGUMENT.parse(pony_arg, "dr whooves", proxy, pos)
	_check(
		_parse_ok(proxy_pony) and str(proxy_pony.get("value")) == "drwhooves",
		"pony_id parse resolves through a console proxy"
	)

	var choice_arg: Variant = _int("style", ARGUMENT.CHOICE, null, ["calm", "excited"])
	var choice_upper: Dictionary = ARGUMENT.parse(choice_arg, "CALM", console, pos)
	_check(
		_parse_ok(choice_upper) and str(choice_upper.get("value")) == "calm",
		"choice parse matches case-insensitively and returns the canonical choice"
	)
	_check(
		_parse_fails(ARGUMENT.parse(choice_arg, "grumpy", console, pos)),
		"choice parse rejects undeclared values"
	)

	# ------------------------------------------------------------------ Command definitions
	var greet_recorded: Array = []
	var greet_callable: Callable = func(who, loud, style):
		greet_recorded.append([who, loud, style])
		return "greeted " + str(who)
	var greet_defs: Array = [
		_int("who", ARGUMENT.STRING),
		_int("loud", ARGUMENT.BOOLEAN, false),
		_int("style", ARGUMENT.CHOICE, "calm", ["calm", "excited"]),
	]
	var greet_cmd = COMMAND.new(
		"greet", greet_defs, "Greet someone.", greet_callable,
		COMMAND.usage_for("greet", greet_defs)
	)
	_check(
		str(greet_cmd.usage) == "greet <who> [loud] [calm|excited]",
		"Command.usage_for generates required, optional and choice usage"
	)
	var missing: Dictionary = COMMAND.parse(greet_cmd, "", console, pos)
	_check(
		not _parse_ok(missing)
		and str(missing.get("error", "")).contains("Usage: /greet <who> [loud] [calm|excited]"),
		"Command.parse rejects a missing required argument with usage"
	)
	var defaults_parsed: Dictionary = COMMAND.parse(greet_cmd, "alpha", console, pos)
	_check(
		_parse_ok(defaults_parsed)
		and defaults_parsed.get("values") == ["alpha", false, "calm"],
		"Command.parse fills omitted trailing defaults positionally"
	)
	var trimmed_parsed: Dictionary = COMMAND.parse(greet_cmd, "  alpha   TRUE  EXCITED ", console, pos)
	_check(
		_parse_ok(trimmed_parsed)
		and trimmed_parsed.get("values") == ["alpha", true, "excited"],
		"Command.parse splits whitespace and canonicalizes choices"
	)
	var two_parsed: Dictionary = COMMAND.parse(greet_cmd, "alpha true", console, pos)
	_check(
		_parse_ok(two_parsed) and two_parsed.get("values") == ["alpha", true, "calm"],
		"Command.parse applies a trailing default after provided arguments"
	)
	var extra: Dictionary = COMMAND.parse(greet_cmd, "alpha true calm extra", console, pos)
	_check(
		not _parse_ok(extra) and str(extra.get("error", "")).contains("Too many arguments"),
		"Command.parse rejects extra tokens"
	)
	_check(
		_parse_fails(COMMAND.parse(greet_cmd, "alpha maybe", console, pos)),
		"Command.parse reports an invalid boolean token"
	)
	_check(
		_parse_fails(COMMAND.parse(greet_cmd, "alpha true grumpy", console, pos)),
		"Command.parse reports an invalid choice token"
	)

	var optional_cmd = COMMAND.new(
		"opt", [_int("flag", ARGUMENT.BOOLEAN, true)], "Optional only.",
		func(flag): return flag, "opt [flag]"
	)
	var optional_parsed: Dictionary = COMMAND.parse(optional_cmd, "", console, pos)
	_check(
		_parse_ok(optional_parsed) and optional_parsed.get("values") == [true],
		"Command.parse accepts no tokens for an all-optional command"
	)
	var required_second = COMMAND.new(
		"pair", [_int("a", ARGUMENT.STRING), _int("b", ARGUMENT.NUMBER)], "Pair.",
		func(a, b): return str(a) + str(b), "pair <a> <b>"
	)
	_check(
		_parse_fails(COMMAND.parse(required_second, "alpha", console, pos)),
		"Command.parse rejects a missing later required argument"
	)

	greet_recorded.clear()
	var invoked: Variant = await COMMAND.invoke(greet_cmd, ["beta", true, "excited"])
	_check(
		str(invoked) == "greeted beta"
		and greet_recorded == [["beta", true, "excited"]],
		"Command.invoke calls the callable with positional values"
	)
	var async_cmd = COMMAND.new(
		"add", [_int("a", ARGUMENT.NUMBER), _int("b", ARGUMENT.NUMBER)], "Add.",
		Callable(self, "_async_add"), "add <a> <b>"
	)
	var sum: Variant = await COMMAND.invoke(async_cmd, [2.5, 3.5])
	_check(_number_is(sum, 6.0), "Command.invoke awaits an async callable result")


	fake.free()
	pony_only.free()
	proxy.free()

	if _failures == 0:
		print("CHAT_COMMANDS_ARGUMENTS_PASS")
		quit(0)
	else:
		print("[chat-commands] %d check(s) failed" % _failures)
		print("CHAT_COMMANDS_ARGUMENTS_FAIL")
		quit(1)


func _async_add(a: float, b: float) -> float:
	await process_frame
	return a + b
