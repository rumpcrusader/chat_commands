# Chat Commands

Type Minecraft-style `/` commands in the normal desktop chat box. Commands come from the
game's debug console (including commands added by other mods) and from mods registered through
the Chat Commands API.

## Usage

- Press `/` during gameplay to open chat with `/` already typed and autocomplete showing.
  Pressing `/` in an already-open chat with an empty field starts a new command the same way;
  when the field has text, `/` is typed normally. You can also open chat as usual and type a
  line starting with `/`. Autocomplete only appears when the chat text starts with `/`.
- Typing leaves autocomplete visible with no row highlighted. `Up` / `Down` highlights a row
  (the first `Down` selects the first row and the first `Up` selects the last); further movement
  wraps cyclically. The mouse wheel scrolls the list of at most 7 visible suggestions without
  selecting a row, and typing again clears the highlight.
- `Tab` completes the highlighted command or argument and adds a trailing space; when nothing is
  highlighted it completes the first row. Clicking a row also completes it. `Tab` and clicks do
  not run the command.
- With a suggestion highlighted, `Enter` completes the field with that suggestion and immediately
  runs the completed command. With no suggestion highlighted, `Enter` runs exactly what was
  typed, such as `/weather clear`.
- Command rows show a source hint on the right: the registering mod id (20 characters max, with a
  colour chosen by the mod or generated from its id), `builtin` for `/help`, or `legacy` for
  debug-console help commands. Argument text is dimmed relative to the command name.
- Commands are listed with `/help` first, then mod commands grouped by mod id alphabetically,
  then legacy debug-console commands; command names are alphabetical within each group.
- Nested subcommands complete through each branch, e.g. `/test ` offers its branch names and a
  matched branch offers its own arguments and nested branches.
- `Esc` closes autocomplete first; press it again to close chat.
- Command output appears above chat in normal text at 70% opacity. Framework errors (invalid
  usage, missing/unknown arguments or subcommands, hidden commands when developer tools are off,
  unknown commands including console-reported "Unknown command" replies, and empty `/` hints)
  appear in red at 70% opacity; command echoes and normal replies stay normal. Literal square brackets such as `[command]` and `[show|set]` in usage text display
  verbatim. Opening the output and running any command scrolls it to the bottom; the mouse wheel
  scrolls it manually in between. Chat stays open and focused after a command, ready for another
  command or a normal message. Reopening chat clears old output. `/clear` empties the output
  panel; `/close` or `/exit` closes chat.

- `/help` lists available commands; `/help <command>` shows the usage and help for that command,
  followed by an indented tree of its subcommands, including `(empty)` when submitting without a
  branch is allowed, for example `/help locdebug`. `/help` is a builtin command and cannot be
  overridden by mods.
- Mod commands can set `debug_only = false` to be usable in regular gameplay. Commands with the
  default `debug_only = true` and legacy debug-console commands are only visible and usable when
  developer tools are enabled. With developer tools off, `/help` and attempts to run hidden
  commands show the concise hint `Enable debug commands: Settings → Updates ×5.`

Examples: `/weather clear`, `/season summer`, `/spawn <pony>`, `/help`, `/help weather`.

## Requirements and limitations

- Desktop + AI chat only (the chat box does not exist in VR or with `--no-ai`).
- Developer tools control whether debug-only commands are included; `/` and public mod commands
  work without developer tools.
- Standard console commands appear in autocomplete only when the debug console's `help` lists them; those
  commands keep their normal console behavior.
- Argument suggestions cover the game's built-in choices and typed arguments of commands
  registered through the mod API. Mods may also provide custom autocomplete handlers; those run
  synchronously on every keystroke within their argument, so they should stay lightweight.
  Free-form numbers and strings are typed by hand when no handler is supplied.

## Install

Download `chat_commands-1.0.0.pck` and its `.sha256` from the release, place the `.pck` in the
game's mods folder, and enable **Chat Commands** in Settings → Mods.

## For mod authors and developers

See [`AGENTS.md`](AGENTS.md) for the architecture, command API (`api.gd`), tests, build, lab and
release workflow.
