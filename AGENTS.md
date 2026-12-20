# chat_commands — agent and developer guide

This file is the working reference for modifying, testing, building and releasing this mod.
Player-facing usage lives in `README.md`.

## Identity and scope

- Mod id: `chat_commands`; current version and target game version are in `mod.json`.
- Adds slash `/` commands to the normal desktop chat box, autocomplete/argument
  suggestions, command history output, and a typed command registration API for other mods.
- The mod only lives under `res://mods/chat_commands/`. Never edit base-game files or other mods.
- Platform: desktop with the AI chat box (`game_player_rig.gd` creates `ChatBox` only on desktop
  when AI is enabled). VR and `--no-ai` have no chat box to attach to.
- Every command carries `debug_only`. Public commands (`debug_only = false`) work in regular
  gameplay; debug-only commands (`true`, the default) and legacy console commands are visible and
  usable only when developer tools are enabled (`world/dev_tools.gd` `enabled()`). `/`, chat
  command dispatch and autocomplete are not gated by developer mode.

## Files and responsibilities

- `mod.json`, `changelog.txt` — metadata and release notes; runtime files included in the pack.
- `api.gd` — the only file other mods preload. Exposes one untyped function:
  `register_command(mod_id, name, callable, args = [], help = "", color = "", debug_only = true)`.
  Its doc comment is the canonical API schema and contract. `color` accepts a `Color` or HTML
  colour string; empty derives a stable colour from `mod_id`. `debug_only = false` makes a
  command public in regular gameplay.
- `argument.gd` — pure `Argument` definition (`name`, `type`, `default`, `choices`,
  `subcommands`, `autocomplete`) with static `usage`, `complete`, `parse`. Types: `boolean`, `number`,
  `coordinate`, `string`, `pony_id`, `choice`, `subcommand`. Null `default` means required; a
  supplied default makes the argument optional. For `subcommand`, `subcommands` maps branch
  tokens (declaration order) to child `Command` nodes; `usage` lists `[t1|t2]` or `<t1|t2>` and
  appends ` …` when children have args/nested subcommands.
- `completion.gd` — pure argument/subcommand completion traversal and suggestion-row building.
  Tracks parsed regular values and a validity flag while walking the tree; invokes custom
  autocomplete handlers with prior parsed values plus the raw current token, normalizes their
  results without prefix filtering, and keeps built-in prefix filtering for non-handler args.
- `command.gd` — pure `Command` definition (`name`, `args`, `help`, `callable`, `usage`,
  `debug_only`) with static `usage_for`, `parse`, `invoke`. `parse` recursively walks the
  subcommand tree and returns `{ok, command, values, error}` where `values` are ancestor regular
  args root-to-leaf plus the selected node's regular args (defaults included, branch tokens
  omitted). Definitions have no validation/execution instance methods.
- `commands.gd` — registry/help-parser/suggestion-row/execution facade:
  - `parse_help(help_text, console)` turns debug-console `help` lines into help-derived
    `Command`/`Argument` definitions whose callable forwards raw argument text to the console;
    legacy commands are always `debug_only = true`;
  - `add_command(...)` validates and registers API definitions in `_registered` plus `_sources`
    and `_colors` (mod id and hint colour), including recursive subcommand validation; builtin
    `help` is reserved (`debug_only = false`) and takes precedence over mod and help-derived
    commands, while registered commands override help-derived names;
  - `suggestions(help_entries, input, console, position, include_debug_only)` produces row
    dictionaries `{"text", "value", "kind", "hint", "hint_color"}` for command and nested
    argument/subcommand positions, filtered by `include_debug_only`;
  - custom argument autocomplete: an optional `autocomplete` Callable on any argument replaces
    its built-in candidates. Completion parses preceding completed regular arguments and calls
    the handler synchronously with those values positionally (ancestor-to-current, subcommand
    tokens omitted) followed by the raw current token; earlier parse failures skip the handler.
    Handler results are normalized (string, non-empty, whitespace-free, deduplicated, order
    preserved) and NOT prefix-filtered. Handlers run on every keystroke within the argument, so
    the API warns mod authors to keep them cheap;
  - `execute_result(help_entries, raw_line, console, position, include_debug_only)` returns
    `{"ok": bool, "text": String}`; framework errors (parse/usage errors, missing/unknown/extra
    arguments, missing/unknown subcommands, hidden debug-only commands or unknown commands
    rejected in non-debug mode, `/help` usage errors, `/help` unknown/hidden commands, missing
    console, and forwarded console replies starting with "Unknown command") set `ok = false`,
    while normal callable, legacy and console replies set `ok = true`;
  - `execute(help_entries, raw_line, console, position, include_debug_only)` keeps the original
    signature/return semantics as a wrapper returning the raw reply text/value (awaiting async
    callables) for existing callers and tests;
  - `help_text(help_entries, include_debug_only)` lists visible commands sorted builtin first,
    then mod groups alphabetically by full `mod_id`, then legacy last (command names
    alphabetically within each group); in non-debug mode it appends
    `Enable debug commands: Settings → Updates ×5.`;
  - `/help <command>` shows usage, help and an indented recursive subcommand tree with `(empty)`
    markers where the empty branch is allowed.
