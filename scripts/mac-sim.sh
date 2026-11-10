#!/usr/bin/env bash
# Run on the Mac: build futbol.prg on the build host, download it, and run it
# in the Connect IQ simulator (vivoactive3m). With --watch, poll the build host
# for new builds and reload each one in the simulator. App logs are saved under
# ~/futbol-sim/logs/ and uploaded to ~/futbol-sim/logs/ on the build host.
#
# Watch mode also, on every poll (both off with --no-upload):
#   - uploads FIT files the simulator saves (found under $TMPDIR, /tmp and the
#     ConnectIQ support folder) to ~/futbol-sim/fit/ on the build host, once
#     each version is stable (same size and mtime on two scans in a row);
#   - after each FIT upload, renders a match report on the build host
#     (tools/match-report) and downloads it to ~/futbol-sim/reports/<name>.html
#     (opened in the browser if OPEN_REPORTS=1);
#   - answers requests the build host drops in ~/futbol-sim/requests/<id>.req
#     (see scripts/sim-request.sh). A request holds ONE word from a fixed list:
#     screenshot, upload-fit, upload-logs, report-latest, reload, ping.
#     Nothing else is run.
#     Results go to ~/futbol-sim/results/<id>.txt (and <id>.png).
#
# One-time setup on the Mac:
#   mkdir -p ~/futbol-sim
#   scp <buildhost>:futbol-sim/mac-sim.sh ~/futbol-sim/ && chmod +x ~/futbol-sim/mac-sim.sh
#
# Usage: ~/futbol-sim/mac-sim.sh [--no-build] [--watch] [--no-upload] [--help]
#
# Must stay compatible with macOS /bin/bash 3.2 (no mapfile, ${v,,}, assoc arrays, wait -n).
set -euo pipefail
DEVDESK="${DEVDESK:-}"                                    # build host, required (e.g. user@buildhost)
REMOTE_DIR="${REMOTE_DIR:-workplace/futbol-garmin-app}"   # relative to the remote home
REMOTE_LOG_DIR="futbol-sim/logs"                          # relative to the remote home
REMOTE_FIT_DIR="futbol-sim/fit"                           # relative to the remote home
REMOTE_REQ_DIR="futbol-sim/requests"                      # relative to the remote home
REMOTE_RES_DIR="futbol-sim/results"                       # relative to the remote home
REMOTE_REPORT_DIR="futbol-sim/reports"                    # relative to the remote home
POLL_SECONDS="${POLL_SECONDS:-5}"
DEVICE="vivoactive3m"
LOCAL_DIR="$HOME/futbol-sim"
LOCAL_PRG="$LOCAL_DIR/futbol.prg"
LOCAL_LOG_DIR="$LOCAL_DIR/logs"
LOCAL_FIT_DIR="$LOCAL_DIR/fit"
LOCAL_RES_DIR="$LOCAL_DIR/results"
LOCAL_REPORT_DIR="$LOCAL_DIR/reports"
OPEN_REPORTS="${OPEN_REPORTS:-0}"           # 1: open each new match report in the browser
FIT_RECORD="$LOCAL_FIT_DIR/.uploaded"       # "<size> <mtime> <path>" per uploaded FIT file
FIT_PENDING="$LOCAL_FIT_DIR/.pending"       # "<size> <mtime> <path>" seen by the last scan, not yet uploaded
LOG_RECORD="$LOCAL_LOG_DIR/.uploaded"       # "<name> <cksum>" per log sent by upload-logs
FIT_MARKER="$LOCAL_DIR/.watch-start"        # only FIT files newer than this are uploaded
FIT_EVERY=3                                 # search for FIT files every Nth poll
FIT_MAXDEPTH=5
SDK_CFG="$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg"
SIM_PORT=1234
SIM_READY_TIMEOUT=30
CONTROL_PATH="$HOME/.ssh/futbol-sim-%C"
die() { echo "mac-sim: error: $*" >&2; exit 1; }
warn() { echo "mac-sim: warning: $*" >&2; }
usage() {
  cat <<EOF
Usage: $(basename "$0") [--no-build] [--watch] [--no-upload] [--help]
Builds bin/futbol.prg on the build host (scripts/build.sh release), copies it
to $LOCAL_PRG, starts the Connect IQ simulator if it is not running, and runs
the app on $DEVICE with monkeydo in the foreground (logs show here).
Each run's output is saved to $LOCAL_LOG_DIR/sim-<YYYYmmdd-HHMMSS>.log and
uploaded to ~/$REMOTE_LOG_DIR/ on the build host (also as latest.log).
Options:
  --no-build   Skip the remote build; just download and run.
  --watch      Don't build. Poll the build host every POLL_SECONDS for a new
               bin/futbol.prg; download and rerun each new build. Ctrl-C stops.
               Every poll it also:
                 - uploads new FIT files the simulator saved (searched every
                   ${FIT_EVERY}rd poll under \$TMPDIR, /tmp and the ConnectIQ
                   support folder) to ~/$REMOTE_FIT_DIR/ as
                   <YYYYmmdd-HHMMSS>-<name>.fit (local copies in $LOCAL_FIT_DIR).
                   A file is uploaded only once it is unchanged since the
                   previous search, so half-written files are skipped;
                 - after each FIT upload, renders a match report on the build
                   host (tools/match-report, into ~/$REMOTE_REPORT_DIR/) and
                   downloads it to $LOCAL_REPORT_DIR/<name>.html.
                   Open it in a browser (OPEN_REPORTS=1 opens it for you);
                 - handles requests in ~/$REMOTE_REQ_DIR/<id>.req on the build
                   host. Each holds one word: screenshot, upload-fit,
                   upload-logs, report-latest, reload or ping. Results go to
                   ~/$REMOTE_RES_DIR/<id>.txt (screenshots: <id>.png).
                   Send them with scripts/sim-request.sh on the build host.
  --no-upload  Don't upload logs to the build host; also turns off FIT uploads,
               match reports and requests.
  --help       Show this help.
The first screenshot asks for macOS Screen Recording permission for your
terminal app (System Settings > Privacy & Security > Screen Recording).
Environment:
  DEVDESK       Build host for ssh/scp, e.g. user@buildhost (required)
  REMOTE_DIR    Project path on the build host, relative to its home
                (default: $REMOTE_DIR)
  POLL_SECONDS  Poll interval for --watch (default: 5)
  OPEN_REPORTS  1: open each new match report with 'open' (default: 0)
EOF
}
BUILD=1
WATCH=0
UPLOAD=1
for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    --watch) WATCH=1 ;;
    --no-upload) UPLOAD=0 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $arg" ;;
  esac
