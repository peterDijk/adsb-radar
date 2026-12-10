#!/usr/bin/env bash
# Run adsb-radar in a window on a desktop (macOS/Linux).
# Default: real data polled from the ADS-B server at /data/aircraft.json.
#
# Usage: scripts/run-desktop.sh [build-dir] [--host HOST[:PORT]] [--fake [fake_aircraft.py options...]]
#   Server address: --host, else $ADSB_HOST (port defaults to 8080, or $ADSB_PORT).
#   --fake: use the synthetic aircraft feed instead; remaining options go to tools/fake_aircraft.py.
# Examples:
#   ADSB_HOST=192.168.1.50 scripts/run-desktop.sh
#   scripts/run-desktop.sh --host 192.168.1.50:8080
#   scripts/run-desktop.sh --fake --emergency --speedup 4
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
build="$root/build"
if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then
    build="$1"
    shift
fi

host="${ADSB_HOST:-}"
port="${ADSB_PORT:-8080}"
fake=false
while [ $# -gt 0 ]; do
    case "$1" in
        --host)
            [ $# -ge 2 ] || { echo "--host needs a value" >&2; exit 1; }
            host="$2"; shift 2 ;;
        --fake) fake=true; shift; break ;;
        *) echo "unknown option: $1 (see header of $0)" >&2; exit 1 ;;
    esac
done

if [ "${host#*:}" != "$host" ]; then
    port="${host##*:}"
    host="${host%%:*}"
fi

[ -x "$build/adsb-radar" ] || { echo "no $build/adsb-radar - build first (see README)" >&2; exit 1; }

if $fake; then
    json="${TMPDIR:-/tmp}/adsb-radar-fake.json"
    source_overrides=(-e "s|^local_json *=.*|local_json = $json|")
else
    [ -n "$host" ] || { echo "no server address: pass --host HOST[:PORT] or set ADSB_HOST (or use --fake)" >&2; exit 1; }
    source_overrides=(
        -e "/^\\[network\\]/,/^\\[/{s|^host *=.*|host = $host|;s|^port *=.*|port = $port|;}"
        -e 's|^local_json *=.*|local_json =|'
    )
    echo "Polling http://$host:$port/data/aircraft.json" >&2
    curl -fsS --max-time 5 "http://$host:$port/data/aircraft.json" -o /dev/null \
        || echo "warning: could not fetch aircraft.json from $host:$port; the radar will start but stay empty until it is reachable" >&2
fi

sed -E \
    "${source_overrides[@]}" \
    -e 's|^width *=.*|width = 800|' \
    -e 's|^height *=.*|height = 480|' \
    -e 's|^fullscreen *=.*|fullscreen = false|' \
    -e 's|^show_cursor *=.*|show_cursor = true|' \
    -e 's|^video_driver *=.*|video_driver =|' \
    "$root/adsb-radar.ini" > "$build/adsb-radar-desktop.ini"

# The app only reads "<loaded-config>.local.ini" next to the generated config,
# so carry the repo's adsb-radar.local.ini over to it.
rm -f "$build/adsb-radar-desktop.local.ini"
if [ -f "$root/adsb-radar.local.ini" ]; then
    cp "$root/adsb-radar.local.ini" "$build/adsb-radar-desktop.local.ini"
fi

if $fake; then
    python3 "$root/tools/fake_aircraft.py" --out "$json" "$@" &
    feeder=$!
    trap 'kill $feeder 2>/dev/null' EXIT
    sleep 1
fi

cd "$root"   # map and font paths in the ini are relative to the repo root
"$build/adsb-radar" "$build/adsb-radar-desktop.ini"