- `overlay.gd` — display-only autocomplete and output UI attached under the chat `CanvasLayer`:
  - suggestion list shows at most 7 rows (`MAX_VISIBLE_ROWS`), scrolls, supports click/wheel.
    Refreshing rows clears selection (`_selected = -1`); the first `Down` selects row 0 and the
    first `Up` selects the last row, after which `Up`/`Down` (`move_selection`) wrap cyclically
    with `posmod` and scroll the selected row into view. Wheel scrolling never changes selection.
    `accept_tab_value` returns the selected row or the first row when nothing is selected;
  - command rows show a 20-character-max source hint on the right (`mod_id` with its chosen or
    generated colour, `builtin`, or `legacy`); command names are full opacity, untrimmed with full
    text minimum width, and argument text is clipped/ellipsized at 70% opacity;
  - output uses the single `RichTextLabel`; retained entries are `{"text": String, "error": bool}`
    rendered with `push_color`/`add_text`/`pop` so literal brackets like `[command]` and
    `[show|set]` are never parsed as BBCode. Normal output is `Color(0.96, 0.97, 0.98, 0.7)`
    (70% opacity); errors use red at 70% opacity (`Color(1.0, 0.35, 0.35, 0.7)`). `append_output`
    takes `is_error = false`; `clear_output`/`reset_session` clear entries;
  - output is capped at 12000 chars (keeps last 8000), trimming entries (and partially trimming
    the oldest kept entry if needed) then re-rendering so normal/error colours survive; scrolls to
    bottom when opened and on every append, supports manual wheel scrolling between commands;
  - panels are gap-free (`STACK_BOTTOM = -150`, separation 0), join `caption_clearance` while
    visible, and every control has `focus_mode = FOCUS_NONE` so autocomplete cannot steal typing.
- `main.gd` — mod entry and chat integration:
  - attaches with `Mods.on_node("res://world/ui/chat_box.gd", _attach_chat)`, waits for `field`;
  - replaces the chat `LineEdit` `text_submitted` handler, preserving the original for normal
    messages; own input catcher handles Esc layering and `/` regardless of developer tools;
  - caches help per debug-console instance and loads it via `await console.execute("help")`;
  - passes `DEV.enabled()` only as the `include_debug_only` filter to suggestions/execution;
  - executes via `COMMANDS.execute_result` and calls `append_output(reply, not result.ok)`; echo
    lines stay normal, while empty `/` hints, busy and no-world errors are passed with
    `is_error = true`;
  - owns focus ownership, slash insertion/opening, command submit/dispatch, output session reset
    and refocus logic.
- `tests/test_commands.gd` — headless parser/registry/completion/dispatch tests
  (`CHAT_COMMANDS_PASS`).
- `tests/test_arguments.gd` — headless Argument/Command parse/complete/validation tests
  (`CHAT_COMMANDS_ARGUMENTS_PASS`).
- `tests/test_help_hints.gd` — builtin `/help [command]` and hint colour tests
  (`CHAT_HELP_PASS`).
- `tests/test_subcommands.gd` — nested subcommand validation/parsing/completion/help tree,
  sorting, `debug_only` filtering and `execute_result` ok-flag tests
  (`CHAT_SUBCOMMANDS_PASS`).
- `tests/test_overlay.gd` — cyclic autocomplete selection, literal-bracket output rendering,
  70% output colors and cap-trimming entry flags tests (`CHAT_OVERLAY_PASS`).
- `tests/test_autocomplete.gd` — custom argument autocomplete registration, positional values,
  nested subcommands, raw input, result normalization and handler-controlled matching
  (`CHAT_AUTOCOMPLETE_PASS`).
- `tools/lab.gd`, `lab.sh` — manual lab; opens chat with `/` and exits cleanly when the world is
  left.
- `tools/pack.gd`, `scripts/build_manifest.py`, `build.sh` — manifest-verified release packer.
- `.github/workflows/build.yml` — minimal CI: build, checksum check, branch artifact or GitHub
  Release on `v*` tags.

## Runtime behavior invariants

### Chat integration and input

- `ChatBox` opens through base `_open()` and closes through base `_close()`.
- `/` while chat is closed opens chat through `_open()` when mouse is captured and no
  `LineEdit`/`TextEdit` has focus (independent of developer tools); it pre-fills `/` and refreshes
  suggestions.