done
int_re='^[1-9][0-9]*$'
[[ "$POLL_SECONDS" =~ $int_re ]] || die "POLL_SECONDS must be a positive integer (got '$POLL_SECONDS')"
[[ "$OPEN_REPORTS" == 0 || "$OPEN_REPORTS" == 1 ]] || die "OPEN_REPORTS must be 0 or 1 (got '$OPEN_REPORTS')"
[[ -n "$DEVDESK" ]] || die "set DEVDESK to the build host, e.g. DEVDESK=user@buildhost ~/futbol-sim/mac-sim.sh --watch"
ssh_hint="ssh/scp to $DEVDESK failed. Check your ssh access to $DEVDESK and try again."
# ssh connection sharing: one authenticated connection is reused by every call.
SSH_OPTS=(-o ControlMaster=auto -o "ControlPath=$CONTROL_PATH" -o ControlPersist=10m
          -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=3)
# Watch mode runs unattended: fail instead of hanging on a prompt.
[[ "$WATCH" == 1 ]] && SSH_OPTS+=(-o BatchMode=yes)
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
# shellcheck disable=SC2029  # remote commands are built locally on purpose (quoted with q)
rssh() { ssh "${SSH_OPTS[@]}" "$DEVDESK" "$@"; }
rscp() { scp "${SSH_OPTS[@]}" "$@"; }
q() { printf '%q' "$1"; }   # quote one word for the remote shell
# --- state used by cleanup ---------------------------------------------------
MONKEYDO_PID=""
TAIL_PID=""
LOG=""
LOG_SUM_UPLOADED=""
REMOTE_LOG_DIR_READY=0
CLEANED=0
kill_tree() {   # kill a process and its descendants (monkeydo is a script that starts java)
  local pid="$1" child
  for child in $(pgrep -P "$pid" 2>/dev/null || true); do kill_tree "$child"; done
  kill "$pid" 2>/dev/null || true
}
stop_monkeydo() {
  if [[ -n "$MONKEYDO_PID" ]]; then
    kill_tree "$MONKEYDO_PID"
    { wait "$MONKEYDO_PID"; } 2>/dev/null || true   # also hides bash's "Terminated" notice
    MONKEYDO_PID=""
  fi
  if [[ -n "$TAIL_PID" ]]; then
    kill "$TAIL_PID" 2>/dev/null || true
    { wait "$TAIL_PID"; } 2>/dev/null || true   # also hides bash's "Terminated" notice
    TAIL_PID=""
  fi
}
# Upload the current log (as itself and as latest.log) if it changed since the last upload.
upload_log() {
  [[ "$UPLOAD" == 1 && -n "$LOG" && -f "$LOG" ]] || return 0
  local sum name
  sum="$(cksum <"$LOG")"
  [[ "$sum" != "$LOG_SUM_UPLOADED" ]] || return 0
  if [[ "$REMOTE_LOG_DIR_READY" == 0 ]]; then
    rssh "mkdir -p $(q "$REMOTE_LOG_DIR")" || { warn "log upload: mkdir failed. $ssh_hint"; return 0; }
    REMOTE_LOG_DIR_READY=1
  fi
  name="$(basename "$LOG")"
  if rscp -q "$LOG" "$DEVDESK:$REMOTE_LOG_DIR/$name" \
     && rssh "cp $(q "$REMOTE_LOG_DIR/$name") $(q "$REMOTE_LOG_DIR/latest.log")"; then
    LOG_SUM_UPLOADED="$sum"
  else
    warn "log upload failed. $ssh_hint"
  fi
}
# shellcheck disable=SC2317  # called from the traps below
cleanup() {
  [[ "$CLEANED" == 0 ]] || return 0
  CLEANED=1
  stop_monkeydo
  upload_log
  ssh -o "ControlPath=$CONTROL_PATH" -O exit "$DEVDESK" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'echo; echo "==> Stopping"; cleanup; exit 0' INT TERM
new_log() {   # new_log <build hash>: start a new log file with a header line
  mkdir -p "$LOCAL_LOG_DIR"
  LOG="$LOCAL_LOG_DIR/sim-$(date +%Y%m%d-%H%M%S).log"
  LOG_SUM_UPLOADED=""
  echo "# futbol-sim build $1 on $DEVICE started $(date '+%Y-%m-%d %H:%M:%S %z')" >"$LOG"
}
local_sha() { shasum -a 256 "$1" | awk '{print $1}'; }
check_sdk() {
  [[ -f "$SDK_CFG" ]] || die "$SDK_CFG not found; install an SDK with the Connect IQ SDK Manager"
  SDK="$(head -n 1 "$SDK_CFG" | tr -d '\r' | sed 's:/*$::')"
  [[ -n "$SDK" ]] || die "$SDK_CFG is empty; select an SDK in the SDK Manager"
  [[ -x "$SDK/bin/connectiq" ]] || die "connectiq not found under $SDK/bin"
  [[ -x "$SDK/bin/monkeydo" ]] || die "monkeydo not found under $SDK/bin"
}
sim_listening() { nc -z 127.0.0.1 "$SIM_PORT" >/dev/null 2>&1; }
ensure_sim() {
  # The SDK simulator runs as ConnectIQ.app/Contents/MacOS/simulator. Match the
  # app path, not just "simulator", so Xcode's iOS Simulator is not mistaken for it.
  if pgrep -f "ConnectIQ.app/Contents/MacOS/simulator" >/dev/null 2>&1 || sim_listening; then
    echo "==> Simulator already running"
  else
    echo "==> Starting the simulator"
    "$SDK/bin/connectiq" &
  fi
  echo "==> Waiting for the simulator on port $SIM_PORT (up to ${SIM_READY_TIMEOUT}s)"
  local ready=0 i
  for ((i = 0; i < SIM_READY_TIMEOUT; i++)); do
    if sim_listening; then ready=1; break; fi
    sleep 1
  done
  if [[ "$ready" == 1 ]]; then
    sleep 2   # let it finish device setup after the socket opens
  else
    warn "simulator not listening on $SIM_PORT after ${SIM_READY_TIMEOUT}s; trying anyway"
  fi
}
# Run monkeydo in the background into $LOG and show $LOG here with tail -f.
# Background + wait (not a foreground pipe) lets the INT/TERM trap run at once.
start_monkeydo() {
  "$SDK/bin/monkeydo" "$LOCAL_PRG" "$DEVICE" >>"$LOG" 2>&1 &
  MONKEYDO_PID=$!
  tail -n +1 -f "$LOG" &
  TAIL_PID=$!
}
# --- watch mode: FIT uploads and the request mailbox -------------------------
# Loops below read their input on fd 3 so ssh/scp inside them cannot eat it.
REMOTE_SIM_DIRS_READY=0
FIT_POLL=0
UPLOADED=""   # names uploaded by the last fit_scan/upload_logs call (for request results)
now() { date '+%Y-%m-%d %H:%M:%S %z'; }
safe_name() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'; }   # one safe path component
file_size_mtime() {   # "<size> <mtime>" (Linux stat first: on macOS -c fails, -f works)
  stat -c '%s %Y' "$1" 2>/dev/null || stat -f '%z %m' "$1" 2>/dev/null
}
ensure_remote_sim_dirs() {
  [[ "$REMOTE_SIM_DIRS_READY" == 0 ]] || return 0
  local d dirs=""
  for d in "$REMOTE_FIT_DIR" "$REMOTE_REQ_DIR" "$REMOTE_RES_DIR" "$REMOTE_REPORT_DIR"; do dirs="$dirs $(q "$d")"; done
  # chmod 700: screenshots, FIT files and reports (GPS tracks) stay private to you.
  rssh "mkdir -p$dirs && chmod 700$dirs" || { warn "mkdir of futbol-sim dirs failed. $ssh_hint"; return 1; }
  REMOTE_SIM_DIRS_READY=1
}
# fit_header_ok <file>: bytes 8..11 of a FIT file are ".FIT". A cheap sanity
# check, not a CRC check.
fit_header_ok() {
  [[ "$(dd if="$1" bs=1 skip=8 count=4 2>/dev/null)" == .FIT ]]
}
# make_report <remote fit path>: render the match report for an uploaded FIT
# file on the build host (tools/match-report) and download it to
# LOCAL_REPORT_DIR. Paths are relative to the remote home. Sets REPORTED to the
# local report path, or REPORT_ERROR on failure. Failures are warnings only.
# Returns 1 on failure.
REPORTED=""
REPORT_ERROR=""
make_report() {
  REPORTED=""
  REPORT_ERROR=""
  [[ "$UPLOAD" == 1 ]] || return 0
  local fit="$1" name remote_html out
  name="$(basename "$fit")"; name="${name%.*}"
  remote_html="$REMOTE_REPORT_DIR/$name.html"
  # "$HOME" is expanded by the remote shell: REMOTE_DIR and the paths are relative to it.
  if ! out="$(rssh "cd $(q "$REMOTE_DIR") && node tools/match-report/report.mjs \"\$HOME\"/$(q "$fit") -o \"\$HOME\"/$(q "$remote_html")" </dev/null 2>&1)"; then
    # The first line that mentions an error (node prints a stack trace otherwise).
    REPORT_ERROR="$(printf '%s\n' "$out" | grep -i -m 1 'error' || printf '%s\n' "$out" | tail -n 1)"
    REPORT_ERROR="$(printf '%s' "$REPORT_ERROR" | LC_ALL=C tr -c '[:print:]' ' ' | cut -c 1-300)"
    warn "match report for $name failed on $DEVDESK: $REPORT_ERROR"
    return 1
  fi
  mkdir -p "$LOCAL_REPORT_DIR" && chmod 700 "$LOCAL_REPORT_DIR"
  if ! rscp -q "$DEVDESK:$remote_html" "$LOCAL_REPORT_DIR/$name.html" </dev/null; then
    REPORT_ERROR="download of $remote_html failed"
    warn "match report download for $name failed. $ssh_hint"
    return 1
  fi
  REPORTED="$LOCAL_REPORT_DIR/$name.html"
  echo "==> Match report: ~/futbol-sim/reports/$name.html (open it in your browser)"
  if [[ "$OPEN_REPORTS" == 1 ]]; then
    open "$REPORTED" </dev/null >/dev/null 2>&1 || warn "could not open $REPORTED"
  fi
  return 0
}
# fit_scan [now]: upload FIT files changed since the watcher started, but only
# once they are stable: the simulator rewrites its .fit file while recording.
# A file first seen, or changed since the previous scan, is recorded in
# FIT_PENDING and uploaded by the next scan if its size and mtime are the same.
# Each stable version is uploaded once (FIT_RECORD). Without "now" the search
# runs only every FIT_EVERY polls. Sets UPLOADED and FIT_WAITING (the names
# still pending after this scan).
FIT_WAITING=""
fit_scan() {
  UPLOADED=""
  FIT_WAITING=""
  [[ "$UPLOAD" == 1 ]] || return 0
  if [[ "${1:-}" != now ]]; then
    FIT_POLL=$((FIT_POLL + 1))
    if (( FIT_POLL % FIT_EVERY != 1 )); then return 0; fi
  fi
  local roots=() root f info name entry offline=0
  for root in "${TMPDIR:-}" /tmp "$HOME/Library/Application Support/Garmin/ConnectIQ"; do
    [[ -n "$root" && -d "$root" ]] && roots+=("$root")
  done
  [[ "${#roots[@]}" -gt 0 ]] || return 0
  mkdir -p "$LOCAL_FIT_DIR" && touch "$FIT_RECORD" "$FIT_PENDING"
  : >"$FIT_PENDING.new"
  # -H: follow command-line symlinks (/tmp is a link to /private/tmp on macOS).
  while IFS= read -r f <&3; do
    [[ -f "$f" ]] || continue
    case "$f" in "$LOCAL_FIT_DIR"/*) continue ;; esac   # our own copies
    info="$(file_size_mtime "$f")" || continue
    entry="$info $f"
    if grep -Fxq -- "$entry" "$FIT_RECORD"; then continue; fi   # already uploaded as is
    # New or changed since the previous scan: wait for one more scan.
    if ! grep -Fxq -- "$entry" "$FIT_PENDING" || ! fit_header_ok "$f"; then
      echo "$entry" >>"$FIT_PENDING.new"
      FIT_WAITING="$FIT_WAITING $(basename "$f")"
      continue
    fi
    if [[ "$offline" == 1 ]] || ! ensure_remote_sim_dirs; then
      offline=1; echo "$entry" >>"$FIT_PENDING.new"; continue
    fi
    name="$(date +%Y%m%d-%H%M%S)-$(safe_name "$(basename "$f")")"
    if ! cp "$f" "$LOCAL_FIT_DIR/$name"; then warn "could not copy $f"; continue; fi
    if rscp -q "$LOCAL_FIT_DIR/$name" "$DEVDESK:$REMOTE_FIT_DIR/$name"; then
      echo "$entry" >>"$FIT_RECORD"
      UPLOADED="$UPLOADED $REMOTE_FIT_DIR/$name"
      echo "==> Uploaded FIT $name"
      make_report "$REMOTE_FIT_DIR/$name" || true
    else
      echo "$entry" >>"$FIT_PENDING.new"   # still stable next time: retry then
      warn "FIT upload of $name failed (retrying next search). $ssh_hint"
    fi
  done 3< <({ find -H "${roots[@]}" -maxdepth "$FIT_MAXDEPTH" -type f \
                \( -name '*.fit' -o -name '*.FIT' \) -newer "$FIT_MARKER" 2>/dev/null || true; } | sort -u)
  mv -f "$FIT_PENDING.new" "$FIT_PENDING"
}
# upload_logs: upload every local log that changed since upload_logs last sent
# it, and the newest log as latest.log. Sets UPLOADED. Returns 1 on failure.
upload_logs() {
  UPLOADED=""
  local f name sum newest="" rc=0
  mkdir -p "$LOCAL_LOG_DIR" && touch "$LOG_RECORD"
  for f in "$LOCAL_LOG_DIR"/*.log; do
    [[ -f "$f" ]] || continue
    name="$(basename "$f")"
    [[ -z "$newest" || "$f" -nt "$newest" ]] && newest="$f"
    sum="$(cksum <"$f")"
    if grep -Fxq -- "$name $sum" "$LOG_RECORD"; then continue; fi
    if [[ "$REMOTE_LOG_DIR_READY" == 0 ]]; then
      rssh "mkdir -p $(q "$REMOTE_LOG_DIR")" || { warn "log upload: mkdir failed. $ssh_hint"; return 1; }
      REMOTE_LOG_DIR_READY=1
    fi
    if rscp -q "$f" "$DEVDESK:$REMOTE_LOG_DIR/$name" </dev/null; then
      echo "$name $sum" >>"$LOG_RECORD"
      UPLOADED="$UPLOADED $REMOTE_LOG_DIR/$name"
    else
      warn "log upload of $name failed. $ssh_hint"; rc=1
    fi
  done
  [[ -n "$LOG" && -f "$LOG" ]] && newest="$LOG"   # the running log is "today"
  if [[ -n "$newest" ]]; then
    if rscp -q "$newest" "$DEVDESK:$REMOTE_LOG_DIR/latest.log" </dev/null; then
      UPLOADED="$UPLOADED $REMOTE_LOG_DIR/latest.log"
    else
      warn "upload of latest.log failed. $ssh_hint"; rc=1
    fi
  fi
  return "$rc"
}
# sim_windows: find the Connect IQ simulator window. Prints "id <number>" if
# found; otherwise "owner <app name>" for each on-screen layer-0 window (owner
# app names only, never window titles) to help tune the match. A window matches
# if its owner contains "Connect IQ" or "ConnectIQ" or is exactly "simulator"
# (case-sensitive, so Xcode's "Simulator" is not picked), or its title starts
# with "CIQ Simulator" (titles need Screen Recording permission). Windows titled
# "CIQ Simulator..." win over the rest; then the largest layer-0 window wins.
sim_windows() {
  local out=""
  out="$(osascript -l JavaScript -e '
    ObjC.import("CoreGraphics");
    var ws = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1 | 16, 0))) || [];
    var best = "", bestPref = -1, bestArea = -1, owners = [];
    ws.forEach(function (w) {
      if (w.kCGWindowLayer !== 0) return;
      var o = String(w.kCGWindowOwnerName || ""), n = String(w.kCGWindowName || ""), b = w.kCGWindowBounds || {};
      var a = (b.Width || 0) * (b.Height || 0);
      var titled = n.indexOf("CIQ Simulator") === 0;
      var owned = o.indexOf("Connect IQ") >= 0 || o.indexOf("ConnectIQ") >= 0 || o === "simulator";
      owners.push("owner " + o);
      if (!titled && !owned) return;
      var pref = titled ? 1 : 0;
      if (pref > bestPref || (pref === bestPref && a > bestArea)) {
        best = String(w.kCGWindowNumber); bestPref = pref; bestArea = a;
      }
    });
    best ? "id " + best : owners.join("\n");' 2>/dev/null)" || out=""
  # Fallback when JXA gave nothing usable: python3 with Quartz (pyobjc). Skip
  # the /usr/bin stub when the Command Line Tools are missing: it would pop up
  # an install dialog.
  local nl=$'\n' usable=0
  case "$nl$out" in *"${nl}id "*|*"${nl}owner "*) usable=1 ;; esac
  if [[ "$usable" == 0 ]] && command -v python3 >/dev/null 2>&1 \
     && { [[ "$(command -v python3)" != /usr/bin/python3 ]] || xcode-select -p >/dev/null 2>&1; }; then
    out="$(python3 -c '
import Quartz
best, best_key, owners = "", None, []
for w in Quartz.CGWindowListCopyWindowInfo(1 | 16, 0) or []:
    if w.get("kCGWindowLayer") != 0:
        continue
    o = str(w.get("kCGWindowOwnerName") or "")
    n = str(w.get("kCGWindowName") or "")
    b = w.get("kCGWindowBounds") or {}
    a = b.get("Width", 0) * b.get("Height", 0)
    owners.append("owner " + o)
    titled = n.startswith("CIQ Simulator")
    owned = "Connect IQ" in o or "ConnectIQ" in o or o == "simulator"
    if not (titled or owned):
        continue
    key = (1 if titled else 0, a)
    if best_key is None or key > best_key:
        best, best_key = str(w.get("kCGWindowNumber")), key
print("id " + best if best else "\n".join(owners))' 2>/dev/null)" || out=""
  fi
  printf '%s\n' "$out"
}
# take_screenshot <id> <result file>: capture the simulator window only and
# upload it as results/<id>.png. Never falls back to a full-screen capture.
take_screenshot() {
  local id="$1" res="$2" png="$LOCAL_RES_DIR/$1.png" out wid
  rm -f "$png"
  out="$(sim_windows)"
  wid="$(printf '%s\n' "$out" | sed -n 's/^id \([0-9][0-9]*\)$/\1/p' | head -n 1)"
  if [[ -z "$wid" ]]; then
    {
      echo "error: simulator window not found"
      echo "layer-0 window owners (app names only):"
      printf '%s\n' "$out" | sed -n 's/^owner //p' | LC_ALL=C tr -cd '[:print:]\n' \
        | cut -c 1-80 | sort -u | sed 's/^/  /' | grep . || echo "  (none listed)"
    } >"$res"
    return 0
  fi
  if ! { screencapture -x -l "$wid" "$png" 2>/dev/null && [[ -s "$png" ]]; }; then
    rm -f "$png"
    echo "error: screencapture of window $wid failed (Screen Recording permission?)" >"$res"; return 0
  fi
  if rscp -q "$png" "$DEVDESK:$REMOTE_RES_DIR/$id.png" </dev/null; then
    { echo "ok screenshot $(now)"; echo "capture: simulator window $wid"; echo "uploaded: $REMOTE_RES_DIR/$id.png"; } >"$res"
  else
    echo "error: screenshot upload failed" >"$res"
  fi
}
reload_prg() {   # restart monkeydo on the current local futbol.prg, with a new log
  [[ -f "$LOCAL_PRG" ]] || return 1
  stop_monkeydo
  upload_log   # flush the previous run's log before switching
  ensure_sim
  new_log "$(local_sha "$LOCAL_PRG")"
  echo "==> Reloaded $LOCAL_PRG at $(date '+%H:%M:%S') (log: $LOG)"
  start_monkeydo
}
# handle_request <id>: read one request, run its allowlisted action, upload the
# result, then delete the request. The request text is only compared, never run.
handle_request() {
  local id="$1" content action shown res first latest
  content="$(rssh "head -c 64 $(q "$REMOTE_REQ_DIR/$id.req")")" \
    || { warn "could not read request $id. $ssh_hint"; return 0; }
  content="${content:0:64}"
  action="${content#"${content%%[![:space:]]*}"}"    # trim leading whitespace
  action="${action%"${action##*[![:space:]]}"}"      # trim trailing whitespace
  shown="$(safe_name "$action")"
  echo "==> Request $id: $shown"
  mkdir -p "$LOCAL_RES_DIR"
  res="$LOCAL_RES_DIR/$id.txt"
  case "$action" in
    screenshot)
      take_screenshot "$id" "$res" ;;
    upload-fit)
      # Files not seen unchanged before get a second look 2 s later.
      fit_scan now
      if [[ -n "$FIT_WAITING" ]]; then
        first="$UPLOADED"; sleep 2; fit_scan now; UPLOADED="$first$UPLOADED"
      fi
      { echo "ok upload-fit $(now)"; echo "uploaded:${UPLOADED:- none}"
        [[ -z "$FIT_WAITING" ]] || echo "still changing (next search):$FIT_WAITING"; } >"$res" ;;
    upload-logs)
      if upload_logs; then
        { echo "ok upload-logs $(now)"; echo "uploaded:${UPLOADED:- none}"; } >"$res"
      else
        { echo "error: some log uploads failed"; echo "uploaded:${UPLOADED:- none}"; } >"$res"
      fi ;;
    report-latest)
      # Newest FIT on the build host by its <YYYYmmdd-HHMMSS>- upload prefix.
      if ! latest="$(rssh "ls -1 $(q "$REMOTE_FIT_DIR")" </dev/null)"; then
        echo "error: could not list $REMOTE_FIT_DIR" >"$res"
      else
        latest="$(printf '%s\n' "$latest" | grep -E '^[0-9]{8}-[0-9]{6}-[A-Za-z0-9._-]+\.(fit|FIT)$' | LC_ALL=C sort | tail -n 1)" || true
        if [[ -z "$latest" ]]; then
          echo "error: no uploaded FIT files in $REMOTE_FIT_DIR" >"$res"
        elif make_report "$REMOTE_FIT_DIR/$latest"; then
          { echo "ok report-latest $(now)"; echo "fit: $REMOTE_FIT_DIR/$latest"
            echo "report: $REMOTE_REPORT_DIR/${latest%.*}.html"; echo "on the Mac: $REPORTED"; } >"$res"
        else
          { echo "error: match report failed for $REMOTE_FIT_DIR/$latest"; echo "reason: $REPORT_ERROR"; } >"$res"
        fi
      fi ;;
    reload)
      if reload_prg; then echo "ok reload $(now)" >"$res"
      else echo "error: no $LOCAL_PRG to reload" >"$res"; fi ;;
    ping)
      echo "ok ping $(now)" >"$res" ;;
    *)
      echo "error: unknown action" >"$res" ;;
  esac
  # Upload the result first; delete the request only once the result is there.
  if rscp -q "$res" "$DEVDESK:$REMOTE_RES_DIR/$id.txt" </dev/null; then
    rssh "rm -f $(q "$REMOTE_REQ_DIR/$id.req")" </dev/null \
      || warn "could not delete request $id. $ssh_hint"
  else
    warn "result upload for request $id failed (will retry). $ssh_hint"
  fi
}
handle_requests() {
  [[ "$UPLOAD" == 1 ]] || return 0
  ensure_remote_sim_dirs || return 0
  local out file id id_re='^[A-Za-z0-9_-]{1,64}$'
  out="$(rssh "ls -1 $(q "$REMOTE_REQ_DIR")")" || { warn "request poll failed. $ssh_hint"; return 0; }
  [[ -n "$out" ]] || return 0
  while IFS= read -r file <&3; do
    [[ "$file" == *.req ]] || continue
    id="${file%.req}"
    [[ "$id" =~ $id_re ]] || continue   # ignore anything that is not <id>.req
    handle_request "$id"
  done 3<<<"$out"
}
# --- watch mode --------------------------------------------------------------
# load_build <remote hash>: download, verify, restart monkeydo. Returns 1 to retry next poll.
load_build() {
  local want="$1" got
  if ! rscp -q "$DEVDESK:$REMOTE_DIR/bin/futbol.prg" "$LOCAL_PRG.part"; then
    warn "download failed. $ssh_hint"; return 1
  fi
  got="$(local_sha "$LOCAL_PRG.part")"
  if [[ "$got" != "$want" ]]; then
    warn "downloaded hash ${got:0:12} != remote ${want:0:12} (build still writing?); retrying"
    rm -f "$LOCAL_PRG.part"; return 1
  fi
  stop_monkeydo
  upload_log   # flush the previous run's log before switching
  mv -f "$LOCAL_PRG.part" "$LOCAL_PRG"
  ensure_sim
  new_log "$want"
  echo "==> New build ${want:0:12} loaded at $(date '+%H:%M:%S') (log: $LOG)"
  start_monkeydo
}
watch_loop() {
  local last_hash="" out hash rc remote_prg
  remote_prg="$(q "$REMOTE_DIR/bin/futbol.prg")"
  echo "==> Watching $DEVDESK:$REMOTE_DIR/bin/futbol.prg every ${POLL_SECONDS}s (Ctrl-C to stop)"
  [[ "$UPLOAD" == 1 ]] && echo "==> Uploading new FIT files to ~/$REMOTE_FIT_DIR/ (match reports: $LOCAL_REPORT_DIR/); requests: ~/$REMOTE_REQ_DIR/"
  while :; do
    rc=0
    out="$(rssh "sha256sum $remote_prg")" || rc=$?
    if [[ "$rc" == 255 ]]; then
      warn "poll failed. $ssh_hint"
    elif [[ "$rc" != 0 ]]; then
      warn "sha256sum of $REMOTE_DIR/bin/futbol.prg failed on $DEVDESK (exit $rc); is it built?"
    else
      hash="${out%% *}"
      if [[ -n "$hash" && "$hash" != "$last_hash" ]]; then
        load_build "$hash" && last_hash="$hash"
      fi
    fi
    if [[ -n "$MONKEYDO_PID" ]] && ! kill -0 "$MONKEYDO_PID" 2>/dev/null; then
      rc=0; wait "$MONKEYDO_PID" 2>/dev/null || rc=$?
      MONKEYDO_PID=""
      echo "==> monkeydo exited (status $rc); waiting for the next build"
    fi
    upload_log
    fit_scan
    handle_requests
    sleep "$POLL_SECONDS"
  done
}
if [[ "$WATCH" == 1 ]]; then
  [[ "$BUILD" == 1 ]] || echo "==> --no-build is implied by --watch"
  mkdir -p "$LOCAL_DIR"
  touch "$FIT_MARKER"   # FIT files older than this watcher are never uploaded
  check_sdk
  ensure_sim
  watch_loop
fi
# --- normal mode -------------------------------------------------------------
if [[ "$BUILD" == 1 ]]; then
  echo "==> Building on $DEVDESK ($REMOTE_DIR)"
  # REMOTE_DIR is expanded locally on purpose; %q keeps it one word remotely.
  rssh "cd $(q "$REMOTE_DIR") && scripts/build.sh release" \
    || die "remote build failed. $ssh_hint"
fi
echo "==> Downloading futbol.prg to $LOCAL_PRG"
mkdir -p "$LOCAL_DIR"
rscp "$DEVDESK:$REMOTE_DIR/bin/futbol.prg" "$LOCAL_PRG" || die "download failed. $ssh_hint"
check_sdk
ensure_sim
new_log "$(local_sha "$LOCAL_PRG")"
echo "==> Running $LOCAL_PRG on $DEVICE (log: $LOG)"
start_monkeydo
rc=0
wait "$MONKEYDO_PID" || rc=$?
MONKEYDO_PID=""
sleep 1   # let tail print the last lines
exit "$rc"   # the EXIT trap stops tail and uploads the log
