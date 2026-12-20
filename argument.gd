extends RefCounted
## One chat command argument definition and its static helpers.

const BOOLEAN := "boolean"
const NUMBER := "number"
const COORDINATE := "coordinate"
const STRING := "string"
const PONY_ID := "pony_id"
const CHOICE := "choice"
const SUBCOMMAND := "subcommand"
const TYPES := [BOOLEAN, NUMBER, COORDINATE, STRING, PONY_ID, CHOICE, SUBCOMMAND]
const _CONSOLE_DEPTH := 16

var name: String
var type: String
var default: Variant
var choices: Array
var subcommands: Dictionary
var autocomplete: Callable


func _init(
	p_name: String,
	p_type: String,
	p_default: Variant = null,
	p_choices: Array = [],
	p_subcommands: Dictionary = {},
	p_autocomplete: Callable = Callable()
) -> void:
	name = p_name
	type = p_type
	default = p_default
	choices = p_choices
	subcommands = p_subcommands
	autocomplete = p_autocomplete


## Display form for one argument: <name> when required, [name] with a default; choices list
## their values for CHOICE arguments; subcommands list their branch tokens in order.
static func usage(argument) -> String:
	if argument.type == SUBCOMMAND:
		var tokens := PackedStringArray()
		var has_deeper := false
		for token: Variant in argument.subcommands.keys():
			tokens.append(str(token))
			var child: Variant = argument.subcommands[token]
			if child != null and not (child.args as Array).is_empty():
				has_deeper = true
		var branch := "|".join(tokens)
		var empty_allowed := argument.default != null and str(argument.default) == ""
		var prefix := (
			("[" + branch + "]") if empty_allowed else ("<" + branch + ">")
		)
		return prefix + (" …" if has_deeper else "")
	var body: String = str(argument.name)
	if argument.type == CHOICE and not argument.choices.is_empty():
		var parts := PackedStringArray()
		for choice: Variant in argument.choices:
			parts.append(str(choice))
		body = "|".join(parts)
	if argument.default != null:
		return "[" + body + "]"
	return "<" + body + ">"


## Fixed completion candidates for this argument, before prefix filtering.
static func complete(argument, _prefix: String, console: Node, position: Vector3) -> Array:
	match argument.type:
		BOOLEAN:
			return ["true", "false"]
		CHOICE:
			return argument.choices.duplicate()
		SUBCOMMAND:
			var tokens: Array = []
			for token: Variant in argument.subcommands.keys():
				tokens.append(str(token))
			return tokens
		PONY_ID:
			var target := _pony_console(console)
			if target == null or not target.has_method("pony_ids"):
				return []
			var raw: Variant = target.call("pony_ids")
			if not raw is Array:
				return []
			var seen: Dictionary = {}
			var ids: Array = []
			for item: Variant in (raw as Array):
				var id := str(item)
				if id.is_empty() or seen.has(id):
					continue
				seen[id] = true
				ids.append(id)
			ids.sort()
			return ids
		COORDINATE:
			var axis_value := 0.0
			match argument.name.to_lower():
				"x":
					axis_value = position.x
				"y":
					axis_value = position.y
				"z":
					axis_value = position.z
				_:
					return []
			return ["~", _format_number(axis_value), "~+1", "~-1"]
		_:
			return []


