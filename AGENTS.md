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
- All commands require developer tools (`world/dev_tools.gd` `enabled()`); otherwise `/...` is
  ordinary chat.

## Files and responsibilities

- `mod.json`, `changelog.txt` — metadata and release notes; runtime files included in the pack.
- `api.gd` — the only file other mods preload. Exposes one untyped function:
  `register_command(mod_id, name, callable, args = [], help = "")`. Its doc comment is the
  canonical API schema and contract.
- `argument.gd` — pure `Argument` definition (`name`, `type`, `default`, `choices`) with static
  `usage`, `complete`, `parse`. Types: `boolean`, `number`, `coordinate`, `string`, `pony_id`,
  `choice`. Null `default` means required; a supplied default makes the argument optional.
- `command.gd` — pure `Command` definition (`name`, `args`, `help`, `callable`, `usage`) with
  static `usage_for`, `parse`, `invoke`. Definitions have no validation/execution instance
  methods.
- `commands.gd` — registry/help-parser/completion/execution facade:
  - `parse_help(help_text, console)` turns debug-console `help` lines into help-derived
    `Command`/`Argument` definitions whose callable forwards raw argument text to the console;
  - `add_command(...)` validates and registers API definitions in `_registered` plus `_sources`
    (mod id for the row hint); registered commands override help-derived names;
  - `suggestions(...)` produces row dictionaries `{"text", "value", "kind", "hint"}` for command
    and argument positions at any argument index;
  - `execute(...)` parses/invokes registered commands, forwards help-derived commands raw to the
    console, and falls back to `console.execute` for unknown names;
  - `help_text(...)` combines registered and help-derived commands for `/help`.
- `overlay.gd` — display-only autocomplete and output UI attached under the chat `CanvasLayer`:
  - suggestion list shows at most 7 rows (`MAX_VISIBLE_ROWS`), scrolls, supports click/wheel;
  - command rows show a 10-character-max source hint on the right (`mod_id` or `console`);
  - output `RichTextLabel` is capped at 12000 chars (keeps last 8000), scrolls to bottom when
    opened and on every append, supports manual wheel scrolling between commands;
  - panels are gap-free (`STACK_BOTTOM = -150`, separation 0), join `caption_clearance` while
    visible, and every control has `focus_mode = FOCUS_NONE` so autocomplete cannot steal typing.
- `main.gd` — mod entry and chat integration:
  - attaches with `Mods.on_node("res://world/ui/chat_box.gd", _attach_chat)`, waits for `field`;
  - replaces the chat `LineEdit` `text_submitted` handler, preserving the original for normal
    messages; own input catcher handles Esc layering and `/`;
  - caches help per debug-console instance and loads it via `await console.execute("help")`;
  - owns focus ownership, slash insertion/opening, command submit/dispatch, output session reset
    and refocus logic.
- `tests/test_commands.gd` — headless parser/registry/completion/dispatch tests
  (`CHAT_COMMANDS_PASS`).
- `tests/test_arguments.gd` — headless Argument/Command parse/complete/validation tests
  (`CHAT_COMMANDS_ARGUMENTS_PASS`).
- `tools/lab.gd`, `lab.sh` — manual lab; opens chat with `/` and exits cleanly when the world is
  left.
- `tools/pack.gd`, `scripts/build_manifest.py`, `build.sh` — manifest-verified release packer.
- `.github/workflows/build.yml` — minimal CI: build, checksum check, branch artifact or GitHub
  Release on `v*` tags.

## Runtime behavior invariants

### Chat integration and input

- `ChatBox` opens through base `_open()` and closes through base `_close()`.
- `/` while chat is closed opens chat through `_open()` only when DEV is enabled, mouse is
  captured, and no `LineEdit`/`TextEdit` has focus; it pre-fills `/` and refreshes suggestions.
- `/` while chat is open and the field is empty inserts exactly one `/`, refreshes suggestions,
  and consumes the key. With non-empty text, `/` edits normally.
- Chat input must stay focused while chat is open. The primary fix is
  `_reopen_chat_focused(chat)`: base `_close()` + `_open()` in the same frame, used only when the
  field is empty (after a submitted command or before inserting `/`), so it is safe for base
  `_open()` to clear the field. Never use this when the player may have typed text.
