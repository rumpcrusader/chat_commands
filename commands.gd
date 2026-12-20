extends RefCounted
## Registry, help parser, completion and dispatch facade for chat_commands. No UI or node state.

const ARGUMENT := preload("res://mods/chat_commands/argument.gd")
const COMMAND := preload("res://mods/chat_commands/command.gd")
const WEATHER := preload("res://world/weather/weather.gd")
const SEASONS := ["spring", "summer", "autumn", "winter", "next"]
const _ARG_KEYS := ["name", "type", "default", "choices"]
const _NUMBER_NAMES := ["amount", "hour", "count", "seconds", "n", "number", "radius"]
const _COORDINATE_NAMES := ["x", "y", "z"]
const _HINT_MAX := 10
const _HELP_SOURCE := "console"

static var _registered: Dictionary = {}
static var _sources: Dictionary = {}


## Parse debug-console help lines (`name args — description`) into sorted Command definitions.
## Help-derived commands forward their raw argument text to the bound console when invoked.
static func parse_help(help_text: String, console: Node) -> Array:
	var groups: Dictionary = {}
	for raw_line: String in help_text.split("\n"):
		var line := raw_line.strip_edges()
		var dash := line.find(" — ")
		if dash < 0:
			continue
		var usage := line.substr(0, dash).strip_edges()
		if usage.is_empty():
			continue
		var word_end := 0
		while word_end < usage.length() and not _is_whitespace(usage.unicode_at(word_end)):
			word_end += 1
		var raw_name := usage.substr(0, word_end)
		if not _is_command_word(raw_name):
			continue
		var command_name := raw_name.to_lower()
		if not groups.has(command_name):
			groups[command_name] = {
				"name": command_name,
				"usage": usage,
				"usages": [],
				"descriptions": [],
			}
		var group: Dictionary = groups[command_name]
		var usages: Array = group.get("usages", [])
		if usages.has(usage):
			continue
		usages.append(usage)
		var description := line.substr(dash + 3).strip_edges()
		if not description.is_empty():
			var descriptions: Array = group.get("descriptions", [])
			if not descriptions.has(description):
				descriptions.append(description)
	var commands: Array = []
	for command_name: Variant in groups.keys():
		var group: Dictionary = groups[command_name]
		var usage := str(group.get("usage", ""))
		var descriptions: Array = group.get("descriptions", [])
		var help_parts := PackedStringArray()
		for description: Variant in descriptions:
			help_parts.append(str(description))
		var command_help := "\n".join(help_parts)
		var args: Array = _parse_usage_args(usage, str(command_name))
		var callback: Callable = _forward_callable(console, str(command_name))
		commands.append(COMMAND.new(str(command_name), args, command_help, callback, usage))
	commands.sort_custom(
		func(a: Variant, b: Variant) -> bool:
			return str(a.name) < str(b.name)
	)
	return commands


## Validate and register a command definition from api.gd. Returns true on acceptance.
static func add_command(mod_id, name, callable, args = [], help = "") -> bool:
	var error: String = _validate_command(mod_id, name, callable, args, help)
	if not error.is_empty():
		push_warning("chat_commands: " + error)
		return false
	var command_name := str(name).strip_edges().to_lower()
	var arg_defs: Array = []
	for spec: Variant in (args as Array):
		arg_defs.append(_argument_from_spec(spec as Dictionary))
	var callback: Callable = callable
	var command_usage: String = COMMAND.usage_for(command_name, arg_defs)
	var command: RefCounted = COMMAND.new(command_name, arg_defs, str(help), callback, command_usage)
	_registered[command_name] = command
	_sources[command_name] = str(mod_id).strip_edges()
	return true


