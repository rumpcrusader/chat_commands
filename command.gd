extends RefCounted
## One chat command definition and its static helpers.

const ARGUMENT := preload("res://mods/chat_commands/argument.gd")

var name: String
var args: Array
var help: String
var callable: Callable
var usage: String
var debug_only: bool


func _init(
	p_name: String,
	p_args: Array,
	p_help: String,
	p_callable: Callable,
	p_usage: String,
	p_debug_only: bool = true
) -> void:
	name = p_name
	args = p_args
	help = p_help
	callable = p_callable
	usage = p_usage
	debug_only = p_debug_only


## Generated display usage without a leading slash, used for API-registered commands.
static func usage_for(p_name, p_args) -> String:
	var parts: Array = [str(p_name)]
	for argument: Variant in (p_args as Array):
		parts.append(ARGUMENT.usage(argument))
	return " ".join(parts)


## Parse raw argument text against the command tree. Returns
## {"ok": bool, "command": selected node, "values": Array, "error": String}; regular values
## from ancestor nodes are prepended root-to-leaf, defaults included, and subcommand tokens
## are not passed. Omitted trailing defaults fill their slots.
static func parse(command, raw_args: String, console: Node, position: Vector3) -> Dictionary:
	var tokens: Array = _split_words(raw_args)
	return _parse_node(command, tokens, 0, [], command, console, position)


static func _parse_node(
	node: Variant,
	tokens: Array,
	start: int,
	ancestor_values: Array,
	root: Variant,
	console: Node,
	position: Vector3
) -> Dictionary:
	var index := start
	var values: Array = ancestor_values.duplicate()
	var root_usage: String = str(root.usage)
	var args: Array = node.args
	var regular_count: int = args.size()
	var sub_arg: Variant = null
	if regular_count > 0 and str(args[regular_count - 1].type) == ARGUMENT.SUBCOMMAND:
		sub_arg = args[regular_count - 1]
		regular_count -= 1
	for i in regular_count:
		var argument: Variant = args[i]
		if index < tokens.size():
			var result: Dictionary = ARGUMENT.parse(
				argument, str(tokens[index]), console, position
			)
			if not bool(result.get("ok", false)):
				var error: String = str(result.get("error", "Invalid argument."))
				return _failure(error + " Usage: /" + root_usage)
			values.append(result.get("value"))
			index += 1
		elif argument.default == null:
			return _failure(
				"Missing %s. Usage: /%s" % [ARGUMENT.usage(argument), root_usage]
			)
		else:
			values.append(argument.default)
	if sub_arg == null:
		if index < tokens.size():
			return _failure("Too many arguments. Usage: /%s" % root_usage)
		return _success(node, values)
	if index < tokens.size():
		var child: Variant = _match_subcommand(sub_arg, str(tokens[index]))
		if child == null:
			var names: Array = []
			for token: Variant in sub_arg.subcommands.keys():
				names.append(str(token))
			return _failure(
				"Unknown subcommand '%s'. Expected one of %s. Usage: /%s"
				% [str(tokens[index]), ", ".join(names), root_usage]
			)
		return _parse_node(child, tokens, index + 1, values, root, console, position)
	if sub_arg.default == null or str(sub_arg.default) != "":
		return _failure(
			"Missing %s. Usage: /%s" % [ARGUMENT.usage(sub_arg), root_usage]
		)
	return _success(node, values)


static func _match_subcommand(argument: Variant, token: String) -> Variant:
	var wanted := token.strip_edges().to_lower()
	for branch: Variant in argument.subcommands.keys():
		if str(branch).to_lower() == wanted:
			return argument.subcommands[branch]
	return null


static func _success(command: Variant, values: Array) -> Dictionary:
	return {"ok": true, "command": command, "values": values, "error": ""}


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
	return {"ok": false, "command": null, "values": [], "error": message}
