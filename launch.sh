#!/usr/bin/env bash
# Offline GGUF launcher for macOS + Linux (bash 3.2 compatible).
# Detects OS/arch/RAM/GPU, picks the best-fitting model from ./models, and
# starts the bundled llama.cpp llama-server on http://127.0.0.1:PORT.
# Zero network access: binds to localhost and passes --offline.
set -u
DRIVE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT=8080; HOST=127.0.0.1; PREFER=general; MODEL_OVERRIDE=""; CTX=""; DRY=0; CPU_ONLY=0; LIST=0; EMBED=0; BG=0; STOP=0; STATUS=0; VISION=0; VISION_NAME=""; MMPROJ=""; EXTRA=()

usage() { cat <<U
Usage: ./launch.sh [options] [-- extra llama-server args]
  --code            prefer coder models (Qwen2.5-Coder)
  --model NAME      use a specific model (path, file name, or substring)
  --embed           serve the embeddings model (nomic-embed) instead of a chat model
  --vision [NAME]   serve a vision model from models/vision/<model>/ with its mmproj file
                    (images in the web UI / API); NAME picks a specific folder
  --ctx N           context size (default: auto by RAM)
  --port N          port (default 8080)
  --cpu             force CPU only (no GPU offload)
  --list            list models and which ones fit this machine
  --dry-run         show what would run, but do not start
  --bg              start in the background (keeps running after the terminal closes);
                    log + PID live in ~/.local/state/gguf-drive/
  --stop            stop the background server started with --bg
  --status          show whether the background server is running
U
}
while [ $# -gt 0 ]; do
  case "$1" in
    --code) PREFER=code;; --model) MODEL_OVERRIDE="$2"; shift;; --embed) EMBED=1;;
    --vision) VISION=1; case "${2:-}" in ""|-*) ;; *) VISION_NAME="$2"; shift;; esac;;
    --ctx) CTX="$2"; shift;; --port) PORT="$2"; shift;; --cpu) CPU_ONLY=1;;
    --list) LIST=1;; --dry-run) DRY=1;; --bg) BG=1;; --stop) STOP=1;; --status) STATUS=1;; -h|--help) usage; exit 0;;
    --) shift; EXTRA=("$@"); break;; *) echo "Unknown option: $1"; usage; exit 1;;
  esac; shift
done

# ---- background-server control (--stop / --status) ----
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/gguf-drive"; PIDF="$STATE/server.pid"; LOGF="$STATE/server.log"
bg_pid() {  # prints the PID only if it is still a live llama-server we started
  [ -f "$PIDF" ] || return 1
  local p; p=$(cat "$PIDF" 2>/dev/null); [ -n "$p" ] && kill -0 "$p" 2>/dev/null || return 1
  case "$(ps -p "$p" -o args= 2>/dev/null)" in *llama-server*) echo "$p";; *) return 1;; esac
}
if [ "$STATUS" = 1 ]; then
  if p=$(bg_pid); then echo "Running in the background (PID $p). Log: $LOGF"; exit 0
  else echo "No background server running."; exit 1; fi
fi
if [ "$STOP" = 1 ]; then
  if p=$(bg_pid); then
    kill "$p" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$p" 2>/dev/null || break; sleep 1; done
    kill -0 "$p" 2>/dev/null && { echo "Still running after 10 s; forcing it to stop."; kill -9 "$p" 2>/dev/null; }
    rm -f "$PIDF"; echo "Stopped."; exit 0
  else rm -f "$PIDF"; echo "No background server was running (a foreground server stops with Ctrl+C)."; exit 0; fi
fi

fsize() { stat -f%z "$1" 2>/dev/null || stat -c%s "$1" 2>/dev/null || wc -c <"$1"; }
GB=1073741824
OS="$(uname -s)"; ARCH="$(uname -m)"

# ---- hardware detection ----
if [ "$OS" = Darwin ]; then RAM=$(sysctl -n hw.memsize)
else RAM=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) * 1024 )); fi
VRAM=0; GPU=none
if command -v nvidia-smi >/dev/null 2>&1; then
  v=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | awk '{s+=$1} END{print s+0}')
  [ "${v:-0}" -gt 0 ] && { VRAM=$(( v * 1048576 )); GPU=nvidia; }
fi
if [ "$GPU" = none ] && command -v rocm-smi >/dev/null 2>&1; then
  v=$(rocm-smi --showmeminfo vram --csv 2>/dev/null | awk -F, 'NR>1 && $2+0>0 {s+=$2} END{print s+0}')
  [ "${v:-0}" -gt 0 ] && { VRAM=$v; GPU=amd; }