## Completion rows for the raw chat field text. Returns [] unless the input starts with `/`.
static func suggestions(
	help_entries: Array, input: String, console: Node, position: Vector3
) -> Array:
	if not input.begins_with("/"):
		return []
	var body := input.substr(1)
	if _find_whitespace(body) < 0:
		return _command_rows(_all_commands(help_entries), body)
	var last_ws := _find_last_whitespace(body)
	var head := body.substr(0, last_ws + 1)
	var tokens := _split_words(head)
	if tokens.is_empty():
		return []
	var command_name := str(tokens[0]).to_lower()
	var current := body.substr(last_ws + 1)
	var current_prefix := current.to_lower()
	var command: Variant = _find_command(help_entries, command_name)
	if command == null:
		return []
	var args: Array = command.args
	var index := tokens.size() - 1
	if index < 0 or index >= args.size():
		return []
	var argument: Variant = args[index]
	var candidates: Array = ARGUMENT.complete(argument, current, console, position)
	var rows: Array = []
	var seen: Dictionary = {}
	var base := "/" + head
	for candidate_value: Variant in candidates:
		var candidate := str(candidate_value)
		if seen.has(candidate) or not candidate.to_lower().begins_with(current_prefix):
			continue
		seen[candidate] = true
		rows.append({
			"text": candidate,
			"value": base + candidate + " ",
			"kind": "argument",
			"hint": "",
		})
	return rows


## Execute one command line (with or without its leading slash). Registered commands parse and
## invoke their callable; help-derived commands forward raw text to the console; unknown names
## go straight to console.execute. Callers await the returned result.
static func execute(
	help_entries: Array, raw_line: String, console: Node, position: Vector3
) -> Variant:
	var line := raw_line.strip_edges()
	if line.begins_with("/"):
		line = line.substr(1).strip_edges()
	if line.is_empty():
		return ""
	var command_end := 0
	while command_end < line.length() and not _is_whitespace(line.unicode_at(command_end)):
		command_end += 1
	var command_name := line.substr(0, command_end).to_lower()
	var raw_args := line.substr(command_end).strip_edges()
	if _registered.has(command_name):
		var command: Variant = _registered[command_name]
		var parsed: Dictionary = COMMAND.parse(command, raw_args, console, position)
		if not bool(parsed.get("ok", false)):
			return str(parsed.get("error", "Invalid arguments."))
		var values: Array = parsed.get("values", [])
		return await COMMAND.invoke(command, values)
	var help_command: Variant = _find_command(help_entries, command_name)
	if help_command != null:
		return await COMMAND.invoke(help_command, [raw_args])
	if not is_instance_valid(console) or not console.has_method("execute"):
		return "No command console is available."
	return await console.call("execute", line)


## Combined command listing: help-derived definitions plus API-registered commands (registered
## commands override help-derived ones with the same name).
static func help_text(help_entries: Array) -> String:
	var lines := PackedStringArray()
	for item: Variant in _all_commands(help_entries):
		if item == null:
			continue
		var usage := str(item.usage)
		if usage.is_empty():
			continue
		var description := str(item.help)
		if description.is_empty():
			lines.append(usage)
		else:
			lines.append(usage + " — " + description)
	return "\n".join(lines)


## True when a mod-registered command with this name overrides any console command.
static func is_registered(command_name: String) -> bool:
	return _registered.has(command_name.to_lower())


static func _clear_registered_for_tests() -> void:
	_registered.clear()
	_sources.clear()


static func _validate_command(
	mod_id: Variant, name: Variant, callable: Variant, args: Variant, help: Variant
) -> String:
	if typeof(mod_id) != TYPE_STRING or str(mod_id).strip_edges().is_empty():
		return "mod_id must be a non-empty string."
	if typeof(name) != TYPE_STRING:
		return "Command name must be a string."
	var command_name := str(name).strip_edges()
	if command_name.is_empty():
		return "Command name cannot be empty."
	if not _is_command_word(command_name):
		return "Command name '%s' may only use letters, digits or underscores." % command_name
	if typeof(callable) != TYPE_CALLABLE or not (callable as Callable).is_valid():
		return "Command '%s' needs a valid callable." % command_name
	if typeof(help) != TYPE_STRING:
		return "Help for command '%s' must be a string." % command_name
	if not args is Array:
		return "Arguments for command '%s' must be an array." % command_name
	var seen_optional := false
	var index := 0
	for spec: Variant in (args as Array):
		var error: String = _validate_argument(spec, seen_optional, command_name, index)
		if not error.is_empty():
			return error
		if spec is Dictionary and (spec as Dictionary).get("default") != null:
			seen_optional = true
		index += 1
	return ""


