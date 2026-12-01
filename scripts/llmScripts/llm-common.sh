# shellcheck shell=bash
# Shared helpers: ONE gpt-oss-20b llama-server shared by start-opencode and
# start-opentodo. The first script to start launches it; the last one to exit
# stops it. Safe to run either script alone, or both at the same time.

MODEL_DIR="${MODEL_DIR:-$HOME/models/gguf}"
MODEL="${MODEL:-$MODEL_DIR/gpt-oss-20b-MXFP4.gguf}"
ALIAS="${ALIAS:-gpt-oss-20b}"
PORT="${PORT:-8089}"
# 0.0.0.0 so both the host (opencode) and Docker (172.20.0.1) can reach it.
HOST="${HOST:-0.0.0.0}"
# One request at a time keeps the whole context for each request.
# If you run both tools at once they simply take turns.
NP="${NP:-1}"
CTX="${CTX:-32768}"
THREADS="${THREADS:-6}"
THREADS_BATCH="${THREADS_BATCH:-10}"
# MX550 has ~2 GB VRAM: GPU off by default. Experiment with
#   GPU_ARGS="-ngl 99 --n-cpu-moe 24"   (watch nvidia-smi)
GPU_ARGS="${GPU_ARGS:--ngl 0}"
# gpt-oss reasoning effort: low | medium | high (lower = faster on CPU)
REASONING="${REASONING:-low}"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/opencode-llama"
CLIENT_DIR="$STATE_DIR/clients"
PIDFILE="$STATE_DIR/server.pid"
LOCKFILE="$STATE_DIR/lock"
LOGFILE="$STATE_DIR/$ALIAS.log"
mkdir -p "$CLIENT_DIR"

_server_healthy() { curl -sf "http://127.0.0.1:$PORT/health" >/dev/null; }
_pid_alive() { [[ -n "${1:-}" ]] && kill -0 "$1" 2>/dev/null; }

_start_server() {
  if [[ ! -f "$MODEL" ]]; then
    echo "Model not found: $MODEL" >&2
    echo "Download it with:" >&2
    echo "  hf download ggml-org/gpt-oss-20b-GGUF gpt-oss-20b-MXFP4.gguf --local-dir \"$MODEL_DIR\"" >&2
    return 1
  fi
  echo "Starting llama-server ($ALIAS) on $HOST:$PORT ..."
  # setsid: detach from the terminal's process group so Ctrl+C in one script
  # does not kill the server while the other script still needs it.
  # shellcheck disable=SC2086
  setsid llama-server \
    -m "$MODEL" --alias "$ALIAS" \
    --jinja --host "$HOST" --port "$PORT" \
    -t "$THREADS" -tb "$THREADS_BATCH" $GPU_ARGS \
    -np "$NP" -c "$CTX" -b 1024 -ub 512 \
    --cache-type-k q8_0 --cache-type-v q8_0 --flash-attn on \
    --temp 1.0 --top-p 1.0 --top-k 0 --min-p 0 \
    --chat-template-kwargs "{\"reasoning_effort\":\"$REASONING\"}" \
    > "$LOGFILE" 2>&1 < /dev/null &
  echo $! > "$PIDFILE"
}

_wait_ready() {
  local pid
  pid="$(cat "$PIDFILE" 2>/dev/null || true)"
  echo "Waiting for model to load (log: $LOGFILE) ..."
  for _ in $(seq 1 240); do
    _server_healthy && return 0
    if ! _pid_alive "$pid"; then
      echo "llama-server exited early; last log lines:" >&2
      tail -n 20 "$LOGFILE" >&2
      rm -f "$PIDFILE"
      return 1
    fi
    sleep 1
  done
  echo "Timed out waiting for llama-server." >&2
  return 1
}

# Register this script as a client and make sure the server is up.
llm_acquire() {
  exec 9>"$LOCKFILE"
  flock 9
  touch "$CLIENT_DIR/$$"
  local pid
  pid="$(cat "$PIDFILE" 2>/dev/null || true)"
  if _server_healthy; then
    echo "Reusing running llama-server on port $PORT."
  elif _pid_alive "$pid"; then
    _wait_ready || { flock -u 9; return 1; }      # another script is loading it
  else
    _start_server || { flock -u 9; return 1; }
    _wait_ready || { flock -u 9; return 1; }
  fi
  flock -u 9
}

# Unregister; stop the server only if we started it and nobody else needs it.
llm_release() {
  exec 9>"$LOCKFILE"
  flock 9
  rm -f "$CLIENT_DIR/$$"
  local live=0 f pid
  for f in "$CLIENT_DIR"/*; do
    [[ -e "$f" ]] || continue
    if _pid_alive "$(basename "$f")"; then live=1; else rm -f "$f"; fi
  done
  if (( live == 0 )) && [[ -f "$PIDFILE" ]]; then
    pid="$(cat "$PIDFILE")"
    if _pid_alive "$pid"; then
      echo "No other users left; stopping llama-server."
      kill "$pid" 2>/dev/null || true
      for _ in $(seq 1 20); do _pid_alive "$pid" || break; sleep 0.5; done
    fi
    rm -f "$PIDFILE"
  fi
  flock -u 9
}
