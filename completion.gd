extends RefCounted
## Argument/subcommand completion traversal and suggestion-row building. No registry or UI.

const ARGUMENT := preload("res://mods/chat_commands/argument.gd")


## Traverse a command tree at the current position. Returns {"candidates": Array,
## "filter_prefix": bool}; custom handler results are already matched by the handler.
static func complete(
	command: Variant, completed: Array, current: String, console: Node, position: Vector3
) -> Dictionary:
	return _complete_command(command, completed, 0, current, console, position, [], true)


static func _complete_command(
	node: Variant,
	completed: Array,
	start: int,
	current: String,
	console: Node,
	position: Vector3,
	values: Array,
	previous_valid: bool
) -> Dictionary:
	var args: Array = node.args
	var regular_count := args.size()
	var sub_arg: Variant = null
	if regular_count > 0 and str(args[regular_count - 1].type) == ARGUMENT.SUBCOMMAND:
		sub_arg = args[regular_count - 1]
		regular_count -= 1
	var cursor := start
	var valid := previous_valid
	for i in regular_count:
		var argument: Variant = args[i]
		if cursor < completed.size():
			var parsed: Dictionary = ARGUMENT.parse(
				argument, str(completed[cursor]), console, position
			)
			if bool(parsed.get("ok", false)):
				values.append(parsed.get("value"))
			else:
				valid = false
			cursor += 1
			continue
		return _current_completion(argument, current, console, position, values, valid)
	if sub_arg == null:
		return _empty_completion()
	if cursor < completed.size():
		var child: Variant = _match_subcommand(sub_arg, str(completed[cursor]))
		if child == null:
			return _empty_completion()
		return _complete_command(
			child, completed, cursor + 1, current, console, position, values, valid
		)
	return _current_completion(sub_arg, current, console, position, values, valid)


static func _current_completion(
	argument: Variant,
	current: String,
	console: Node,
	position: Vector3,
	values: Array,
	previous_valid: bool
) -> Dictionary:
	var handler: Callable = argument.autocomplete
	if handler.is_valid():
		if not previous_valid:
			return {"candidates": [], "filter_prefix": false}
		var call_args: Array = values.duplicate()
		call_args.append(current)
		return {
			"candidates": _custom_candidates(handler.callv(call_args)),
			"filter_prefix": false,
		}
	return {
		"candidates": ARGUMENT.complete(argument, current, console, position),
		"filter_prefix": true,
	}


static func _empty_completion() -> Dictionary:
	return {"candidates": [], "filter_prefix": true}


static func _custom_candidates(raw: Variant) -> Array:
	if not raw is Array and not raw is PackedStringArray:
		return []
	var rows: Array = []
	var seen: Dictionary = {}
	for item: Variant in raw:
		if typeof(item) != TYPE_STRING and typeof(item) != TYPE_STRING_NAME:
			continue
		var candidate := str(item)
		if candidate.is_empty() or _has_whitespace(candidate) or seen.has(candidate):
			continue
		seen[candidate] = true
		rows.append(candidate)
	return rows


## Build argument suggestion rows. Built-in candidates are prefix-filtered here; custom handler
## candidates are kept as returned (order preserved, no prefix filter).
static func argument_rows(
	candidates: Array, current: String, base: String, filter_prefix: bool = true
) -> Array:
	var current_prefix := current.to_lower()
	var rows: Array = []
	var seen: Dictionary = {}
	for candidate_value: Variant in candidates:
		var candidate := str(candidate_value)
		if seen.has(candidate):
			continue
		if filter_prefix and not candidate.to_lower().begins_with(current_prefix):
			continue
		seen[candidate] = true
		rows.append({
			"text": candidate,
			"value": base + candidate + " ",
			"kind": "argument",
			"hint": "",
			"hint_color": null,
		})
	return rows


static func _match_subcommand(argument: Variant, token: String) -> Variant:
	var wanted := token.strip_edges().to_lower()
	for branch: Variant in argument.subcommands.keys():
		if str(branch).to_lower() == wanted:
			return argument.subcommands[branch]
	return null


static func _has_whitespace(text: String) -> bool:
	for i in text.length():
		var code := text.unicode_at(i)
		if code == 32 or code == 9 or code == 10 or code == 13 or code == 11 or code == 12:
			return true
	return false