static func _validate_argument(
	spec: Variant, seen_optional: bool, command_name: String, index: int
) -> String:
	if not spec is Dictionary:
		return "Argument %d of '/%s' must be a dictionary." % [index + 1, command_name]
	var data: Dictionary = spec
	for key: Variant in data.keys():
		if not _ARG_KEYS.has(str(key)):
			return "Argument %d of '/%s' has unknown key '%s'." % [
				index + 1, command_name, str(key)
			]
	var raw_name: Variant = data.get("name")
	if typeof(raw_name) != TYPE_STRING or str(raw_name).strip_edges().is_empty():
		return "Argument %d of '/%s' needs a non-empty string name." % [index + 1, command_name]
	var arg_name := str(raw_name).strip_edges()
	if not _is_command_word(arg_name):
		return "Argument '%s' of '/%s' may only use letters, digits or underscores." % [
			arg_name, command_name
		]
	var raw_type: Variant = data.get("type")
	if typeof(raw_type) != TYPE_STRING:
		return "Argument '%s' of '/%s' needs a string type." % [arg_name, command_name]
	var arg_type := str(raw_type)
	if not ARGUMENT.TYPES.has(arg_type):
		return "Argument '%s' of '/%s' has unknown type '%s'." % [
			arg_name, command_name, arg_type
		]
	if arg_type == ARGUMENT.COORDINATE and not _COORDINATE_NAMES.has(arg_name.to_lower()):
		return "Coordinate argument '%s' of '/%s' must be named x, y or z." % [
			arg_name, command_name
		]
	var choices: Array = []
	var has_choices: bool = data.has("choices")
	if arg_type == ARGUMENT.CHOICE:
		if not has_choices:
			return "Choice argument '%s' of '/%s' needs choices." % [arg_name, command_name]
		var raw_choices: Variant = data.get("choices")
		if not raw_choices is Array:
			return "Choices for '%s' of '/%s' must be an array." % [arg_name, command_name]
		if (raw_choices as Array).is_empty():
			return "Choices for '%s' of '/%s' cannot be empty." % [arg_name, command_name]
		for raw_choice: Variant in (raw_choices as Array):
			if typeof(raw_choice) != TYPE_STRING or str(raw_choice).strip_edges().is_empty():
				return "Choices for '%s' of '/%s' must be non-empty strings." % [
					arg_name, command_name
				]
			var choice := str(raw_choice).strip_edges()
			if _find_whitespace(choice) >= 0:
				return "Choice '%s' of '/%s' cannot contain whitespace." % [choice, command_name]
			choices.append(choice)
	elif has_choices:
		return "Argument '%s' of '/%s' is not a choice argument but has choices." % [
			arg_name, command_name
		]
	var has_default: bool = data.has("default") and data.get("default") != null
	if has_default:
		var default_value: Variant = data.get("default")
		if not _validate_default(arg_type, default_value, choices):
			return "Default for argument '%s' of '/%s' does not match type '%s'." % [
				arg_name, command_name, arg_type
			]
	if seen_optional and not has_default:
		return "Required argument '%s' of '/%s' cannot follow an optional argument." % [
			arg_name, command_name
		]
	return ""


