#!/usr/bin/env bash
# Run the manual Chat Commands lab and tee the session to ./last-run.log.
# Usage: ./lab.sh
# Godot 4.5.2 must be on PATH. DISPLAY_DRIVER=x11|wayland overrides the default.
# The lab opens a throwaway world, skips the title and opening, opens chat with "/" typed so
# the autocomplete window appears, and prints manual checking hints. The installed pack is
# moved aside for the session so the source mod (and its lab) is the one that runs.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$ROOT/../.." && pwd)"
PACKS=()

restore_packs() {
	for path in "${PACKS[@]:-}"; do
		[ -n "$path" ] || continue
		if [ -f "$path.bak" ]; then mv "$path.bak" "$path"; fi
		if [ -f "$path.sha256.bak" ]; then mv "$path.sha256.bak" "$path.sha256"; fi
	done
}
trap restore_packs EXIT INT TERM

for pack in "$HOME/.local/share/home-equestria-public/mods/chat_commands.pck" \
		"$HOME/.local/share/home-equestria-private/mods/chat_commands.pck"; do
	if [ -f "$pack" ]; then
		mv "$pack" "$pack.bak"
		if [ -f "$pack.sha256" ]; then mv "$pack.sha256" "$pack.sha256.bak"; fi
		PACKS+=("$pack")
		printf 'Stashed %s while the lab runs from source; it is restored on exit.\n' "$pack"
	fi
done

display="${DISPLAY_DRIVER:-}"
if [[ -z "$display" ]]; then
	if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then display=wayland; else display=x11; fi
fi

godot --xr-mode off \
	--display-driver "$display" \
	--path "$PROJECT_ROOT" \
	-- --mod-src chat_commands \
	--skip-title \
	--world-id chat_commands_lab \
	--lab res://mods/chat_commands/tools/lab.gd \
	--season=summer \
	2>&1 | tee "$ROOT/last-run.log"
