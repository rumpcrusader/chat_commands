extends RefCounted

const _COMMANDS := preload("res://mods/chat_commands/commands.gd")

## Public API for other mods to register chat commands with the Chat Commands mod.
##
## Add this mod as a dependency in your mod.json (the game loads dependencies first and refuses
## your mod if Chat Commands is missing or too old):
##
##     "depends": {"chat_commands": ">=1.0.0"}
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
##         ], "Wave at a pony.", "", false)
##
##     func _wave(target: String, loud: bool, style: String) -> String:
##         return "Waved at %s (%s%s)." % [target, style, ", loud" if loud else ""]
##
## Arguments: `mod_id`, `name`, `callable`, optional `args`, optional `help`, optional `color`,
## optional `debug_only`.
##
## `args` is an Array of Dictionaries. Each argument dictionary has:
##   - "name": non-empty String using letters, digits or underscores. Coordinate arguments must
##     be named "x", "y" or "z".
##   - "type": one of "boolean", "number", "coordinate", "string", "pony_id", "choice" or
##     "subcommand".
##   - "choices": required for "choice"; a non-empty Array of whitespace-free Strings.
##   - "default": optional. A supplied non-null value makes the argument optional and must match
##     the argument type. Omit "default" (there is no "optional" key) for a required argument;
##     required arguments cannot follow optional ones. Omitted trailing optional arguments get
##     their defaults passed positionally to the callable.
##   - "subcommands": required for "subcommand"; a Dictionary mapping branch tokens to child
##     command specifications. Each child specification has only:
##       - "callable": required valid Callable for that branch.
##       - "args": optional Array of argument dictionaries, recursively validated with the same
##         rules (default empty). A child argument list may itself end with a nested subcommand.
##   - "autocomplete": optional valid Callable for a custom autocomplete handler, allowed on
##     every argument type including nested child arguments and subcommand arguments.
##
## Subcommand argument details:
##   - The subcommand argument must be the last argument in its list. Arguments before it must
##     be required; optional/default regular arguments before a subcommand are rejected.
##   - "default" on a subcommand argument is allowed only as `""`, which means the empty branch
##     is allowed: submitting without a branch token runs the enclosing node's callable. Any
##     other default is rejected. Omit "default" for a required subcommand.
##   - Branch tokens must be non-empty, contain no whitespace, and be case-insensitively unique.
##     Declaration order is preserved for completion and help.
##   - There is no "choices" shortcut; every named branch needs its own callable.
##   - Child nodes inherit the root command's `debug_only` flag. Per-child `debug_only` keys
##     are rejected.
##   - Parsed branch tokens are case-insensitive and canonicalized to the declared token.
##   - Nested subcommands are capped at a depth of 8.
##   - A subcommand argument's usage is `[t1|t2]` with `default: ""` or `<t1|t2>` when required,
##     followed by ` …` when any child branch has arguments or nested subcommands.
##
## Example:
##
##     {
##         "name": "choice",
##         "type": "subcommand",
##         "default": "",
##         "subcommands": {
##             "choice1": {
##                 "callable": _choice1,
##                 "args": [{"name": "amount", "type": "number"}],
##             },
##             "choice2": {
##                 "callable": _choice2,
##                 "args": [
##                     {"name": "first", "type": "pony_id"},
##                     {"name": "second", "type": "pony_id"},
##                     {
##                         "name": "mode",
##                         "type": "subcommand",
##                         "default": "",
##                         "subcommands": {
##                             "show": {"callable": _show},
##                             "set": {
##                                 "callable": _set,
##                                 "args": [{"name": "value", "type": "string"}],
##                             },
##                         },
##                     },
##                 ],
##             },
##         },
##     }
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
##   - "subcommand" -> selects a child branch; the branch token itself is not passed.
##
## The callable is invoked positionally with exactly one value per declared regular argument,
## e.g. `_wave(target, loud, style)`. For a selected branch, values from ancestor nodes are
## prepended root-to-leaf followed by the selected node's own regular argument values, with
## omitted trailing defaults included. Subcommand tokens are never passed. For example,
## `/test choice2 fluttershy rarity set foo` calls the `set` callable with
## `[first, second, "foo"]`; `/test choice2 fluttershy rarity` calls `choice2` with
## `[first, second]`. A callable may be a normal function or a coroutine/signal waiter; the chat
## box awaits its result. A String result is shown as command output; null or an empty result
## shows "Done." (or "Command cancelled." if the world closed).
##
## Custom autocomplete handlers:
##   - The handler is synchronous and called as `handler.callv(values)` where `values` are the
##     positional parsed values of the regular arguments already completed before the current
##     position, followed by one final `String`: the raw text of the current argument being
##     typed (which may be empty). Values follow the same ancestor-to-current rules as command
##     callables: subcommand tokens are omitted and only already-entered arguments are passed.
##     A handler on the first argument therefore receives just the raw input String.
##   - If any earlier argument cannot be parsed, the handler is not called and no suggestions
##     are shown for that position.
##   - A handler replaces the built-in candidates for its argument; built-in candidates are not
##     computed. Return an Array (or PackedStringArray) of String candidates. Empty candidates,
##     candidates containing whitespace, non-strings and exact duplicates are ignored. Returned
##     order is preserved and the framework does NOT prefix-filter them: the handler decides
##     matching, aliases, fuzzy matching and ranking using the raw input. A non-array return or
##     invalid callable yields no suggestions.
##   - Handlers affect suggestions only. Inserting a candidate still goes through normal parsing
##     and dispatch; an invalid suggested token produces the usual parse error.
##   - Performance: the handler runs synchronously on every keystroke while typing this
##     argument. Keep it cheap: cache lookups, avoid expensive scans or allocations, and do not
##     perform blocking work.
##
## Example: `func _complete_mood(target: String, raw_input: String) -> Array` for a second
## argument after `target`; for a first argument use `func _complete_target(raw_input: String)`.
##
## Autocomplete offers true/false for boolean, the declared values for choice, sorted known pony
## ids for pony_id, "~", the current axis coordinate, "~+1" and "~-1" for coordinate, child
## branch tokens in declaration order for subcommand, and no fixed candidates for number/string.
## Completed tokens traverse the subcommand tree; at an empty branch no row is suggested and
## pressing Enter executes it if `default: ""` allows it. Registered commands appear in sorted
## suggestions and /help: builtin `/help` first, then registered mod groups ordered
## alphabetically by full `mod_id` (commands alphabetical within each group), then legacy
## debug-console commands last. A registered command overrides a debug-console help command
## with the same name; builtin `help` is reserved and cannot be overridden.
##
## `/help <command>` shows the root usage and help followed by an indented (two spaces per
## level) recursive subcommand tree listing child token + usage, `(empty)` where an empty
## branch is allowed, and nested levels further indented. Top-level `/help` stays compact with
## a trailing `…` in usage.
##
## `debug_only` defaults to true, meaning the command is visible and executable only while
## developer tools are enabled. Pass false for a public command usable in regular gameplay.
## With developer tools off, hidden commands are omitted from autocomplete and `/help`, and
## typing one shows an unknown-command message with the concise hint
## "Enable debug commands: Settings → Updates ×5." The same hint is appended to the non-debug
## `/help` listing.
##
## The optional `color` argument sets the source hint colour (a Color or HTML string like
## "#8fd3ff"); leave it empty to derive a stable colour from `mod_id`. Hint names are limited to
## 20 displayed characters.
##
## Returns true when the definition is accepted and registered; returns false and emits a
## clear push_warning for invalid data (bad owner/name/callable/help/color/debug flag, unknown
## type, bad choices, mismatched default, coordinate not named x/y/z, required argument after
## optional, invalid autocomplete handler, or invalid subcommand tree).
## Re-registering a name replaces the earlier registration for the rest of the session.
static func register_command(
	mod_id, name, callable, args = [], help = "", color = "", debug_only = true
):
	return _COMMANDS.add_command(mod_id, name, callable, args, help, color, debug_only)