static func _validate_default(arg_type: String, value: Variant, choices: Array) -> bool:
	match arg_type:
		ARGUMENT.BOOLEAN:
			return typeof(value) == TYPE_BOOL
		ARGUMENT.NUMBER, ARGUMENT.COORDINATE:
			if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
				return false
			return is_finite(float(value))
		ARGUMENT.STRING:
			return typeof(value) == TYPE_STRING
		ARGUMENT.PONY_ID:
			return typeof(value) == TYPE_STRING and not str(value).strip_edges().is_empty()
		ARGUMENT.CHOICE:
			if typeof(value) != TYPE_STRING:
				return false
			var wanted := str(value).to_lower()
			for choice: Variant in choices:
				if str(choice).to_lower() == wanted:
					return true
			return false
	return false


static func _argument_from_spec(spec: Dictionary) -> Variant:
	var arg_name := str(spec.get("name", "")).strip_edges()
	var arg_type := str(spec.get("type", ""))
	var default_value: Variant = spec.get("default")
	var choices: Array = []
	var raw_choices: Variant = spec.get("choices")
	if raw_choices is Array:
		for choice: Variant in (raw_choices as Array):
			choices.append(str(choice).strip_edges())
	if arg_type == ARGUMENT.CHOICE and typeof(default_value) == TYPE_STRING:
		for choice: Variant in choices:
			if str(choice).to_lower() == str(default_value).to_lower():
				default_value = choice
				break
	return ARGUMENT.new(arg_name, arg_type, default_value, choices)


static func _all_commands(help_entries: Array) -> Array:
	var commands: Array = []
	var seen: Dictionary = {}
	for key: Variant in _registered.keys():
		var command: Variant = _registered[key]
		commands.append(command)
		seen[str(command.name).to_lower()] = true
	for item: Variant in help_entries:
		if item == null:
			continue
		var command_name := str(item.name).to_lower()
		if seen.has(command_name):
			continue
		seen[command_name] = true
		commands.append(item)
	return commands


static func _find_command(help_entries: Array, command_name: String) -> Variant:
	var wanted := command_name.to_lower()
	if _registered.has(wanted):
		return _registered[wanted]
	for item: Variant in help_entries:
		if item == null:
			continue
		if str(item.name).to_lower() == wanted:
			return item
	return null


static func _forward_callable(console: Node, command_name: String) -> Callable:
	return func(raw_args: String) -> Variant:
		if not is_instance_valid(console) or not console.has_method("execute"):
			return ""
		var line: String = command_name
		var trimmed: String = raw_args.strip_edges()
		if not trimmed.is_empty():
			line += " " + trimmed
		return await console.call("execute", line)


static func _command_rows(commands: Array, prefix: String) -> Array:
	var wanted := prefix.to_lower()
	var rows: Array = []
	for item: Variant in commands:
		if item == null:
			continue
		var command_name := str(item.name)
		if not command_name.to_lower().begins_with(wanted):
			continue
		var usage := str(item.usage)
		rows.append({
			"text": "/" + usage,
			"value": "/" + command_name + " ",
			"kind": "command",
			"hint": _source_hint(command_name),
		})
	return rows


static func _source_hint(command_name: String) -> String:
	var source := str(_sources.get(command_name.to_lower(), _HELP_SOURCE))
	if source.length() > _HINT_MAX:
		return source.left(_HINT_MAX - 1) + "…"
	return source


