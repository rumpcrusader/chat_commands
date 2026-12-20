#!/usr/bin/env bash
# Build one standalone Chat Commands pack.
#
#   ./build.sh                  -> dist/chat_commands-<version>.pck and .sha256
#   ./build.sh --out FILE.pck   -> FILE.pck
#
# The pack contains only the runtime tree listed by scripts/build_manifest.py: mod.json,
# changelog.txt and the mod scripts. Tests, tools, CI, docs and build output never ship.
# Godot 4.5.2, python3 and git must be on PATH. The packer verifies the packed files against
# the manifest, writes mod.built.json and a .sha256 beside the pack, and removes the pack if
# the check fails.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT=""

while [ "$#" -gt 0 ]; do
	case "$1" in
		--out)
			if [ "$#" -lt 2 ]; then echo "--out needs a file path." >&2; exit 1; fi
			OUT="$2"
			shift 2
			;;
		-h|--help)
			sed -n '2,13p' "$0"
			exit 0
			;;
		*)
			echo "Unknown argument: $1" >&2
			exit 1
			;;
	esac
done

for tool in godot python3 git; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "$tool is needed on PATH." >&2
		exit 1
	fi
done
if ! godot --version | grep -q '^4\.5\.2'; then
	echo "Godot 4.5.2 is required, found $(godot --version | head -1)." >&2
	exit 1
fi
if [ ! -f "$ROOT/mod.json" ] || [ ! -f "$ROOT/changelog.txt" ]; then
	echo "Expected mod.json and changelog.txt beside build.sh." >&2
	exit 1
fi

ID="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1], encoding="utf-8"))["id"])' "$ROOT/mod.json")"
VERSION="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1], encoding="utf-8"))["version"])' "$ROOT/mod.json")"
if ! [[ "$ID" =~ ^[a-z0-9_]{1,40}$ ]]; then
	echo "mod.json id is not a valid mod id: $ID" >&2
	exit 1
fi
if [ -z "$VERSION" ]; then
	echo "mod.json version is empty." >&2
	exit 1
fi

if [ -z "$OUT" ]; then OUT="$ROOT/dist/$ID-$VERSION.pck"; fi
mkdir -p "$(dirname "$OUT")"

STAGE="$(mktemp -d)"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

MOD="$STAGE/mods/$ID"
mkdir -p "$MOD"
EXPECTED="$STAGE/expected.txt"
python3 "$ROOT/scripts/build_manifest.py" "$ROOT" > "$EXPECTED"
if [ ! -s "$EXPECTED" ]; then
	echo "scripts/build_manifest.py listed no runtime files." >&2
	exit 1
fi
while IFS= read -r path; do
	[ -n "$path" ] || continue
	mkdir -p "$MOD/$(dirname "$path")"
	cp "$ROOT/$path" "$MOD/$path"
done < "$EXPECTED"

cat > "$STAGE/project.godot" <<EOF
config_version=5

[application]

config/name="$ID build"
EOF

cp "$ROOT/tools/pack.gd" "$STAGE/pack.gd"
MOD_EXPECTED_FILES="$EXPECTED" godot --headless --path "$STAGE" --script res://pack.gd -- --out "$OUT"

echo "Copy $OUT (and its .sha256) into the game's mods folder and enable it in Settings -> Mods."
