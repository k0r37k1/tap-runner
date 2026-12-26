# Sourced by the other scripts: sets DEVICE (override with TAP_RUNNER_DEVICE=<udid>).
DEVICE=${TAP_RUNNER_DEVICE:-}
if [ -z "$DEVICE" ]; then
  LIST=$(mktemp)
  xcrun devicectl list devices --json-output "$LIST" >/dev/null
  DEVICE=$(/usr/bin/python3 -c 'import json,sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h = d["hardwareProperties"]
    if h.get("platform") == "iOS" and h.get("reality") == "physical": print(h["udid"]); break' "$LIST")
  rm -f "$LIST"
fi
[ -n "$DEVICE" ] || { echo "Kein iPhone gefunden. Verbinde es und entsperre es." >&2; exit 1; }