static func _parse_usage_args(usage: String, command_name: String) -> Array:
	var args: Array = []
	var groups: Array = _extract_groups(usage)
	for index in groups.size():
		var group: Dictionary = groups[index]
		var raw := str(group.get("content", "")).strip_edges()
		if raw.is_empty():
			continue
		var arg_name := _argument_name(raw)
		var lower_name := arg_name.to_lower()
		var lower_raw := raw.to_lower()
		var simple: Array = _simple_choices(raw)
		var arg_type := ARGUMENT.STRING
		var choices: Array = []
		if _COORDINATE_NAMES.has(lower_raw):
			arg_type = ARGUMENT.COORDINATE
			arg_name = lower_raw
		elif lower_name.contains("pony"):
			arg_type = ARGUMENT.PONY_ID
		elif (
			lower_raw == "true|false"
			or (
				simple.size() == 2
				and str(simple[0]).to_lower() == "true"
				and str(simple[1]).to_lower() == "false"
			)
		):
			arg_type = ARGUMENT.BOOLEAN
		elif command_name == "weather" and index == 0:
			arg_type = ARGUMENT.CHOICE
			for kind: Variant in WEATHER.KINDS.keys():
				choices.append(str(kind))
			choices.append("next")
		elif command_name == "season" and index == 0:
			arg_type = ARGUMENT.CHOICE
			choices = SEASONS.duplicate()
		elif command_name == "show" and index == 0:
			arg_type = ARGUMENT.CHOICE
			choices = ["tomorrow"]
		elif raw.contains("|") and not simple.is_empty():
			arg_type = ARGUMENT.CHOICE
			choices = simple
		elif _NUMBER_NAMES.has(lower_name):
			arg_type = ARGUMENT.NUMBER
		args.append(ARGUMENT.new(arg_name, arg_type, null, choices))
	return args


static func _extract_groups(usage: String) -> Array:
	var groups: Array = []
	var i := 0
	while i < usage.length():
		var opener := usage.substr(i, 1)
		if opener != "<" and opener != "[":
			i += 1
			continue
		var depth := 0
		var end := i
		while end < usage.length():
			var ch := usage.substr(end, 1)
			if ch == "<" or ch == "[":
				depth += 1
			elif ch == ">" or ch == "]":
				depth -= 1
				if depth <= 0:
					break
			end += 1
		if end >= usage.length():
			break
		groups.append({"content": usage.substr(i + 1, end - i - 1)})
		i = end + 1
	return groups


static func _argument_name(raw: String) -> String:
	var head := raw.get_slice("|", 0).strip_edges()
	var end := 0
	while end < head.length() and not _is_whitespace(head.unicode_at(end)):
		end += 1
	var name := head.substr(0, end).to_lower()
	return "arg" if name.is_empty() else name


static func _simple_choices(group: String) -> Array:
	var parts: Array = []
	var depth := 0
	var start := 0
	for i in group.length():
		var ch := group.substr(i, 1)
		if ch == "<" or ch == "[":
			depth += 1
		elif ch == ">" or ch == "]":
			if depth > 0:
				depth -= 1
		elif ch == "|" and depth == 0:
			parts.append(group.substr(start, i - start))
			start = i + 1
	parts.append(group.substr(start))
	var choices: Array = []
	for raw: Variant in parts:
		var choice := str(raw).strip_edges()
		if choice.is_empty() or not _is_simple_choice(choice):
			continue
		choices.append(choice)
	return choices


static func _is_simple_choice(text: String) -> bool:
	for i in text.length():
		var code := text.unicode_at(i)
		if _is_whitespace(code):
			return false
		if code == 60 or code == 62 or code == 91 or code == 93:
			return false
	return true


static func _is_whitespace(code: int) -> bool:
	return code == 32 or code == 9 or code == 10 or code == 13 or code == 11 or code == 12


static func _is_command_word(word: String) -> bool:
	if word.is_empty():
		return false
	for i in word.length():
		var code := word.unicode_at(i)
		var is_lower := code >= 97 and code <= 122
		var is_upper := code >= 65 and code <= 90
		var is_digit := code >= 48 and code <= 57
		if not (is_lower or is_upper or is_digit or code == 95):
			return false
	return true


static func _find_whitespace(text: String) -> int:
	for i in text.length():
		if _is_whitespace(text.unicode_at(i)):
			return i
	return -1


static func _find_last_whitespace(text: String) -> int:
	for i in range(text.length() - 1, -1, -1):
		if _is_whitespace(text.unicode_at(i)):
			return i
	return -1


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
