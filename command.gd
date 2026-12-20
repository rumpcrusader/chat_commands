extends RefCounted
## One chat command definition and its static helpers.

const ARGUMENT := preload("res://mods/chat_commands/argument.gd")

var name: String
var args: Array
var help: String
var callable: Callable
var usage: String


func _init(
	p_name: String, p_args: Array, p_help: String, p_callable: Callable, p_usage: String
) -> void:
	name = p_name
	args = p_args
	help = p_help
	callable = p_callable
	usage = p_usage


## Generated display usage without a leading slash, used for API-registered commands.
static func usage_for(p_name, p_args) -> String:
	var parts: Array = [str(p_name)]
	for argument: Variant in (p_args as Array):
		parts.append(ARGUMENT.usage(argument))
	return " ".join(parts)


## Parse raw argument text against the command's arguments. Returns
## {"ok": bool, "values": Array, "error": String}; omitted trailing defaults fill their slots.
static func parse(command, raw_args: String, console: Node, position: Vector3) -> Dictionary:
	var tokens: Array = _split_words(raw_args)
	var args: Array = command.args
	var command_usage: String = str(command.usage)
	if tokens.size() > args.size():
		return _failure("Too many arguments. Usage: /%s" % command_usage)
	var values: Array = []
	for i in tokens.size():
		var argument: Variant = args[i]
		var result: Dictionary = ARGUMENT.parse(argument, str(tokens[i]), console, position)
		if not bool(result.get("ok", false)):
			var error: String = str(result.get("error", "Invalid argument."))
			return _failure(error + " Usage: /" + command_usage)
		values.append(result.get("value"))
	for i in range(tokens.size(), args.size()):
		var argument: Variant = args[i]
		if argument.default == null:
			return _failure(
				"Missing %s. Usage: /%s" % [ARGUMENT.usage(argument), command_usage]
			)
		values.append(argument.default)
	return {"ok": true, "values": values, "error": ""}


## Call the command's callable with positional values; callers await coroutine results.
static func invoke(command, values: Array) -> Variant:
	var callback: Callable = command.callable
	return await callback.callv(values)


static func _split_words(text: String) -> Array:
	var words: Array = []
	var start := -1
	for i in text.length():
		if _is_whitespace(text.unicode_at(i)):
			if start >= 0:
				words.append(text.substr(start, i - start))
				start = -1
		elif start < 0:
			start = i
	if start >= 0:
		words.append(text.substr(start))
	return words


static func _is_whitespace(code: int) -> bool:
	return code == 32 or code == 9 or code == 10 or code == 13 or code == 11 or code == 12


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "values": [], "error": message}
