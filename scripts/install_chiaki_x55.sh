#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${1:-}"
if [ -z "$HOST" ]; then
	echo "Usage: $0 <X55-IP>" >&2
	exit 2
fi
if [ ! -x "$ROOT/out/chiaki" ]; then
	echo "Missing $ROOT/out/chiaki; run the build script first" >&2
	exit 1
fi

ssh "root@$HOST" 'mkdir -p /storage/roms/ports/chiaki-x55 /storage/.config/chiaki'
scp "$ROOT/out/chiaki" "root@$HOST:/tmp/chiaki-x55-binary"
scp "$ROOT/ports/ChiakiX55.sh" "root@$HOST:/tmp/ChiakiX55.sh"
ssh "root@$HOST" 'sh -s' <<'REMOTE'
set -eu
install -m 0755 /tmp/chiaki-x55-binary /storage/roms/ports/chiaki-x55/chiaki
install -m 0755 /tmp/ChiakiX55.sh /storage/roms/ports/ChiakiX55.sh
rm -f /tmp/chiaki-x55-binary /tmp/ChiakiX55.sh

PORTS=/storage/roms/ports
GAMELIST="$PORTS/gamelist.xml"
if [ ! -f "$GAMELIST" ]; then
	printf '<gameList>\n</gameList>\n' > "$GAMELIST"
fi
if ! grep -Fq '<path>./ChiakiX55.sh</path>' "$GAMELIST"; then
	[ -e "$GAMELIST.bak.chiaki" ] || cp -p "$GAMELIST" "$GAMELIST.bak.chiaki"
	cat > /tmp/chiaki-x55-entry.xml <<'ENTRY'
  <game>
    <path>./ChiakiX55.sh</path>
    <name>Chiaki X55</name>
    <desc>PlayStation 4 Remote Play on the Powkiddy X55.</desc>
    <genre>Remote Play</genre>
  </game>
ENTRY
	awk 'BEGIN { added=0 } /<\/gameList>/ && !added { while ((getline line < "/tmp/chiaki-x55-entry.xml") > 0) print line; close("/tmp/chiaki-x55-entry.xml"); added=1 } { print } END { if (!added) exit 2 }' "$GAMELIST" > /tmp/gamelist.xml.chiaki
	cat /tmp/gamelist.xml.chiaki > "$GAMELIST"
	rm -f /tmp/chiaki-x55-entry.xml /tmp/gamelist.xml.chiaki
fi

echo "Installed Chiaki X55. Existing pairing config was left untouched."
ls -l /storage/roms/ports/ChiakiX55.sh /storage/roms/ports/chiaki-x55/chiaki
REMOTE
