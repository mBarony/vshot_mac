#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="$ROOT/build/VShot.app/Contents/MacOS/VShot"

if [[ ! -x "$APP_BIN" ]]; then
    echo "VShot.app não encontrado. Execute scripts/build-app.sh primeiro." >&2
    exit 1
fi

BIN_KB="$(du -k "$APP_BIN" | awk '{print $1}')"
APP_KB="$(du -sk "$ROOT/build/VShot.app" | awk '{print $1}')"
echo "Disco (binário): ${BIN_KB} KB"
echo "Disco (VShot.app): ${APP_KB} KB"

"$APP_BIN" &
PID=$!
sleep 2

if kill -0 "$PID" 2>/dev/null; then
    RSS_KB="$(ps -o rss= -p "$PID" | tr -d ' ')"
    RSS_MB="$(awk "BEGIN {printf \"%.1f\", $RSS_KB / 1024}")"
    FOOTPRINT="$(footprint -p "$PID" 2>/dev/null | grep -m1 'phys_footprint:' | sed 's/.*phys_footprint:[[:space:]]*//' || true)"
    echo "RAM parada (Physical Footprint / Activity Monitor): ${FOOTPRINT:-N/D}"
    echo "RAM parada (RSS com frameworks compartilhados): ${RSS_MB} MB"
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
else
    echo "Processo encerrou antes da medição (possível conflito de atalho ou execução headless)."
fi