## Parse one token into this argument's value. Returns {"ok", "value", "error"}.
static func parse(argument, token: String, console: Node, position: Vector3) -> Dictionary:
	var clean := token.strip_edges()
	match argument.type:
		BOOLEAN:
			var lower := clean.to_lower()
			if lower == "true":
				return {"ok": true, "value": true, "error": ""}
			if lower == "false":
				return {"ok": true, "value": false, "error": ""}
			return _failure("Expected true or false for %s, got '%s'." % [argument.name, token])
		NUMBER:
			if not clean.is_valid_float():
				return _failure("Expected a number for %s, got '%s'." % [argument.name, token])
			var number := float(clean)
			if not is_finite(number):
				return _failure("Expected a finite number for %s, got '%s'." % [argument.name, token])
			return {"ok": true, "value": number, "error": ""}
		COORDINATE:
			return _parse_coordinate(argument, clean, token, position)
		STRING:
			if clean.is_empty():
				return _failure("Missing value for %s." % argument.name)
			return {"ok": true, "value": token, "error": ""}
		PONY_ID:
			return _parse_pony(argument, clean, token, console)
		CHOICE:
			var wanted := clean.to_lower()
			for choice: Variant in argument.choices:
				if str(choice).to_lower() == wanted:
					return {"ok": true, "value": str(choice), "error": ""}
			return _failure(
				"Expected one of %s for %s, got '%s'."
				% [", ".join(_choice_strings(argument.choices)), argument.name, token]
			)
		SUBCOMMAND:
			var branch_wanted := clean.to_lower()
			for branch: Variant in argument.subcommands.keys():
				if str(branch).to_lower() == branch_wanted:
					return {"ok": true, "value": str(branch), "error": ""}
			return _failure(
				"Expected one of %s for %s, got '%s'."
				% [
					", ".join(_choice_strings(argument.subcommands.keys())),
					argument.name,
					token,
				]
			)
	return _failure("Unknown argument type '%s'." % str(argument.type))


static func _parse_coordinate(
	argument, token: String, raw_token: String, position: Vector3
) -> Dictionary:
	var base := 0.0
	match argument.name.to_lower():
		"x":
			base = position.x
		"y":
			base = position.y
		"z":
			base = position.z
		_:
			return _failure("Coordinate argument '%s' must be named x, y or z." % argument.name)
	if token == "~":
		return {"ok": true, "value": base, "error": ""}
	if token.begins_with("~"):
		var rest := token.substr(1)
		if not rest.is_valid_float():
			return _failure(
				"Expected a coordinate for %s (number, ~, ~N, ~+N or ~-N), got '%s'."
				% [argument.name, raw_token]
			)
		var offset := float(rest)
		if not is_finite(offset):
			return _failure("Expected a finite offset for %s, got '%s'." % [argument.name, raw_token])
		return {"ok": true, "value": base + offset, "error": ""}
	if not token.is_valid_float():
		return _failure(
			"Expected a coordinate for %s (number, ~, ~N, ~+N or ~-N), got '%s'."
			% [argument.name, raw_token]
		)
	var absolute := float(token)
	if not is_finite(absolute):
		return _failure("Expected a finite coordinate for %s, got '%s'." % [argument.name, raw_token])
	return {"ok": true, "value": absolute, "error": ""}


static func _parse_pony(argument, token: String, raw_token: String, console: Node) -> Dictionary:
	var target := _pony_console(console)
	if target == null:
		return _failure("Pony lookup is unavailable for %s." % argument.name)
	var resolved := ""
	if target.has_method("resolve_pony"):
		resolved = str(target.call("resolve_pony", token))
	elif target.has_method("pony_ids"):
		var raw: Variant = target.call("pony_ids")
		if raw is Array:
			for item: Variant in (raw as Array):
				if str(item).to_lower() == token.to_lower():
					resolved = str(item)
					break
	else:
		return _failure("Pony lookup is unavailable for %s." % argument.name)
	if resolved.is_empty():
		return _failure("Unknown pony '%s'." % raw_token)
	return {"ok": true, "value": resolved, "error": ""}


## Follow console proxy wrappers (mods may expose only execute plus a console property) until a
## node that provides pony lookup is found.
static func _pony_console(console: Node) -> Node:
	var current: Variant = console
	var seen: Dictionary = {}
	for _depth in range(_CONSOLE_DEPTH):
		if not is_instance_valid(current) or not (current is Node):
			return null
		var node := current as Node
		var node_id := node.get_instance_id()
		if seen.has(node_id):
			return null
		seen[node_id] = true
		if node.has_method("pony_ids") or node.has_method("resolve_pony"):
			return node
		if not ("console" in node):
			return null
		var next: Variant = node.get("console")
		if next == null or next == node:
			return null
		current = next
	return null


static func _choice_strings(values: Array) -> Array:
	var strings: Array = []
	for value: Variant in values:
		strings.append(str(value))
	return strings


static func _format_number(value: float) -> String:
	var text := str(value)
	if text.ends_with(".0"):
		text = text.trim_suffix(".0")
	return text


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "value": null, "error": message}
