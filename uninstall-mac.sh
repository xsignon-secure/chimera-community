#!/bin/bash
# Removes Chimera from this Mac: containers, recorded events, networks, the Chimera image and ~/Chimera.
#   bash ~/Chimera/uninstall-mac.sh
set -uo pipefail
DIR="${CHIMERA_DIR:-$(cd "$(dirname "$0")" && pwd)}"
printf 'Remove Chimera and delete its recorded events? Type yes to continue: '
read -r answer </dev/tty || answer=""
[ "$answer" = yes ] || { echo "Nothing removed."; exit 1; }
cd "$DIR" || exit 1
IMG="$(grep -E '^CHIMERA_IMAGE=' .env 2>/dev/null | head -1 | cut -d= -f2-)"
docker compose -p chimera down -v
[ -n "$IMG" ] && docker image rm "$IMG" >/dev/null 2>&1
cd / && rm -rf "$DIR"
echo "Chimera was removed, with its settings and secrets."
