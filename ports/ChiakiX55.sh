#!/bin/sh
set -eu

PORT_DIR="/storage/roms/ports/chiaki-x55"
CONFIG="/storage/.config/chiaki/chiaki.conf"

if [ ! -x "$PORT_DIR/chiaki" ]; then
	echo "Chiaki X55 is not installed in $PORT_DIR" >&2
	exit 1
fi
if [ ! -r "$CONFIG" ]; then
	echo "Chiaki config is missing: $CONFIG" >&2
	exit 1
fi

export CHIAKI_CONFIG="$CONFIG"
cd "$PORT_DIR"
if ./chiaki stream --fullscreen; then
	exit 0
else
	rc=$?
fi

# Exit code 1 covers decoder initialization failures. Keep the app usable if a
# future ROCKNIX image changes the V4L2 Request driver or FFmpeg support.
if [ "$rc" -eq 1 ] && grep -q '^decoder = v4l2request$' "$CONFIG"; then
	echo "V4L2 Request decoder failed; retrying with software decoding" >&2
	exec ./chiaki stream --fullscreen --decoder software
fi
exit "$rc"