- `/` while chat is open and the field is empty inserts exactly one `/`, refreshes suggestions,
  and consumes the key. With non-empty text, `/` edits normally.
- `/...` is always processed as a command; developer tools only filter `debug_only` commands.
- Chat input must stay focused while chat is open. The primary fix is
  `_reopen_chat_focused(chat)`: base `_close()` + `_open()` in the same frame, used only when the
  field is empty (after a submitted command or before inserting `/`), so it is safe for base
  `_open()` to clear the field. Never use this when the player may have typed text.
- The fallback is `_ensure_field_focus(dlg)` each `_process` tick and after operations:
  it calls `field.grab_focus()` and moves the caret to the end, without closing/reopening or
  clearing text. It refuses to steal focus from another `LineEdit`/`TextEdit`.
- Do not let autocomplete controls take focus; keep them `FOCUS_NONE` and display-only.
- Autocomplete appears only while chat is visible and `field.text` begins with `/`. It handles
  every argument position and traverses nested subcommand branches using completed tokens.
- Typing only refreshes rows with no highlighted row. `Tab` completes the selected row, or the
  first row when none is selected, without executing; clicking a row completes it without
  executing. `Enter` with a highlighted row completes that row into the field and submits the
  completed text immediately (calling the normal submit path, not emitting text_submitted
  twice). With no row highlighted, `Enter` submits the typed text unchanged.
- Esc hides autocomplete first; a second Esc reaches `chat_box.gd` and closes chat.
- `/close`, `/exit`, and `/textures` close chat through base behavior; `/textures` closes before
  executing so the texture lab owns input.

### Output and session rules

- Output is hidden and cleared when chat opens fresh (`reset_session()`); after a command in the
  current chat session it remains visible while typing ordinary text. Closing/reopening chat
  clears it again.
- `/clear` empties/hides output without delegating to the console. `/help` is a builtin command
  (`help [command]`, hint `builtin`, `debug_only = false`) that cannot be registered over by mods:
  with no arg it lists visible commands via `help_text` (sorted builtin first, mod groups by
  `mod_id`, legacy last) and appends the concise debug hint when developer tools are off; with one
  arg it shows that command's usage, help, and recursive indented subcommand tree (`(empty)` where
  allowed). `/help` argument suggestions list visible command names. `main.gd` loads help entries
  before executing `/help`.
- Every append scrolls the output to the bottom after layout; first show also scrolls to bottom.
  Manual wheel scrolling works while no new output arrives.

### Command framework and console proxying

- Definitions are data; operations are static on `Argument`/`Command`; validation is in
  `commands.gd`. Do not add `is_valid`, `legacy`, or data-bag constructors.
- Optional arguments are trailing only and represented solely by a non-null default; omitted
  trailing defaults are passed positionally to API callables.
- API validation covers non-empty mod/name/callable/help/color/bool debug flag, known types,
  choices for `choice`, default/type match, coordinate names `x`/`y`/`z`, and no required
  argument after an optional. Subcommand arguments must be last, preceded only by required
  regular args, have non-empty whitespace-free case-insensitively unique branch tokens, only
  `default: ""` (empty branch) or no default, and child specs containing only a valid required
  `callable` plus optional `args` validated recursively with a depth cap of 8. Child nodes inherit
  the root `debug_only`.
- `debug_only` defaults to true: legacy/help-derived commands always true, registered API
  commands default true unless `debug_only = false`, builtin `/help` false. With developer tools
  off, autocomplete and `/help` show only `debug_only = false` commands (plus builtin help),
  hidden command execution/`/help <cmd>` returns `No command named ...` plus
  `Enable debug commands: Settings → Updates ×5.`, and `/help` appends that same hint line.
- API callables may return a value or await; `Command.invoke` awaits and chat shows string output
  (empty/null becomes `Done.`/`Command cancelled.`). Values are positional; `string` arguments
  are single whitespace tokens (no quoting). Subcommand tokens select child nodes and are not
  passed; descendant callables receive ancestor regular values root-to-leaf plus their own,
  including defaults.
- Help-derived commands keep raw execution through the debug-console callable; do not
  schema-validate their args. Their parsed args exist for completion/usage only. They are hidden
  and not forwarded to the console when developer tools are off.
- `Settings.debug_console` can be another mod's proxy (teleport/item_spawn). Execution and help
  must go through that proxy, but `pony_id` completion/parsing must unwrap its `.console` chain to
  find `pony_ids()`/`resolve_pony()` (`Argument._pony_console`). Do not bypass proxies for
  execution; unknown/mod console commands must keep working.
