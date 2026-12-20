extends RefCounted

const _COMMANDS := preload("res://mods/chat_commands/commands.gd")

## Public API for other mods to register chat commands with the Chat Commands mod.
##
## Add this mod as a dependency in your mod.json (the game loads dependencies first and refuses
## your mod if Chat Commands is missing or too old):
##
##     "depends": {"chat_commands": ">=0.1.0"}
##
## Preload only this file; do not reach into command.gd, argument.gd or commands.gd:
##
##     const CHAT_COMMANDS := preload("res://mods/chat_commands/api.gd")
##
##     func _ready() -> void:
##         CHAT_COMMANDS.register_command("my_mod", "wave", _wave, [
##             {"name": "target", "type": "pony_id"},
##             {"name": "loud", "type": "boolean", "default": false},
##             {
##                 "name": "style",
##                 "type": "choice",
##                 "choices": ["calm", "excited"],
##                 "default": "calm",
##             },
##         ], "Wave at a pony.")
##
##     func _wave(target: String, loud: bool, style: String) -> String:
##         return "Waved at %s (%s%s)." % [target, style, ", loud" if loud else ""]
##
## `args` is an Array of Dictionaries. Each argument dictionary has:
##   - "name": non-empty String using letters, digits or underscores. Coordinate arguments must
##     be named "x", "y" or "z".
##   - "type": one of "boolean", "number", "coordinate", "string", "pony_id" or "choice".
##   - "choices": required for "choice"; a non-empty Array of whitespace-free Strings.
##   - "default": optional. A supplied non-null value makes the argument optional and must match
##     the argument type. Omit "default" (there is no "optional" key) for a required argument;
##     required arguments cannot follow optional ones. Omitted trailing optional arguments get
##     their defaults passed positionally to the callable.
##
## Values are whitespace-delimited tokens (no quoting). Parsed values passed positionally:
##   - "boolean" -> bool ("true"/"false", case-insensitive)
##   - "number" -> float (finite decimal/scientific number)
##   - "coordinate" -> float. Accepts an absolute number, "~" (current player axis value),
##     "~N", "~+N" or "~-N" relative to the player position on the argument's x/y/z axis.
##   - "string" -> String (any non-empty token)
##   - "pony_id" -> canonical String pony id resolved through the debug console; unknown names
##     are rejected
##   - "choice" -> canonical String from "choices" (matched case-insensitively)
##
## The callable is invoked positionally with exactly one value per declared argument, e.g.
## `_wave(target, loud, style)`. It may be a normal function or a coroutine/signal waiter; the
## chat box awaits its result. A String result is shown as command output; null or an empty
## result shows "Done." (or "Command cancelled." if the world closed).
##
## Autocomplete offers true/false for boolean, the declared values for choice, sorted known pony
## ids for pony_id, "~", the current axis coordinate, "~+1" and "~-1" for coordinate, and no
## fixed candidates for number/string. Registered commands appear in suggestions and /help, and
## a registered command overrides a debug-console help command with the same name.
##
## Returns true when the definition is accepted and registered; returns false and emits a
## clear push_warning for invalid data (bad owner/name/callable/help, unknown type, bad choices,
## mismatched default, coordinate not named x/y/z, or a required argument after an optional one).
## Re-registering a name replaces the earlier registration for the rest of the session.

static func register_command(mod_id, name, callable, args = [], help = ""):
	return _COMMANDS.add_command(mod_id, name, callable, args, help)
