extends RefCounted

const _COMMANDS := preload("res://mods/chat_commands/commands.gd")

## Public API for other mods to register chat commands with the Chat Commands mod.
##
## Add Chat Commands as a dependency in mod.json (dependencies load first):
##     "depends": {"chat_commands": ">=1.0.0"}
## Preload only this file:
##     const CHAT_COMMANDS := preload("res://mods/chat_commands/api.gd")
##
##     CHAT_COMMANDS.register_command("my_mod", "wave", _wave, [
##         {"name": "target", "type": "pony_id"},
##         {"name": "loud", "type": "boolean", "default": false},
##         {
##             "name": "style",
##             "type": "choice",
##             "choices": ["calm", "excited"],
##             "default": "calm",
##         },
##     ], "Wave at a pony.", "", false)
##
##     func _wave(target: String, loud: bool, style: String) -> String:
##         return "Waved at %s%s in %s style." % [
##             target, " loudly" if loud else "", style
##         ]
##
## register_command(mod_id, name, callable, args = [], help = "", color = "",
## debug_only = true) accepts:
## - mod_id: non-empty String used for command grouping and the default hint colour.
## - name: command word (letters, digits, underscores); "help" is reserved.
## - callable: valid Callable invoked for the command.
## - args: optional Array of argument dictionaries (default []).
## - help: optional description String.
## - color: optional Color or HTML colour string for the source hint; empty derives a stable
##   colour from mod_id. Source hints display at most 20 characters.
## - debug_only: Boolean, default true (developer tools required). Pass false for a public
##   command usable in normal gameplay.
## Returns true when accepted; invalid definitions return false and push a warning.
## Re-registering a name replaces the previous definition for the rest of the session.
##
## Argument dictionaries:
## - "name": required word (letters, digits, underscores); coordinate arguments must be
##   named "x", "y" or "z".
## - "type": "boolean", "number", "coordinate", "string", "pony_id", "choice" or "subcommand".
## - "choices": required for "choice"; a non-empty Array of whitespace-free Strings.
## - "default": optional non-null value matching the type; omitted means required. Required
##   arguments cannot follow optional ones, and omitted trailing defaults are passed to
##   callables.
## - "autocomplete": optional custom completion Callable (see below), allowed on any type.
## - "subcommands": required for "subcommand"; a Dictionary of branch token -> child spec.
##   A child spec has only "callable" (required valid Callable) and optional "args"
##   (default []), validated recursively. Child nodes inherit the root debug_only flag.
##
## Subcommand rules:
## - Must be the last argument; arguments before it must be required.
## - "default" may only be "": it allows the empty branch, so no branch token runs the
##   enclosing node's callable. Omit "default" when a branch token is required.
## - Branch tokens are non-empty, whitespace-free and case-insensitively unique; declaration
##   order is used for completion and help. Parsing is case-insensitive and returns the
##   declared token. Nesting is capped at depth 8.
## - Usage is "[a|b]" with "default": "" or "<a|b>" otherwise, plus " …" when a child has
##   arguments or nested subcommands.
##
## Parsed values use whitespace-delimited tokens (no quoting):
## - boolean -> bool; number -> finite float; coordinate -> float accepting a number, "~"
##   (current axis value), "~N", "~+N" or "~-N"; string -> non-empty String; pony_id ->
##   canonical pony id resolved through the debug console (unknown names are rejected);
##   choice -> declared choice matched case-insensitively.
##
## Callable arguments are positional and cover every regular argument: for a branch, ancestor
## values come first root-to-leaf, then the selected node's own values, with trailing defaults
## included. Subcommand tokens are never passed. With the example tree above,
## `/test choice2 fluttershy rarity set foo` calls `_set("fluttershy", "rarity", "foo")`, and
## `/test choice2 fluttershy rarity` calls `_choice2("fluttershy", "rarity")`. Callable results
## are awaited; non-null results become output text, while null or an empty result shows
## "Done." (or "Command cancelled." if the world closed).
##
## Custom autocomplete handlers are synchronous and called with positional arguments: the
## parsed regular values entered before the current argument (ancestor-to-current, subcommand
## tokens omitted), followed by one final String containing the raw text being typed for the
## current argument (which may be empty). A handler on the first argument receives only that
## String. If an earlier argument is invalid, the handler is not called.
## - A handler replaces built-in candidates for its argument. Return an Array or
##   PackedStringArray of String candidates; empty, whitespace-containing, non-string and
##   duplicate entries are ignored. Order is preserved and candidates are not prefix-filtered,
##   so the handler controls matching, aliases and ranking. Invalid return values produce no
##   suggestions.
## - Performance: handlers run on every keystroke within their argument. Keep them cheap and
##   cache lookups.
##
## Without a handler, completion offers true/false for boolean; choices for choice; sorted
## pony ids for pony_id; "~", the current axis value, "~+1" and "~-1" for coordinate; branch
## tokens in declaration order for subcommand; and nothing for number/string. Completion
## follows selected subcommands. With "default": "", an empty branch offers no rows and Enter
## runs it.
##
## Registered commands and /help are sorted with builtin `/help` first, then mod groups by
## mod_id alphabetically (command names alphabetically within a group), then legacy console
## commands last. Registered commands override console commands of the same name; builtin
## `help` cannot be overridden. `/help <command>` shows usage, help, and an indented (two
## spaces per level) subcommand tree with `(empty)` for allowed empty branches.
##
## With developer tools off, debug_only commands are hidden from autocomplete and /help;
## running one reports an unknown command plus
## "Enable debug commands: Settings → Updates ×5." The same hint is appended to the
## non-debug /help listing.
static func register_command(
	mod_id, name, callable, args = [], help = "", color = "", debug_only = true
):
	return _COMMANDS.add_command(mod_id, name, callable, args, help, color, debug_only)