- The fallback is `_ensure_field_focus(dlg)` each `_process` tick and after operations:
  it calls `field.grab_focus()` and moves the caret to the end, without closing/reopening or
  clearing text. It refuses to steal focus from another `LineEdit`/`TextEdit`.
- Do not let autocomplete controls take focus; keep them `FOCUS_NONE` and display-only.
- Autocomplete appears only while chat is visible, DEV is enabled, and `field.text` begins with
  `/`. It handles every argument position.
- `Enter` while a **command** row is highlighted completes it (does not execute); `Enter` on an
  **argument** row is not intercepted and submits. `Tab` and click complete either kind.
- Esc hides autocomplete first; a second Esc reaches `chat_box.gd` and closes chat.
- `/close`, `/exit`, and `/textures` close chat through base behavior; `/textures` closes before
  executing so the texture lab owns input.

### Output and session rules

- Output is hidden and cleared when chat opens fresh (`reset_session()`); after a command in the
  current chat session it remains visible while typing ordinary text. Closing/reopening chat
  clears it again.
- `/clear` empties/hides output without delegating to the console. `/help` output uses
  `COMMANDS.help_text(_help_entries)` so registered commands are listed.
- Every append scrolls the output to the bottom after layout; first show also scrolls to bottom.
  Manual wheel scrolling works while no new output arrives.

### Command framework and console proxying

- Definitions are data; operations are static on `Argument`/`Command`; validation is in
  `commands.gd`. Do not add `is_valid`, `legacy`, or data-bag constructors.
- Optional arguments are trailing only and represented solely by a non-null default; omitted
  trailing defaults are passed positionally to API callables.
- API validation covers non-empty mod/name/callable/help, known types, choices for `choice`,
  default/type match, coordinate names `x`/`y`/`z`, and no required argument after an optional.
- API callables may return a value or await; `Command.invoke` awaits and chat shows string output
  (empty/null becomes `Done.`/`Command cancelled.`). Values are positional; `string` arguments
  are single whitespace tokens (no quoting).
- Help-derived commands keep raw execution through the debug-console callable; do not
  schema-validate their args. Their parsed args exist for completion/usage only.
- `Settings.debug_console` can be another mod's proxy (teleport/item_spawn). Execution and help
  must go through that proxy, but `pony_id` completion/parsing must unwrap its `.console` chain to
  find `pony_ids()`/`resolve_pony()` (`Argument._pony_console`). Do not bypass proxies for
  execution; unknown/mod console commands must keep working.
- Source hints: `_sources[command_name]` stores the registering `mod_id`; help-derived commands
  use `console`; truncate to 10 characters with `…` when longer.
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
- Nested repo identity: `rumpcrusader <rump@example.com>`; remote
  `origin git@github-horsefucker:rumpcrusader/chat_commands.git`.
- Commit locally; do not push or tag unless the maintainer asks.

### Checks

```sh
# lint all GDScript
gdlint *.gd tests/*.gd tools/*.gd

# headless suites (pass markers: CHAT_COMMANDS_PASS, CHAT_COMMANDS_ARGUMENTS_PASS)
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_commands.gd
godot --headless --xr-mode off --path ../.. --script res://mods/chat_commands/tests/test_arguments.gd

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

- `/` from gameplay opens chat focused with autocomplete.
- Submit a command with Enter: output appears, chat stays focused, `/` starts another command
  and immediate typing works.
- `/help` long output scrolls to bottom when opened and after every subsequent command; wheel
  scrolling works between commands.
- Autocomplete caps at 7 visible rows, shows source hints, and Enter completes commands only.
- A command registered through `api.gd` validates defaults/args and appears in `/help`.

## Release and CI

- Version `1.0.0` is in `mod.json`; `changelog.txt` starts with `v1.0.0`.
- Bump `mod.json.version` and prepend a `vX.Y.Z` changelog section for a release.
- Push the commit to the default branch and push an annotated tag `vX.Y.Z`. The minimal
  `.github/workflows/build.yml` builds on pushes/PRs/manual runs, uploads the pack as an artifact
  for branch builds, and on `v*` tags creates a GitHub Release with `dist/*.pck`,
  `dist/*.pck.sha256`, and generated release notes.
- No store/index publishing, no CI lint/test/release-metadata jobs; run the local checks before
  tagging.
