#!/usr/bin/env bash
# Opt-in real host/client smoke. No live saves or remote addresses.
set -euo pipefail
GODOT=${GODOT:-godot}
cd "$(dirname "$0")/.."
bind_address='127.0.0.1'
scratch=$(mktemp -d)
host_pid=''
cleanup() {
  if [[ -n "$host_pid" ]]; then
    kill "$host_pid" || true
    wait "$host_pid" || true
  fi
  rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
export XDG_DATA_HOME="$scratch/data"
mkdir -p -- "$XDG_DATA_HOME"

"$GODOT" --headless --path . --script res://src/net/server_main.gd \
  -- "--bind=$bind_address" --port=0 > "$scratch/host.log" 2>&1 &
host_pid=$!
port=''
deadline=$((SECONDS + 10))
while (( SECONDS < deadline )); do
  port=$(sed -n 's/^WATERLINE host listening on 127\.0\.0\.1:\([0-9][0-9]*\), room .*$/\1/p' "$scratch/host.log")
  if [[ "$port" =~ ^[0-9]+$ ]]; then break; fi
  if ! kill -0 "$host_pid"; then break; fi
  sleep 0.05
done
if ! [[ "$port" =~ ^[0-9]+$ ]]; then
  cat "$scratch/host.log"
  printf 'WATERLINE process smoke: host never reported a loopback port.\n' >&2
  exit 1
fi
status=0
timeout -k 2s 45s "$GODOT" --headless --path . --script res://tests/network_process_probe.gd \
  -- "$port" > "$scratch/client.log" 2>&1 || status=$?
cat "$scratch/host.log" "$scratch/client.log"
if [[ "$status" != 0 ]] || ! kill -0 "$host_pid" \
   || grep -qE 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:' "$scratch/host.log" "$scratch/client.log" \
   || ! grep -q '^WATERLINE process smoke passed:' "$scratch/client.log"; then
  printf 'WATERLINE process smoke: host or client failed (client status %s).\n' "$status" >&2
  exit 1
fi