- Source hints: `_sources[command_name]` stores the registering `mod_id`, `_colors[command_name]`
  stores its hint colour (validated Color/HTML, or deterministic HSV from the mod id); builtin
  help uses `builtin`, help-derived commands use `legacy`; truncate to 20 characters with `…`.
- Limits: commands absent from console `help` are not suggested unless registered via API;
  `number`/`string` have no completion candidates; coordinates require names `x`, `y`, `z`;
  help parsing is best-effort for complex usages.

## Development workflow

Run all Godot commands from the mod root or with an explicit project path:
`--path ../..` from `mods/chat_commands` points at the game project.

### Conventions

- Follow `mods/AGENTS.md` general rules: Godot 4.5.2 GDScript, tabs, snake_case,
  UPPER_SNAKE_CASE, no `class_name`, preload by `res://` path, no `.uid` files or `uid://`
  dependencies, check optional nodes/properties, no base-file edits.
- Lint config is `.gdlintrc`. `gdlint` 4.5.0 over every `.gd` file must pass.
- Keep source text and new files tracked before building; `scripts/build_manifest.py` uses
  `git ls-files --cached --others --exclude-standard`.
- Commit locally; do not push or tag unless the maintainer asks.

### Checks

```sh
# lint all GDScript
gdlint *.gd tests/*.gd tools/*.gd

# headless suites (CHAT_COMMANDS_PASS, CHAT_COMMANDS_ARGUMENTS_PASS, CHAT_HELP_PASS,
# CHAT_SUBCOMMANDS_PASS, CHAT_OVERLAY_PASS, CHAT_AUTOCOMPLETE_PASS)
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_commands.gd
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_arguments.gd
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_help_hints.gd
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_subcommands.gd
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_overlay.gd
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_autocomplete.gd

# manifest list
python3 scripts/build_manifest.py .

# pack (default: dist/chat_commands-<version>.pck + .sha256)
./build.sh
./build.sh --out /tmp/chat_commands.pck
```

- `build.sh` stages `mod.json`, `changelog.txt` and the runtime `.gd` files listed by the
  manifest, runs `tools/pack.gd`, verifies packed files equal manifest + `mod.built.json`, writes
  `.sha256`, and removes the pack on failure. Dev files never ship.
- `lab.sh` stashes installed `chat_commands.pck` from the public/private mods folders while
  running from `--mod-src`, then restores it. Leaving the lab world exits the process cleanly.
- If an installed `chat_commands.pck` shadows source edits, use `lab.sh` or move the pack aside.
- Restart the game after rebuilding/reinstalling the pack so it loads the new source.

### Manual checks worth repeating

- `/` from gameplay opens chat focused with autocomplete even with developer tools off.
- Submit a command with Enter: output appears, chat stays focused, `/` starts another command
  and immediate typing works.
- `/help` long output scrolls to bottom when opened and after every subsequent command; wheel
  scrolling works between commands.
- `/help` ordering is builtin `/help` first, mod groups by mod id, legacy commands last; command
  names stay visible for rows with arguments (e.g. `/help [command]`, `/bits [amount]`).
- Autocomplete caps at 7 visible rows, shows source hints, and completes nested subcommand
  branches. Typing leaves no row highlighted; first Down selects the first row, first Up selects
  the last, and later Up/Down wrap and scroll the selected row into view. With a row selected,
  Enter completes and runs it; with no selection, Enter runs the typed text unchanged. Tab with
  no selection completes the first row without running it.
- Non-debug gameplay: `/help` lists public commands plus the `Settings → Updates ×5` hint; a
  public `debug_only = false` command runs; a hidden debug command returns the same hint.
- Error output is red at 70% opacity while normal output and `> /cmd` echoes are 70% normal; usage
  text containing `[command]` or `[show|set]` shows literal brackets; long output trimmed past
  12000 chars keeps normal/error colours in the last 8000 chars.
- A command registered through `api.gd` validates defaults/args/subcommands and appears in
  `/help`, with `/help <cmd>` showing its recursive tree.
- A custom `autocomplete` handler on an argument receives prior parsed values then the raw token;
  suggestions update per keystroke, fuzzy/unnamed candidates are kept as returned, and a handler
  is silent after an earlier invalid argument.

## Release and CI

- Version `1.0.0` is in `mod.json`; `changelog.txt` starts with `v1.0.0`.
- Bump `mod.json.version` and prepend a `vX.Y.Z` changelog section for a release.
- Push the commit to the default branch and push an annotated tag `vX.Y.Z`. The minimal
  `.github/workflows/build.yml` builds on pushes/PRs/manual runs, uploads the pack as an artifact
  for branch builds, and on `v*` tags creates a GitHub Release with `dist/*.pck`,
  `dist/*.pck.sha256`, and generated release notes.
- No store/index publishing, no CI lint/test/release-metadata jobs; run the local checks before
  tagging.
