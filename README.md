# Chat Commands

Type Minecraft-style `/` commands in the normal desktop chat box. Commands come from the
game's debug console (including commands added by other mods) and from mods registered through
the Chat Commands API.

## Usage

- Press `/` during gameplay (with developer tools on) to open chat with `/` already typed and
  autocomplete showing. Pressing `/` in an already-open chat with an empty field starts a new
  command the same way; when the field has text, `/` is typed normally. You can also open chat
  as usual and type a line starting with `/`. Autocomplete only appears when the chat text starts
  with `/`.
- `Tab` or clicking completes the highlighted command or argument and adds a trailing space.
- While autocomplete is showing, `Enter` completes a highlighted command suggestion into the
  field without running it. `Enter` on an argument row (or with no suggestions) sends the typed
  command, such as `/weather clear`.
- `Up` / `Down` moves the selection; the mouse wheel scrolls the list of at most 7 visible
  suggestions. Command rows show a source hint on the right: the registering mod id (10 characters
  max) or `console` for debug-console help commands.
- `Esc` closes autocomplete first; press it again to close chat.
- Command output appears above chat. Opening the output and running any command scrolls it to
  the bottom; the mouse wheel scrolls it manually in between. Chat stays open and focused after a
  command, ready for another command or a normal message. Reopening chat clears old output.
  `/clear` empties the output panel; `/close` or `/exit` closes chat.

Examples: `/weather clear`, `/season summer`, `/spawn <pony>`, `/help`.

## Requirements and limitations

- Desktop + AI chat only (the chat box does not exist in VR or with `--no-ai`).
- Developer tools must be enabled (the same gate as the debug console, in Settings). With them
  off, `/...` is sent as ordinary chat.
- Standard console commands appear in autocomplete only when the debug console's `help` lists them; those
  commands keep their normal console behavior.
- Argument suggestions cover the game's built-in choices and typed arguments of commands
  registered through the mod API. Free-form numbers and strings are typed by hand.

## Install

Download `chat_commands-1.0.0.pck` and its `.sha256` from the release, place the `.pck` in the
game's mods folder, and enable **Chat Commands** in Settings → Mods.

## For mod authors and developers

See [`AGENTS.md`](AGENTS.md) for the architecture, command API (`api.gd`), tests, build, lab and
release workflow.
