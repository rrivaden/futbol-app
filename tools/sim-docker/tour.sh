#!/usr/bin/env bash
# Runs inside the futbol-ciq-sim image; invoked by `scripts/build.sh tour-shots`.
# Starts Xvfb, the Connect IQ simulator and `monkeydo <prg> <device>` (no -t),
# follows the app log, and on each "TOUR <n> <name>" line (printed by
# garmin/source/ui/Tour.mc) captures the simulator window to <out>/<nn>-<name>.png.
#
# Usage: tour.sh <prg> <device> <out-dir>
# Env:   SIM_READY_TIMEOUT (s, default 60), TOUR_TIMEOUT (s, default 600),
#        SHOT_DELAY (s after a TOUR line, default 1), GOAL_DELAY (s, default 0.3;
#        the GOAL flash is only up for 1 s)
#
# Also writes <out>/00-startup.png once the app is launched, and on an app
# crash <out>/99-crash.png plus the log, then exits 1.
#
# Contact sheets: after a complete tour, <out>/sheet1.png, sheet2.png, ... hold
# the step shots (01-..., in step order, 12 per sheet) as a 4x3 grid of
# 240 px tiles, each a FACE_CROP of the 451x615 simulator window (the 240x240
# vivoactive3m screen sits at +106+182, centre 226,302) scaled 300 -> 240.
# No text labels: the image has no fonts for ImageMagick.
#
# Fonts: the simulator loads device fonts from
# $HOME/.Garmin/ConnectIQ/Fonts/<name>.cft (e.g. FNT_NOTO_SANS_BOLD_22PX.cft,
# found with strace). The SDK Manager downloads them; without them every
# drawText/getFontHeight fails with "Invalid Font Specified".
set -euo pipefail
PRG="$1"
DEVICE="$2"
OUT="$3"
SIM_READY_TIMEOUT="${SIM_READY_TIMEOUT:-60}"
TOUR_TIMEOUT="${TOUR_TIMEOUT:-600}"
SHOT_DELAY="${SHOT_DELAY:-1}"
GOAL_DELAY="${GOAL_DELAY:-0.3}"
SIM_PORT=1234
FACE_CROP="${FACE_CROP:-300x300+76+152}"
TILE=240
CIQ="$HOME/.Garmin/ConnectIQ"
SDK_ROOT="$(head -n 1 "$CIQ/current-sdk.cfg" | tr -d '\r' | sed 's:/*$::')"
SIM_LOG="$OUT/simulator.log"
APP_LOG="$OUT/monkeydo.log"
die() { echo "tour: error: $*" >&2; exit 1; }
[[ -x "$SDK_ROOT/bin/connectiq" ]] || die "connectiq not found under $SDK_ROOT/bin"
[[ -f "$PRG" ]] || die "$PRG not found"
[[ -d "$OUT" && -w "$OUT" ]] || die "output dir $OUT missing or not writable"
rm -f "$OUT"/*.png "$SIM_LOG" "$APP_LOG"
if ! ls "$CIQ/Fonts/"*.cft >/dev/null 2>&1; then
  echo "tour: WARNING: no device fonts in $CIQ/Fonts (download them with the SDK Manager);" \
       "the app will crash with 'Invalid Font Specified'" >&2
fi
export DISPLAY=:99
Xvfb "$DISPLAY" -screen 0 1280x1024x24 -nolisten tcp >"$OUT/xvfb.log" 2>&1 &
xvfb_pid=$!
md_pid=""
cleanup() {
  [[ -n "$md_pid" ]] && kill "$md_pid" 2>/dev/null || true
  [[ -n "${sim_pid:-}" ]] && kill "$sim_pid" 2>/dev/null || true
  kill "$xvfb_pid" 2>/dev/null || true
}
trap cleanup EXIT
for ((i = 0; i < 10; i++)); do xdpyinfo >/dev/null 2>&1 && break; sleep 0.5; done
xdpyinfo >/dev/null 2>&1 || die "Xvfb did not start on $DISPLAY"
"$SDK_ROOT/bin/connectiq" >"$SIM_LOG" 2>&1 &
sim_pid=$!
ready=0
for ((i = 0; i < SIM_READY_TIMEOUT; i++)); do
  kill -0 "$sim_pid" 2>/dev/null || { cat "$SIM_LOG" >&2; die "simulator exited during startup"; }
  if (echo >"/dev/tcp/127.0.0.1/$SIM_PORT") 2>/dev/null; then ready=1; break; fi
  sleep 1
done
[[ "$ready" == 1 ]] || { cat "$SIM_LOG" >&2; die "simulator not listening on port $SIM_PORT after ${SIM_READY_TIMEOUT}s"; }
echo "tour: simulator ready after ${i}s"
sleep 2
# The main simulator window is titled "CIQ Simulator" (446x700 for
# vivoactive3m); a startup "Simulator Error" dialog may also exist.
win_id() {
  { xdotool search --name '^CIQ Simulator' 2>/dev/null || true; } | head -n 1
}
shot() {   # shot <file-stem>
  local id
  id="$(win_id)"
  if [[ -n "$id" ]]; then
    import -window "$id" "$OUT/$1.png"
  else
    import -window root "$OUT/$1.png"
  fi
  echo "tour: captured $1.png"
}
timeout "$TOUR_TIMEOUT" "$SDK_ROOT/bin/monkeydo" "$PRG" "$DEVICE" >"$APP_LOG" 2>&1 &
md_pid=$!
sleep 3
shot "00-startup"
status=1
k=0
# Follow the log until "TOUR <n> end", a crash, or monkeydo exiting.
while IFS= read -r line; do
  case "$line" in
    "TOUR "*)
      read -r _ n name _ <<<"$line"
      [[ "$n" =~ ^[0-9]+$ && "$name" =~ ^[a-z0-9-]+$ ]] || continue
      if [[ "$name" == end ]]; then status=0; break; fi
      if [[ "$name" == goal-* ]]; then sleep "$GOAL_DELAY"; else sleep "$SHOT_DELAY"; fi
      k=$((k + 1))
      shot "$(printf '%02d' "$k")-$name"
      ;;
    *"Encountered an app crash"*)
      sleep 1
      shot "99-crash"
      echo "tour: app crashed; log:" >&2
      cat "$APP_LOG" >&2
      break
      ;;
  esac
done < <(tail -n +1 -F "$APP_LOG" 2>/dev/null & tail_pid=$!
         while kill -0 "$md_pid" 2>/dev/null; do sleep 1; done; sleep 1; kill "$tail_pid" 2>/dev/null)
# sheets <out.png> <file>...: up to 12 shots as 4 rows-of-4 (one convert).
sheet() {
  local dst="$1"; shift
  local args=() i
  for ((i = 0; i < $#; i += 4)); do
    args+=( "(" "${@:i+1:4}" -crop "$FACE_CROP" +repage -resize "${TILE}x${TILE}" \
            -bordercolor black -border 2 +append ")" )
  done
  convert -background black "${args[@]}" -gravity west -append "$dst"
  echo "tour: wrote $(basename "$dst") ($# shots)"
}
make_sheets() {
  local shots=() f
  for f in "$OUT"/[0-9][0-9]-*.png; do
    case "$(basename "$f")" in 00-*|99-*) ;; *) shots+=("$f") ;; esac
  done
  (( ${#shots[@]} > 0 )) || return 0
  sheet "$OUT/sheet1.png" "${shots[@]:0:12}"
  local i=12 k=2
  while (( ${#shots[@]} > i )); do
    sheet "$OUT/sheet$k.png" "${shots[@]:i:12}"
    i=$((i + 12)); k=$((k + 1))
  done
}
if [[ "$status" == 0 ]]; then
  echo "tour: finished"
  make_sheets || echo "tour: WARNING: contact sheets failed" >&2
else
  echo "tour: did not reach 'TOUR <n> end' (crash, timeout after ${TOUR_TIMEOUT}s, or monkeydo exit)" >&2
fi
exit "$status"