fi
if [ "$GPU" = none ] && [ "$OS" = Linux ]; then
  for f in /sys/class/drm/card*/device/mem_info_vram_total; do
    [ -r "$f" ] && { v=$(cat "$f"); [ "$v" -gt "$VRAM" ] && { VRAM=$v; GPU=amd; }; }
  done
fi
if [ "$OS" = Darwin ] && [ "$ARCH" = arm64 ]; then GPU=apple-unified; fi

# ---- runtime selection ----
case "$OS-$ARCH" in
  Darwin-arm64) RT=macos-arm64;;
  Darwin-x86_64) RT=macos-x64;;
  Linux-x86_64|Linux-amd64)
    RT=linux-x64
    if [ "$CPU_ONLY" = 0 ] && [ "$GPU" != none ] && [ -d "$DRIVE/runtimes/linux-x64-vulkan" ] \
       && { ls /usr/share/vulkan/icd.d/*.json >/dev/null 2>&1 || ls /etc/vulkan/icd.d/*.json >/dev/null 2>&1; }; then
      RT=linux-x64-vulkan
    fi;;
  *) echo "No bundled runtime for $OS/$ARCH. Supported: macOS arm64/x64, Linux x86_64 (Windows: launch.ps1)."; exit 1;;
esac
RTDIR="$DRIVE/runtimes/$RT"

# ---- memory budget ----
RAMGB=$(( RAM / GB ))
if [ "$RAMGB" -le 8 ]; then PCT=60; elif [ "$RAMGB" -lt 24 ]; then PCT=70; else PCT=75; fi
BUDGET=$(( RAM * PCT / 100 ))
GPUBUDGET=$(( VRAM * 90 / 100 ))
[ "$CPU_ONLY" = 1 ] && GPUBUDGET=0
need() { echo $(( $1 * 110 / 100 + GB )); }   # weights + ~10% + 1 GB KV/context

# ---- split (sharded) GGUF models: <name>-00001-of-00002.gguf + <name>-00002-of-00002.gguf ... ----
# llama.cpp loads the other shards automatically when it is given shard 00001, so only shard 00001 is a
# selectable model, and its size for fit checks is the total of all shards.
is_split() { basename "$1" | grep -Eq -- '-[0-9]{5}-of-[0-9]{5}\.gguf$'; }
is_later_shard() { is_split "$1" && ! basename "$1" | grep -Eq -- '-00001-of-[0-9]{5}\.gguf$'; }
first_shard() {  # print the shard-00001 path for any shard of a split model
  local d b; d=$(dirname "$1"); b=$(basename "$1")
  echo "$d/$(echo "$b" | sed -E 's/-[0-9]{5}-of-([0-9]{5})\.gguf$/-00001-of-\1.gguf/')"
}
model_size() {  # file size, or the combined size of all shards for a split model
  local t=0 f
  if is_split "$1"; then
    for f in "$(dirname "$1")"/$(basename "$1" | sed -E 's/-[0-9]{5}-of-([0-9]{5})\.gguf$/-?????-of-\1.gguf/'); do
      [ -f "$f" ] && t=$(( t + $(fsize "$f") ))
    done
    echo "$t"
  else fsize "$1"; fi
}

list_models() { find "$DRIVE/models" -type f -name '*.gguf' ! -name '._*' 2>/dev/null | sort; }
# Chat candidates: everything except embeddings, vision models, and mmproj projector files
chat_models() { list_models | grep -v '/embeddings/' | grep -v '/vision/' | grep -iv '/mmproj[^/]*$' | while read -r m; do is_later_shard "$m" || echo "$m"; done; }
is_mmproj() { basename "$1" | grep -qi '^mmproj'; }
# For a vision folder: print the main model (largest non-mmproj .gguf) and its mmproj file
vision_pair() {
  vm=""; vms=0; vp=""
  for f in "$1"/*.gguf; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in ._*) continue;; esac
    if is_mmproj "$f"; then vp="$f"; else fs=$(fsize "$f"); [ "$fs" -gt "$vms" ] && { vm="$f"; vms=$fs; }; fi
  done
}

if [ "$LIST" = 1 ]; then
  echo "Host: $OS $ARCH | RAM $RAMGB GB | GPU $GPU VRAM $(( VRAM / GB )) GB | RAM budget $(( BUDGET / GB )) GB | runtime $RT"
  echo "  fits  size      kind    file"
  list_models | while read -r m; do s=$(model_size "$m"); n=$(need "$s")
    fit=no; { [ "$n" -le "$BUDGET" ] || [ "$n" -le "$GPUBUDGET" ]; } && fit=yes
    kind=chat
    case "$m" in */embeddings/*) kind=embed;; */vision/*) kind=vision;; esac
    echo "$m" | grep -qi coder && kind=code
    is_mmproj "$m" && { kind=mmproj; fit=-; }
    is_later_shard "$m" && { kind=shard; fit=-; }
    printf '  %-4s %6s GB  %-7s %s\n' "$fit" "$(awk -v s="$s" 'BEGIN{printf "%.1f", s/1073741824}')" "$kind" "${m#$DRIVE/}"; done
  echo "  (vision + mmproj files are only used with --vision; embeddings only with --embed)"
  echo "  (split models: size = all shards combined; 'shard' = extra part loaded automatically with shard 00001)"
  exit 0
fi

# ---- model selection ----
MODEL=""
if [ -n "$MODEL_OVERRIDE" ]; then
  if [ -f "$MODEL_OVERRIDE" ]; then MODEL="$MODEL_OVERRIDE"
  else MODEL=$(chat_models | grep -iv '/mmproj[^/]*$' | grep -i -- "$MODEL_OVERRIDE" | head -1)
    [ -z "$MODEL" ] && MODEL=$(list_models | grep -iv '/mmproj[^/]*$' | grep -i -- "$MODEL_OVERRIDE" | head -1); fi
  if [ -n "$MODEL" ] && is_later_shard "$MODEL"; then MODEL=$(first_shard "$MODEL"); fi
  [ -z "$MODEL" ] && { echo "No model matches '$MODEL_OVERRIDE'. Try --list."; exit 1; }
  is_mmproj "$MODEL" && { echo "$MODEL is a vision projector (mmproj), not a model. Use --vision."; exit 1; }
  case "$MODEL" in */vision/*) vision_pair "$(dirname "$MODEL")"; MMPROJ="$vp";; esac
elif [ "$VISION" = 1 ]; then
  best=""; bestsize=0; small=""; smallsize=0; bestp=""; smallp=""
  for d in "$DRIVE"/models/vision/*/; do
    [ -d "$d" ] || continue; d="${d%/}"
    [ -n "$VISION_NAME" ] && ! basename "$d" | grep -qi -- "$VISION_NAME" && continue
    vision_pair "$d"; [ -n "$vm" ] && [ -n "$vp" ] || continue
    tot=$(( vms + $(fsize "$vp") )); n=$(need "$tot")
    { [ "$smallsize" = 0 ] || [ "$tot" -lt "$smallsize" ]; } && { small=$vm; smallp=$vp; smallsize=$tot; }
    { [ "$n" -le "$BUDGET" ] || [ "$n" -le "$GPUBUDGET" ]; } || continue
    [ "$tot" -gt "$bestsize" ] && { best=$vm; bestp=$vp; bestsize=$tot; }
  done
  if [ -n "$best" ]; then MODEL=$best; MMPROJ=$bestp
  else MODEL=$small; MMPROJ=$smallp; [ -n "$small" ] && echo "Note: no vision model fits the memory budget comfortably; using the smallest one (may be slow / swap)."; fi
  [ -z "$MODEL" ] && { echo "No vision model + mmproj pair found under $DRIVE/models/vision/<name>/"; exit 1; }
elif [ "$EMBED" = 1 ]; then
  MODEL=$(list_models | grep -i '/embeddings/' | head -1)
else
  best=""; bestsize=0; fb=""; fbsize=0
  for m in $(chat_models | tr '\n' ' '); do
    s=$(model_size "$m"); n=$(need "$s")
    { [ "$n" -le "$BUDGET" ] || [ "$n" -le "$GPUBUDGET" ]; } || continue
    iscode=0; echo "$m" | grep -qi coder && iscode=1
    if { [ "$PREFER" = code ] && [ $iscode = 1 ]; } || { [ "$PREFER" = general ] && [ $iscode = 0 ]; }; then
      [ "$s" -gt "$bestsize" ] && { best=$m; bestsize=$s; }
    else
      [ "$s" -gt "$fbsize" ] && { fb=$m; fbsize=$s; }
    fi
  done
  MODEL=${best:-$fb}
  if [ -z "$MODEL" ]; then  # nothing "fits": take the smallest chat model
    MODEL=$(for m in $(chat_models); do echo "$(model_size "$m") $m"; done | sort -n | head -1 | cut -d' ' -f2-)
  fi
fi
[ -z "$MODEL" ] && { echo "No .gguf models found under $DRIVE/models"; exit 1; }
MSIZE=$(model_size "$MODEL")

if [ -z "$CTX" ]; then
  if [ "$RAMGB" -le 8 ]; then CTX=4096; elif [ "$RAMGB" -lt 24 ]; then CTX=8192; else CTX=16384; fi
fi
ARGS=(-m "$MODEL" --host "$HOST" --port "$PORT" -c "$CTX" --offline --jinja)
# 8 GB machines: one request slot keeps the KV cache small (the default of 4 slots can use several GB more).
if [ "$RAMGB" -le 8 ]; then case " ${EXTRA[*]:-} " in *" -np "*|*" --parallel "*) ;; *) ARGS+=(-np 1);; esac; fi
[ "$CPU_ONLY" = 1 ] && ARGS+=(-ngl 0)
[ "$EMBED" = 1 ] && ARGS+=(--embedding)
[ -n "$MMPROJ" ] && ARGS+=(--mmproj "$MMPROJ")
[ ${#EXTRA[@]} -gt 0 ] && ARGS+=("${EXTRA[@]}")

# ---- make sure the runtime can execute (exFAT may be mounted noexec / without exec bits) ----
BIN="$RTDIR/llama-server"
if [ ! -x "$BIN" ] || ! "$BIN" --version >/dev/null 2>&1; then
  CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/gguf-drive/$RT"
  echo "Runtime not executable from the drive; copying it to $CACHE (one-time, ~100 MB)..."
  mkdir -p "$CACHE" && cp -R "$RTDIR/." "$CACHE/" && chmod +x "$CACHE"/llama-* 2>/dev/null
  RTDIR="$CACHE"; BIN="$RTDIR/llama-server"
fi
[ "$OS" = Darwin ] && xattr -dr com.apple.quarantine "$RTDIR" 2>/dev/null
export LD_LIBRARY_PATH="$RTDIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export DYLD_LIBRARY_PATH="$RTDIR${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"

echo "Host:    $OS $ARCH, RAM ${RAMGB} GB, GPU: $GPU ($(( VRAM / GB )) GB VRAM)"
echo "Runtime: $RT"
if [ "$OS" = Linux ] && [ -r /proc/cpuinfo ] && ! grep -qw avx2 /proc/cpuinfo; then
  echo "CPU:     no AVX2 (older Intel/AMD) - the runtime auto-selects a compatible CPU build; expect slower speed."
fi
echo "Model:   ${MODEL#$DRIVE/} ($(( MSIZE / 1048576 )) MB), ctx $CTX"
[ -n "$MMPROJ" ] && echo "Vision:  ${MMPROJ#$DRIVE/} (attach images in the web UI or via the API)"
echo "Open:    http://$HOST:$PORT   (built-in web chat UI + OpenAI-compatible API at /v1)"
if [ "$DRY" = 1 ]; then echo "DRY RUN: $BIN ${ARGS[*]}"; exit 0; fi
# ---- refuse to start twice on the same port ----
if (exec 3<>"/dev/tcp/$HOST/$PORT") 2>/dev/null; then
  echo "Port $PORT is already in use (a server may already be running; stop it with: $0 --stop, or pick another port with --port N)."; exit 1
fi

if [ "$BG" = 1 ]; then
  mkdir -p "$STATE"
  nohup "$BIN" "${ARGS[@]}" >"$LOGF" 2>&1 </dev/null &
  echo $! >"$PIDF"; disown 2>/dev/null || true
  for _ in $(seq 1 90); do
    if ! kill -0 "$(cat "$PIDF")" 2>/dev/null; then echo "Server exited early. Last log lines:"; tail -n 15 "$LOGF"; rm -f "$PIDF"; exit 1; fi
    (exec 3<>"/dev/tcp/$HOST/$PORT") 2>/dev/null && { echo "Started in the background (PID $(cat "$PIDF")) -> http://$HOST:$PORT"; echo "Log: $LOGF   Stop: $0 --stop"; exit 0; }
    sleep 1
  done
  echo "Still loading after 90 s (large models take longer). Check: $0 --status, log: $LOGF"; exit 0
fi
exec "$BIN" "${ARGS[@]}"
