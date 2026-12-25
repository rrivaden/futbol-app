#!/usr/bin/env bash
# Run on the Mac: build futbol.prg on the build host, download it, and run it
# in the Connect IQ simulator (vivoactive3m). With --watch, poll the build host
# for new builds and reload each one in the simulator. App logs are saved under
# ~/futbol-sim/logs/ and uploaded to ~/futbol-sim/logs/ on the build host.
#
# Watch mode starts only the Mailbox (see below). The Connect IQ simulator is
# not started, and no futbol.prg is downloaded, until the first request that
# needs it (screenshot, or reload); from then on new builds are followed too.
# --garmin starts it at once instead. Without --watch, the simulator starts as
# always.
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
#   - only with --allow-build-actions: the build words android-emu-test,
#     apple-core-test, watch-test, watch-ui-test, ios-test, sync-e2e. Each rsyncs the build
#     host's git file list into ~/futbol-src, runs a fixed script from that
#     tree and uploads its files to ~/futbol-sim/results/<id>/. This runs code
#     from the build host on this Mac: see "Mailbox build actions and trust"
#     in docs/testing.md. Without the flag they return
#     "error: build actions not enabled".
#     Around each one the watcher runs scripts/lib/mac-sweep.sh from that tree:
#     before, it records the simulators, emulators and simulator GUI apps
#     (DeviceHub, Simulator) already running; after the action ends (pass, fail,
#     timeout), it stops whatever else is still running and puts its check line
#     ("devices after cleanup: ...") last in the result, under "--- devices ---".
#     While one runs, the last lines of its action.log are uploaded every
#     PROGRESS_SECONDS to ~/futbol-sim/results/<id>.progress (sim-request.sh
#     prints them), and every HEARTBEAT_SECONDS a "running <word> for ..." line
#     is printed here.
#
# Watch mode puts a time limit on every ssh, scp and rsync call (NET_TIMEOUT for
# small calls, BULK_TIMEOUT for transfers and rsync). A call that hangs, e.g. on
# a stuck shared ssh connection, is stopped, the connection is reset
# (ssh -O exit) and the call is retried once for a result upload; a result that
# still cannot be delivered is kept and sent again on the next poll.
#
# The shared ssh connection (ControlMaster) is started explicitly (ssh -fN, all
# its fds on /dev/null) and re-started whenever "ssh -O check" says it is gone
# (ControlPersist expiry during a long action). Every other call uses
# ControlMaster=no, so no call can ever fork a background master that inherits
# its stdout. Output of ssh/scp is read from a temp file, never from "$(...)",
# and a call that hits its time limit is killed as a whole process group.
#
# One-time setup on the Mac:
#   mkdir -p ~/futbol-sim
#   scp <buildhost>:futbol-sim/mac-sim.sh ~/futbol-sim/ && chmod +x ~/futbol-sim/mac-sim.sh
#
# Usage: ~/futbol-sim/mac-sim.sh [--no-build] [--watch] [--garmin] [--no-upload]
#                                [--allow-build-actions] [--help]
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
SRC_DIR="$HOME/futbol-src"                  # build actions: synced copy of the build host's tree
SRC_OWNED="$LOCAL_DIR/.futbol-src-owned"    # SRC_DIR was created by this script (safe to sync into)
SYNC_RULES="$LOCAL_DIR/.sync-rules"         # rsync include rules made from the build host's file list
ACTION_TIMEOUT="${ACTION_TIMEOUT:-1740}"    # build actions are stopped after this many seconds
SWEEP_TIMEOUT=300                           # device sweep before and after each build action (device_sweep)
RSYNC="${RSYNC:-rsync}"
NET_TIMEOUT="${NET_TIMEOUT:-60}"            # watch mode: seconds before a small ssh/scp call is stopped
BULK_TIMEOUT="${BULK_TIMEOUT:-600}"         # watch mode: same for rsync and transfers (build, logs, FIT, result files)
MAX_UPLOAD_BYTES=104857600                  # result files larger than 100 MB are not uploaded
PROGRESS_SECONDS="${PROGRESS_SECONDS:-30}"  # build actions: upload the end of action.log this often
HEARTBEAT_SECONDS="${HEARTBEAT_SECONDS:-60}" # build actions: print a "running ..." line this often
PROGRESS_LINES=20                           # lines of action.log in each progress upload
die() { echo "mac-sim: error: $*" >&2; exit 1; }
warn() { echo "mac-sim: warning: $*" >&2; }
usage() {
  cat <<EOF
Usage: $(basename "$0") [--no-build] [--watch] [--garmin] [--no-upload] [--allow-build-actions] [--help]
Without --watch: builds bin/futbol.prg on the build host (scripts/build.sh release), copies it
to $LOCAL_PRG, starts the Connect IQ simulator if it is not running, and runs
the app on $DEVICE with monkeydo in the foreground (logs show here).
Each run's output is saved to $LOCAL_LOG_DIR/sim-<YYYYmmdd-HHMMSS>.log and
uploaded to ~/$REMOTE_LOG_DIR/ on the build host (also as latest.log).
Options:
  --no-build   Skip the remote build; just download and run.
  --watch      Don't build. Poll the build host every POLL_SECONDS for requests
               and FIT files. The Connect IQ simulator is NOT started with the
               watcher: the first request that needs it (screenshot, or reload)
               downloads the current bin/futbol.prg and starts the simulator
               and the app (the first screenshot or reload can take up to a
               minute; give sim-request.sh --timeout 120). From then on every
               poll also downloads and reruns each new bin/futbol.prg. Words
               that never start it: upload-fit, upload-logs, report-latest,
               ping and the build words. Ctrl-C stops.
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
  --garmin     With --watch: start the simulator and the app right away, as
               --watch did before (it then follows new builds from the start).
               Implied by --no-upload, because without the mailbox nothing
               could start it later.
  --no-upload  Don't upload logs to the build host; also turns off FIT uploads,
               match reports and requests.
  --allow-build-actions
               With --watch: also accept the request words android-emu-test,
               apple-core-test, watch-test, watch-ui-test, ios-test and sync-e2e. Each
               first rsyncs the build host's git file list (plus the generated
               test files) into ~/futbol-src, deleting there whatever is not in
               the list, then runs scripts/android.sh or scripts/apple.sh from
               that copy as you, and uploads the
               summary, log and screenshots to ~/$REMOTE_RES_DIR/<id>/.
               TRUST: this runs code from the build host on this Mac. Only use
               it if you trust everyone who can write to $REMOTE_DIR there.
               Without this flag those words are answered with
               "error: build actions not enabled".
  --help       Show this help.
The first screenshot asks for macOS Screen Recording permission for your
terminal app (System Settings > Privacy & Security > Screen Recording).
Environment:
  DEVDESK       Build host for ssh/scp, e.g. user@buildhost (required)
  REMOTE_DIR    Project path on the build host, relative to its home
                (default: $REMOTE_DIR)
  POLL_SECONDS  Poll interval for --watch (default: 5)
  OPEN_REPORTS  1: open each new match report with 'open' (default: 0)
  ACTION_TIMEOUT  Seconds before a build action is stopped (default: 1740, so the
                result arrives before sim-request.sh's 1800 s default runs out)
  NET_TIMEOUT   With --watch: seconds before a small ssh/scp call is stopped and
                the shared ssh connection is reset (default: $NET_TIMEOUT)
  BULK_TIMEOUT  With --watch: same for rsync and file transfers (default: $BULK_TIMEOUT)
  RSYNC         rsync binary for build actions (default: rsync on PATH)
  PROGRESS_SECONDS  While a build action runs: upload the last $PROGRESS_LINES lines of its
                action.log to ~/$REMOTE_RES_DIR/<id>.progress this often (default: $PROGRESS_SECONDS)
  HEARTBEAT_SECONDS While a build action runs: print "running <word> for <time>,
                last output: ..." here this often (default: $HEARTBEAT_SECONDS)
EOF
}
BUILD=1
WATCH=0
UPLOAD=1
ALLOW_BUILD=0
GARMIN=0
for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    --watch) WATCH=1 ;;
    --garmin) GARMIN=1 ;;
    --no-upload) UPLOAD=0 ;;
    --allow-build-actions) ALLOW_BUILD=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $arg" ;;
  esac
done
int_re='^[1-9][0-9]*$'
[[ "$POLL_SECONDS" =~ $int_re ]] || die "POLL_SECONDS must be a positive integer (got '$POLL_SECONDS')"
[[ "$OPEN_REPORTS" == 0 || "$OPEN_REPORTS" == 1 ]] || die "OPEN_REPORTS must be 0 or 1 (got '$OPEN_REPORTS')"
[[ "$NET_TIMEOUT" =~ $int_re ]] || die "NET_TIMEOUT must be a positive integer (got '$NET_TIMEOUT')"
[[ "$BULK_TIMEOUT" =~ $int_re ]] || die "BULK_TIMEOUT must be a positive integer (got '$BULK_TIMEOUT')"
[[ -n "$DEVDESK" ]] || die "set DEVDESK to the build host, e.g. DEVDESK=user@buildhost ~/futbol-sim/mac-sim.sh --watch"
ssh_hint="ssh/scp to $DEVDESK failed. Check your ssh access to $DEVDESK and try again."
# ssh connection sharing: one authenticated connection is reused by every call.
# Calls use the master if it is there and otherwise connect directly; they never
# start a master (ControlMaster=no). ensure_master starts it (MASTER_OPTS).
SSH_OPTS=(-o ControlMaster=no -o "ControlPath=$CONTROL_PATH"
          -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=3)
MASTER_OPTS=(-o ControlMaster=yes -o ControlPersist=4h -o "ControlPath=$CONTROL_PATH"
             -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=3)
# Watch mode runs unattended: fail instead of hanging on a prompt.
if [[ "$WATCH" == 1 ]]; then SSH_OPTS+=(-o BatchMode=yes); MASTER_OPTS+=(-o BatchMode=yes); fi
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
# Time limits apply in watch mode only (TL_ON=1); without --watch the calls run as before.
# On timeout a call returns 255 (like ssh does when the connection fails).
TL_ON=0
[[ "$WATCH" == 1 ]] && TL_ON=1
TL_TIMED_OUT=0   # set by _tl_run: the last call was stopped by its time limit
TL_PID=""        # the call and its watchdog that are running now (stopped by cleanup)
TL_WD_PID=""
ENSURE_BUSY=0
# shellcheck disable=SC2029  # remote commands are built locally on purpose (quoted with q)
rssh() { ensure_master; tlimit "$NET_TIMEOUT" ssh "${SSH_OPTS[@]}" "$DEVDESK" "$@"; }
# shellcheck disable=SC2029
rssh_bulk() { ensure_master; tlimit "$BULK_TIMEOUT" ssh "${SSH_OPTS[@]}" "$DEVDESK" "$@"; }
rscp() { ensure_master; tlimit "$NET_TIMEOUT" scp "${SSH_OPTS[@]}" "$@"; }
rscp_bulk() { ensure_master; tlimit "$BULK_TIMEOUT" scp "${SSH_OPTS[@]}" "$@"; }
# cap <var> <command...>: run a command with stdin from /dev/null and its stdout
# (plus stderr if CAP_ERR=1) in a temp file, then put the text in <var> (trailing
# newlines dropped, like "$(...)"). Never "$(...)" around ssh/scp: a process that
# inherits the pipe (an ssh master, a ProxyCommand) would keep it open and the
# substitution would wait for it forever.
CAP_ERR=0
cap() {
  local __var="$1" __f __rc=0
  shift
  __f="$(mktemp "${TMPDIR:-/tmp}/futbol-cap.XXXXXX")" || return 1
  if [[ "$CAP_ERR" == 1 ]]; then "$@" </dev/null >"$__f" 2>&1 || __rc=$?
  else "$@" </dev/null >"$__f" || __rc=$?; fi
  printf -v "$__var" '%s' "$(<"$__f")"
  rm -f "$__f"
  return "$__rc"
}
q() { printf '%q' "$1"; }   # quote one word for the remote shell
# rsync's -e takes one string; single quotes keep each ssh option one word.
RSYNC_SSH="ssh"
for opt in "${SSH_OPTS[@]}"; do
  case "$opt" in *"'"*) RSYNC_SSH=""; break ;; esac
  RSYNC_SSH="$RSYNC_SSH '$opt'"
done
[[ "$GARMIN" == 0 || "$WATCH" == 1 ]] || warn "--garmin only applies to --watch; ignored"
if [[ "$ALLOW_BUILD" == 1 ]]; then
  [[ "$WATCH" == 1 ]] || warn "--allow-build-actions only applies to --watch; ignored"
  [[ "$UPLOAD" == 1 ]] || warn "--allow-build-actions has no effect with --no-upload (no requests are read)"
  [[ -n "$RSYNC_SSH" ]] || die "--allow-build-actions: \$HOME must not contain a single quote (ssh ControlPath)"
  # REMOTE_DIR goes into an rsync remote path, which the remote shell splits.
  [[ "$REMOTE_DIR" =~ ^[A-Za-z0-9._/-]+$ && "$REMOTE_DIR" != /* ]] \
    || die "--allow-build-actions: REMOTE_DIR must be a relative path of letters, digits, '.', '_', '-', '/' (got '$REMOTE_DIR')"
  [[ "$ACTION_TIMEOUT" =~ $int_re ]] || die "ACTION_TIMEOUT must be a positive integer (got '$ACTION_TIMEOUT')"
  [[ "$PROGRESS_SECONDS" =~ $int_re ]] || die "PROGRESS_SECONDS must be a positive integer (got '$PROGRESS_SECONDS')"
  [[ "$HEARTBEAT_SECONDS" =~ $int_re ]] || die "HEARTBEAT_SECONDS must be a positive integer (got '$HEARTBEAT_SECONDS')"
  command -v "$RSYNC" >/dev/null 2>&1 || die "--allow-build-actions: $RSYNC not found (set RSYNC, or: brew install rsync)"
fi
# --- state used by cleanup ---------------------------------------------------
MONKEYDO_PID=""
TAIL_PID=""
LOG=""
LOG_SUM_UPLOADED=""
REMOTE_LOG_DIR_READY=0
CLEANED=0
ACTION_PID=""   # running build action (run_build_action)
ACTION_LOG=""   # its action.log
PROGRESS_PID="" # background progress upload of the running build action
GARMIN_ON=0     # watch mode: 1 once the simulator and the app have been started
GARMIN_JUST_STARTED=0
GARMIN_ERROR=""
LAST_HASH=""    # sha256 of the futbol.prg last loaded from the build host
BUILD_ERROR=""
kill_tree() {   # kill_tree <pid> [signal]: kill a process and its descendants (monkeydo is a script that starts java)
  local pid="$1" sig="${2:-TERM}" child
  for child in $(pgrep -P "$pid" 2>/dev/null || true); do kill_tree "$child" "$sig"; done
  kill -s "$sig" "$pid" 2>/dev/null || true
}
# kill_group <pid> [signal]: kill the process group led by <pid> (a job started
# with job control) and, in case it is not a group leader, its descendants.
kill_group() {
  local pid="$1" sig="${2:-TERM}"
  kill -s "$sig" -- "-$pid" 2>/dev/null || true
  kill_tree "$pid" "$sig"
}
# _tl_run <seconds> <command...>: run a command; if it is still running after
# <seconds>, stop it (TERM, KILL 2 s later), set TL_TIMED_OUT=1 and return 255.
# Otherwise return its status. A background process plus a watchdog, because
# macOS has no timeout(1) and ssh's own timeouts do not help a client that waits
# on a stuck ControlMaster connection. The call's stdin is /dev/null.
# shortcut: after Ctrl-C during a call inside "$(...)", that call runs on until
# its watchdog stops it (at most its limit); other calls are stopped by cleanup.
_tl_run() {
  local secs="$1" flag rc=0
  shift
  TL_TIMED_OUT=0
  if [[ "$TL_ON" != 1 ]]; then "$@"; return; fi
  flag="$(mktemp "${TMPDIR:-/tmp}/futbol-tl.XXXXXX")" || { "$@"; return; }
  # Job control only for this one job: the call becomes a process group leader, so
  # on a timeout the whole group (ssh, its ProxyCommand child) can be killed.
  set -m
  "$@" </dev/null &
  TL_PID=$!
  set +m
  ( sleep "$secs"; echo 1 >"$flag"; kill_group "$TL_PID"; sleep 2; kill_group "$TL_PID" KILL ) >/dev/null 2>&1 &
  TL_WD_PID=$!
  { wait "$TL_PID"; } 2>/dev/null || rc=$?
  # Stop the watchdog before it can wake up: its sleep goes first, so kill the subshell itself first.
  kill "$TL_WD_PID" 2>/dev/null || true
  kill_tree "$TL_WD_PID"
  { wait "$TL_WD_PID"; } 2>/dev/null || true
  TL_PID=""; TL_WD_PID=""
  if [[ "$rc" != 0 && -s "$flag" ]]; then TL_TIMED_OUT=1; rc=255; fi
  rm -f "$flag"
  return "$rc"
}
# reset_control: close the shared ssh connection so the next call opens a new
# one. If the master does not even answer ssh -O exit, kill it (pid from -O check)
# and remove its socket.
reset_control() {
  local out pid sock
  if _tl_run 10 ssh -o "ControlPath=$CONTROL_PATH" -O exit "$DEVDESK" >/dev/null 2>&1; then return 0; fi
  [[ "$TL_TIMED_OUT" == 1 ]] || return 0   # no master running: nothing is stuck
  CAP_ERR=1 cap out _tl_run 5 ssh -o "ControlPath=$CONTROL_PATH" -O check "$DEVDESK" || true
  CAP_ERR=0
  pid="${out#*pid=}"; pid="${pid%%)*}"
  case "$pid" in ''|*[!0-9]*) ;; *) kill -9 "$pid" 2>/dev/null || true ;; esac
  for sock in "${CONTROL_PATH%%%C*}"*; do
    [[ -S "$sock" ]] && rm -f "$sock"
  done
  return 0
}
# ensure_master: make sure the shared connection is up (ssh -O check), else start
# it: ssh -fN with every fd on /dev/null, so the background master (and its
# ProxyCommand) holds nothing of ours. Failure is not fatal: calls then connect
# directly. Master start is a call like any other (time limit, whole group killed).
ensure_master() {
  [[ "$ENSURE_BUSY" == 0 ]] || return 0
  ENSURE_BUSY=1
  if ! _tl_run 10 ssh -o "ControlPath=$CONTROL_PATH" -O check "$DEVDESK" >/dev/null 2>&1; then
    _tl_run "$NET_TIMEOUT" ssh -fN "${MASTER_OPTS[@]}" "$DEVDESK" </dev/null >/dev/null 2>&1 || true
    if [[ "$TL_TIMED_OUT" == 1 ]]; then
      warn "starting the shared ssh connection timed out after ${NET_TIMEOUT}s; calls connect directly"
    fi
  fi
  ENSURE_BUSY=0
}
# tlimit <seconds> <command...>: _tl_run; on a timeout, warn and reset_control.
tlimit() {
  local rc=0
  _tl_run "$@" || rc=$?
  if [[ "$TL_TIMED_OUT" == 1 ]]; then
    warn "${2##*/} timed out after ${1}s; resetting the shared ssh connection"
    reset_control
    TL_TIMED_OUT=1   # reset_control ran calls of its own
  fi
  return "$rc"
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
  if rscp_bulk -q "$LOG" "$DEVDESK:$REMOTE_LOG_DIR/$name" \
     && rssh "cp $(q "$REMOTE_LOG_DIR/$name") $(q "$REMOTE_LOG_DIR/latest.log")"; then
    LOG_SUM_UPLOADED="$sum"
  else
    warn "log upload failed. $ssh_hint"
  fi
}
# shellcheck disable=SC2317,SC2329  # called from the traps below
cleanup() {
  [[ "$CLEANED" == 0 ]] || return 0
  CLEANED=1
  local swept=0
  if [[ -n "$ACTION_PID" ]]; then kill_tree "$ACTION_PID"; ACTION_PID=""; swept=1; fi
  if [[ -n "$PROGRESS_PID" ]]; then kill_tree "$PROGRESS_PID"; PROGRESS_PID=""; fi
  # An ssh/scp call that is running now ignores Ctrl-C (it is a background job).
  [[ -z "$TL_WD_PID" ]] || { kill_tree "$TL_WD_PID"; TL_WD_PID=""; }
  [[ -z "$TL_PID" ]] || { kill_tree "$TL_PID"; TL_PID=""; }
  # Stopped during a build action: stop the devices it left running, as after a timeout.
  if [[ "$swept" == 1 && -f "$DEV_STATE" ]]; then device_sweep after "${ACTION_LOG:-/dev/null}" || true; fi
  stop_monkeydo
  upload_log
  _tl_run 10 ssh -o "ControlPath=$CONTROL_PATH" -O exit "$DEVDESK" >/dev/null 2>&1 || true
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
# check_sdk: find the SDK. Returns 1 with SDK_ERROR set if it is unusable.
SDK_ERROR=""
check_sdk() {
  SDK_ERROR=""
  [[ -f "$SDK_CFG" ]] || { SDK_ERROR="$SDK_CFG not found; install an SDK with the Connect IQ SDK Manager"; return 1; }
  SDK="$(head -n 1 "$SDK_CFG" | tr -d '\r' | sed 's:/*$::')"
  [[ -n "$SDK" ]] || { SDK_ERROR="$SDK_CFG is empty; select an SDK in the SDK Manager"; return 1; }
  [[ -x "$SDK/bin/connectiq" ]] || { SDK_ERROR="connectiq not found under $SDK/bin"; return 1; }
  [[ -x "$SDK/bin/monkeydo" ]] || { SDK_ERROR="monkeydo not found under $SDK/bin"; return 1; }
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
  if ! CAP_ERR=1 cap out rssh_bulk "cd $(q "$REMOTE_DIR") && node tools/match-report/report.mjs \"\$HOME\"/$(q "$fit") -o \"\$HOME\"/$(q "$remote_html")"; then
    # The first line that mentions an error (node prints a stack trace otherwise).
    REPORT_ERROR="$(printf '%s\n' "$out" | grep -i -m 1 'error' || printf '%s\n' "$out" | tail -n 1)"
    REPORT_ERROR="$(printf '%s' "$REPORT_ERROR" | LC_ALL=C tr -c '[:print:]' ' ' | cut -c 1-300)"
    warn "match report for $name failed on $DEVDESK: $REPORT_ERROR"
    return 1
  fi
  mkdir -p "$LOCAL_REPORT_DIR" && chmod 700 "$LOCAL_REPORT_DIR"
  if ! rscp_bulk -q "$DEVDESK:$remote_html" "$LOCAL_REPORT_DIR/$name.html" </dev/null; then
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
    if rscp_bulk -q "$LOCAL_FIT_DIR/$name" "$DEVDESK:$REMOTE_FIT_DIR/$name"; then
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
    if rscp_bulk -q "$f" "$DEVDESK:$REMOTE_LOG_DIR/$name" </dev/null; then
      echo "$name $sum" >>"$LOG_RECORD"
      UPLOADED="$UPLOADED $REMOTE_LOG_DIR/$name"
    else
      warn "log upload of $name failed. $ssh_hint"; rc=1
    fi
  done
  [[ -n "$LOG" && -f "$LOG" ]] && newest="$LOG"   # the running log is "today"
  if [[ -n "$newest" ]]; then
    if rscp_bulk -q "$newest" "$DEVDESK:$REMOTE_LOG_DIR/latest.log" </dev/null; then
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
  if rscp_bulk -q "$png" "$DEVDESK:$REMOTE_RES_DIR/$id.png" </dev/null; then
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
# poll_build: look at bin/futbol.prg on the build host and load it if it is new
# (download, restart monkeydo). Returns 1 with BUILD_ERROR set if that failed.
poll_build() {
  local out hash rc=0
  BUILD_ERROR=""
  cap out rssh "sha256sum $(q "$REMOTE_DIR/bin/futbol.prg")" || rc=$?
  if [[ "$rc" == 255 ]]; then
    BUILD_ERROR="ssh to $DEVDESK failed"
    warn "poll failed. $ssh_hint"; return 1
  elif [[ "$rc" != 0 ]]; then
    BUILD_ERROR="$REMOTE_DIR/bin/futbol.prg not found on $DEVDESK (is it built?)"
    warn "sha256sum of $REMOTE_DIR/bin/futbol.prg failed on $DEVDESK (exit $rc); is it built?"; return 1
  fi
  hash="${out%% *}"
  if [[ -n "$hash" && "$hash" != "$LAST_HASH" ]]; then
    if load_build "$hash"; then LAST_HASH="$hash"
    else BUILD_ERROR="could not download futbol.prg from $DEVDESK"; return 1; fi
  fi
}
# garmin_start: watch mode, lazy start. The first call downloads the build
# host's current bin/futbol.prg, starts the simulator and runs the app (later
# polls then follow new builds). If the download fails but an earlier session's
# futbol.prg is on this Mac, that one runs. Later calls do nothing. Returns 1
# with GARMIN_ERROR set if nothing is running; the next request tries again.
garmin_start() {
  GARMIN_JUST_STARTED=0
  GARMIN_ERROR=""
  [[ "$GARMIN_ON" == 0 ]] || return 0
  if ! check_sdk; then GARMIN_ERROR="$SDK_ERROR"; return 1; fi
  echo "==> Starting the Garmin simulator (first request that needs it)"
  poll_build || true
  if [[ -z "$MONKEYDO_PID" && -f "$LOCAL_PRG" ]]; then
    warn "${BUILD_ERROR:-no new build}; running the futbol.prg from an earlier session"
    reload_prg || true
  fi
  if [[ -z "$MONKEYDO_PID" ]]; then
    GARMIN_ERROR="${BUILD_ERROR:-the app did not start}"
    return 1
  fi
  GARMIN_ON=1
  GARMIN_JUST_STARTED=1
}
# --- build actions (only with --allow-build-actions) -------------------------
# These run scripts from the build host's tree (see "Mailbox build actions and
# trust" in docs/testing.md). The request word only selects one fixed entry in
# action_target; it is never used in a path or a command.
ACT_SCRIPT=""   # script path relative to SRC_DIR
ACT_ARG=""      # its one argument
action_target() {   # action_target <word>: returns 1 if it is not a build word
  ACT_SCRIPT=""; ACT_ARG=""
  case "$1" in
    android-emu-test) ACT_SCRIPT="scripts/android.sh"; ACT_ARG="emu-test" ;;
    apple-core-test)  ACT_SCRIPT="scripts/apple.sh";   ACT_ARG="core-test" ;;
    watch-test)       ACT_SCRIPT="scripts/apple.sh";   ACT_ARG="watch-test" ;;
    watch-ui-test)    ACT_SCRIPT="scripts/apple.sh";   ACT_ARG="watch-ui-test" ;;
    ios-test)         ACT_SCRIPT="scripts/apple.sh";   ACT_ARG="ios-test" ;;
    sync-e2e)         ACT_SCRIPT="scripts/apple.sh";   ACT_ARG="sync-e2e" ;;
    *) return 1 ;;
  esac
}
# make_sync_rules <list file> <rules file>: turn the build host's file list (one
# path per line, relative to REMOTE_DIR) into rsync include rules: "+ /<path>"
# per file, then "+ */" and "- *", so the list decides what ~/futbol-src holds.
# Skipped (counted in SYNC_SKIPPED): paths rsync would read as patterns
# (* ? [ \), paths git printed quoted (unusual characters), absolute paths, ".."
# components, control characters, leading or trailing spaces. Returns 1 if no
# path is left.
SYNC_FILES=0
SYNC_SKIPPED=0
make_sync_rules() {
  local p
  SYNC_FILES=0; SYNC_SKIPPED=0
  : >"$2"
  while IFS= read -r p <&3; do
    [[ -n "$p" ]] || continue
    # shellcheck disable=SC1003  # '\' is a literal backslash here
    case "$p" in
      \"*|/*|*'*'*|*'?'*|*'['*|*'\'*|*[[:cntrl:]]*|' '*|*' '|..|../*|*/..|*/../*)
        SYNC_SKIPPED=$((SYNC_SKIPPED + 1)); continue ;;
    esac
    printf '+ /%s\n' "$p" >>"$2"
    SYNC_FILES=$((SYNC_FILES + 1))
  done 3<"$1"
  printf '%s\n' '+ */' '- *' >>"$2"
  [[ "$SYNC_FILES" -gt 0 ]]
}
# sync_src <log>: make SRC_DIR an exact copy of the build host's file list:
# `git ls-files --cached --others --exclude-standard` plus the git-ignored
# generated garmin/test/Vec*Test.mc and shared/fixtures/match-record/generated/*.json.
# Files not in the list are deleted from SRC_DIR (and only there). Sets
# SYNC_ERROR and returns 1 on failure.
SYNC_ERROR=""
sync_src() {
  local log="$1" list="$SYNC_RULES.list"
  SYNC_ERROR=""
  if [[ -L "$SRC_DIR" ]]; then
    SYNC_ERROR="$SRC_DIR is a symlink; not syncing into it"; return 1
  fi
  if [[ -e "$SRC_DIR" && ! -d "$SRC_DIR" ]]; then
    SYNC_ERROR="$SRC_DIR exists and is not a directory"; return 1
  fi
  if [[ -d "$SRC_DIR" && ! -f "$SRC_OWNED" && -n "$(ls -A "$SRC_DIR" 2>/dev/null)" ]]; then
    SYNC_ERROR="$SRC_DIR exists and was not made by mac-sim.sh; move it away (the sync deletes every file in it that is not on the build host)"
    return 1
  fi
  mkdir -p "$LOCAL_DIR" "$SRC_DIR" && touch "$SRC_OWNED"
  echo "\$ list files in $DEVDESK:$REMOTE_DIR" >>"$log"
  # find, not shell globs: the remote login shell may be zsh, where a glob that
  # matches nothing is an error.
  if ! rssh_bulk "cd $(q "$REMOTE_DIR") && git ls-files --cached --others --exclude-standard && { find garmin/test -maxdepth 1 -type f -name 'Vec*Test.mc' 2>/dev/null; find shared/fixtures/match-record/generated -maxdepth 1 -type f -name '*.json' 2>/dev/null; true; }" \
       </dev/null >"$list" 2>>"$log"; then
    SYNC_ERROR="could not list the files in $REMOTE_DIR on $DEVDESK (ssh failed, or not a git checkout)"; return 1
  fi
  if ! make_sync_rules "$list" "$SYNC_RULES"; then
    SYNC_ERROR="the file list from $DEVDESK:$REMOTE_DIR is empty"; return 1
  fi
  echo "sync: $SYNC_FILES files listed, $SYNC_SKIPPED skipped (names rsync would read as patterns)" >>"$log"
  echo "\$ $RSYNC -a --delete --delete-excluded --prune-empty-dirs --filter='. $SYNC_RULES' $DEVDESK:$REMOTE_DIR/ $SRC_DIR/" >>"$log"
  ensure_master
  if ! tlimit "$BULK_TIMEOUT" "$RSYNC" -a --delete --delete-excluded --prune-empty-dirs --filter=". $SYNC_RULES" \
       -e "$RSYNC_SSH" "$DEVDESK:$REMOTE_DIR/" "$SRC_DIR/" </dev/null >>"$log" 2>&1; then
    SYNC_ERROR="rsync from $DEVDESK:$REMOTE_DIR/ failed (see action.log)"; return 1
  fi
}
# upload_action_dir <id>: upload the regular files at the top of
# LOCAL_RES_DIR/<id>/ to REMOTE_RES_DIR/<id>/. Symlinks, odd names and files
# over MAX_UPLOAD_BYTES are skipped (listed in UPLOAD_SKIPPED). Sets UPLOADED.
UPLOAD_SKIPPED=""
upload_action_dir() {
  local id="$1" dir="$LOCAL_RES_DIR/$1" f name size files=() name_re='^[A-Za-z0-9._-]{1,128}$'
  UPLOADED=""; UPLOAD_SKIPPED=""
  for f in "$dir"/*; do
    name="$(basename "$f")"
    if [[ -L "$f" ]]; then UPLOAD_SKIPPED="$UPLOAD_SKIPPED $(safe_name "$name")"; continue; fi
    [[ -f "$f" ]] || continue
    size="$(file_size_mtime "$f")"; size="${size%% *}"
    if [[ ! "$name" =~ $name_re ]] || [[ -z "$size" ]] || (( size > MAX_UPLOAD_BYTES )); then
      UPLOAD_SKIPPED="$UPLOAD_SKIPPED $(safe_name "$name")"; continue
    fi
    files+=("$f")
    UPLOADED="$UPLOADED $name"
  done
  [[ "${#files[@]}" -gt 0 ]] || return 0
  if ! rssh "mkdir -p $(q "$REMOTE_RES_DIR/$id") && chmod 700 $(q "$REMOTE_RES_DIR/$id")" </dev/null \
     || ! rscp_bulk -q "${files[@]}" "$DEVDESK:$REMOTE_RES_DIR/$id/" </dev/null; then
    UPLOADED=""
    warn "upload of results/$id/ failed. $ssh_hint"
    return 1
  fi
}
# device_sweep <before|after> <log>: run scripts/lib/mac-sweep.sh from SRC_DIR (time limit
# SWEEP_TIMEOUT s). "before" records the simulators, emulators and simulator GUI apps
# (DeviceHub, Simulator) running before the action in DEV_STATE; "after" stops what the action
# left running (also after a timeout, when the action's own EXIT trap was killed) and sets
# DEV_LINE to its check line ("devices after cleanup: ..."). What ran before stays running.
DEV_STATE="$LOCAL_DIR/.devices-before"
DEV_LINE=""
device_sweep() {
  local sweep="$SRC_DIR/scripts/lib/mac-sweep.sh" out
  if [[ ! -f "$sweep" ]]; then
    [[ "$1" == before ]] || DEV_LINE="devices after cleanup: not checked (scripts/lib/mac-sweep.sh not in ~/futbol-src)"
    return 0
  fi
  if [[ "$1" == before ]]; then
    rm -f "$DEV_STATE"
    _tl_run "$SWEEP_TIMEOUT" env LOG="$2" bash "$sweep" before "$DEV_STATE" >>"$2" 2>&1 || true
    return 0
  fi
  out="$(mktemp "${TMPDIR:-/tmp}/futbol-sweep.XXXXXX")" || out="$2.sweep"
  echo "==> Stopping the devices and simulator apps the action left running"
  _tl_run "$SWEEP_TIMEOUT" env LOG="$2" bash "$sweep" after "$DEV_STATE" >"$out" 2>>"$2" || true
  DEV_LINE="$(grep '^devices after cleanup: ' "$out" | tail -n 1)" || true
  [[ -n "$DEV_LINE" ]] || DEV_LINE="devices after cleanup: not checked (the sweep gave no result$([[ "$TL_TIMED_OUT" == 0 ]] || echo ", stopped after ${SWEEP_TIMEOUT}s"); see action.log)"
  rm -f "$out" "$DEV_STATE"
  echo "==> $DEV_LINE"
}
# --- progress of a running build action ---------------------------------------
fmt_secs() {   # fmt_secs <seconds>: "4m10s" (or "45s")
  if (( $1 >= 60 )); then printf '%dm%02ds' $(($1 / 60)) $(($1 % 60)); else printf '%ds' "$1"; fi
}
last_output() {   # last_output <log>: its last non-empty line, printable, at most 160 characters
  awk 'NF { l = $0 } END { print l }' "$1" 2>/dev/null | LC_ALL=C tr -cd '[:print:]\t' | cut -c 1-160
}
# progress_start <id> <word> <log> <elapsed>: write LOCAL_RES_DIR/.<id>.progress
# (a "# " header, then the last PROGRESS_LINES lines of <log> as
# "<line number><TAB><text>") and upload it in the background as
# REMOTE_RES_DIR/<id>.progress (as .<id>.progress.part, then renamed, so the
# requester never reads half a file). The upload uses rscp/rssh and their time
# limits; the action never waits for it. Skipped while the previous upload runs.
progress_start() {
  local id="$1" f="$LOCAL_RES_DIR/.$1.progress" tmp="$REMOTE_RES_DIR/.$1.progress.part"
  if [[ -n "$PROGRESS_PID" ]] && kill -0 "$PROGRESS_PID" 2>/dev/null; then return 0; fi
  if [[ -n "$PROGRESS_PID" ]]; then { wait "$PROGRESS_PID"; } 2>/dev/null || true; PROGRESS_PID=""; fi
  {
    echo "# $2 (request $id) running for $(fmt_secs "$4"), updated $(now)"
    awk -v n="$PROGRESS_LINES" '{ l[NR % n] = $0 } END { for (i = (NR > n ? NR - n + 1 : 1); i <= NR; i++) printf "%d\t%s\n", i, l[i % n] }' "$3" \
      | LC_ALL=C tr -cd '[:print:]\t\n' | cut -c 1-300
  } >"$f" 2>/dev/null || return 0
  (
    if ! { rscp -q "$f" "$DEVDESK:$tmp" </dev/null >/dev/null \
           && rssh "mv -f $(q "$tmp") $(q "$REMOTE_RES_DIR/$id.progress")" </dev/null >/dev/null; }; then
      warn "progress upload for request $id failed (the action keeps running)"
    fi
  ) </dev/null &
  PROGRESS_PID=$!
}
progress_stop() {   # progress_stop <id>: stop a progress upload that is still running
  if [[ -n "$PROGRESS_PID" ]]; then
    kill_tree "$PROGRESS_PID"
    { wait "$PROGRESS_PID"; } 2>/dev/null || true
    PROGRESS_PID=""
  fi
  rm -f "$LOCAL_RES_DIR/.$1.progress"
}
# run_build_action <id> <word> <result file>: sync, run the word's script from
# SRC_DIR as this user (stdin closed, output in results/<id>/action.log, stopped
# after ACTION_TIMEOUT s), stop the devices it left running (device_sweep),
# upload results/<id>/ and write the result file. The script gets
# FUTBOL_RESULT_DIR (where to put summary.txt, logs, screenshots) and
# FUTBOL_ACTION. Result first line: "ok <word> <time>", "needs-user: <step>"
# (a "needs-user: " line in the script's summary.txt) or "error: ...". Its last
# line, under "--- devices ---", is the sweep's check line.
# While the script runs: progress uploads (progress_start) and heartbeat lines.
run_build_action() {
  local id="$1" action="$2" res="$3" dir="$LOCAL_RES_DIR/$1" log script="" rel="" status
  local rc=0 timed_out=0 start i summary elapsed next_progress next_beat
  DEV_LINE=""
  action_target "$action" || { echo "error: unknown action" >"$res"; return 0; }
  rm -rf "$dir"   # id matches ^[A-Za-z0-9_-]{1,64}$ (handle_requests), so this stays in LOCAL_RES_DIR
  mkdir -p "$dir" && chmod 700 "$dir"
  log="$dir/action.log"
  summary="$dir/summary.txt"
  echo "# $action, request $id, started $(now)" >"$log"
  echo "==> Build action $action: syncing $DEVDESK:$REMOTE_DIR into $SRC_DIR"
  if ! sync_src "$log"; then
    echo "error: $action: sync failed: $SYNC_ERROR" >"$summary"
  else
    rel="$ACT_SCRIPT"
    if [[ -f "$SRC_DIR/$ACT_SCRIPT" ]]; then
      script="$SRC_DIR/$ACT_SCRIPT"
    else
      echo "error: $action: $ACT_SCRIPT not found in ~/futbol-src (it is added in phase 3)" >"$summary"
    fi
    if [[ -n "$script" ]]; then
      echo "==> Running $rel${ACT_ARG:+ $ACT_ARG} in $SRC_DIR (log: $log, stopped after ${ACTION_TIMEOUT}s)"
      device_sweep before "$log"
      echo "\$ cd ~/futbol-src && bash $rel${ACT_ARG:+ $ACT_ARG}" >>"$log"
      ( cd "$SRC_DIR" && FUTBOL_RESULT_DIR="$dir" FUTBOL_ACTION="$action" exec bash "$script" ${ACT_ARG:+"$ACT_ARG"} ) \
        </dev/null >>"$log" 2>&1 &
      ACTION_PID=$!
      ACTION_LOG="$log"
      start=$SECONDS
      next_progress=$PROGRESS_SECONDS; next_beat=$HEARTBEAT_SECONDS
      while kill -0 "$ACTION_PID" 2>/dev/null; do
        elapsed=$((SECONDS - start))
        if (( elapsed >= ACTION_TIMEOUT )); then
          timed_out=1
          kill_tree "$ACTION_PID"
          for ((i = 0; i < 10; i++)); do kill -0 "$ACTION_PID" 2>/dev/null || break; sleep 1; done
          kill_tree "$ACTION_PID" KILL
          break
        fi
        if (( elapsed >= next_beat )); then
          echo "==> running $action for $(fmt_secs "$elapsed"), last output: $(last_output "$log")"
          next_beat=$((elapsed + HEARTBEAT_SECONDS))
        fi
        if (( elapsed >= next_progress )); then
          progress_start "$id" "$action" "$log" "$elapsed"
          next_progress=$((elapsed + PROGRESS_SECONDS))
        fi
        sleep 2
      done
      wait "$ACTION_PID" 2>/dev/null || rc=$?
      ACTION_PID=""
      progress_stop "$id"
      echo "# exit $rc after $((SECONDS - start))s$([[ "$timed_out" == 0 ]] || echo ", stopped at the ${ACTION_TIMEOUT}s limit")" >>"$log"
      # Scripts without their own summary.txt: the end of the log.
      [[ -s "$summary" ]] || tail -n 20 "$log" >"$summary"
      device_sweep after "$log"
    fi
  fi
  if [[ -z "$script" ]]; then
    status="$(head -n 1 "$summary")"
  elif [[ "$timed_out" == 1 ]]; then
    status="error: $action timed out after ${ACTION_TIMEOUT}s (stopped)"
  elif status="$(grep -m 1 '^needs-user: ' "$summary")"; then
    :
  elif [[ "$rc" == 0 ]]; then
    status="ok $action $(now)"
  else
    status="error: $action failed (exit $rc)"
  fi
  echo "==> Request $id: uploading results (results/$id/)"
  upload_action_dir "$id" || true
  {
    echo "$status"
    echo "action: $action${rel:+ ($rel${ACT_ARG:+ $ACT_ARG})}"
    if [[ -n "$UPLOADED" ]]; then echo "files in ~/$REMOTE_RES_DIR/$id/:$UPLOADED"
    else echo "files: upload to ~/$REMOTE_RES_DIR/$id/ failed or nothing to upload"; fi
    [[ -z "$UPLOAD_SKIPPED" ]] || echo "not uploaded (symlink, odd name or over 100 MB):$UPLOAD_SKIPPED"
    echo "--- summary ---"
    LC_ALL=C tr -cd '[:print:]\t\n' <"$summary" | head -n 100 | cut -c 1-300
    if [[ -n "$DEV_LINE" ]]; then
      echo "--- devices ---"
      printf '%s\n' "$DEV_LINE" | LC_ALL=C tr -cd '[:print:]\t\n' | cut -c 1-600
    fi
  } >"$res"
  echo "==> Build action $action: $status"
}
# send_result <id>: deliver LOCAL_RES_DIR/<id>.txt: upload it under a temporary
# name (so the requester never sees a partial file), move it into place and only
# then delete the request (and the build action's progress file), all in that
# order. Tries twice: a call that hit its time limit has already reset the shared
# ssh connection, so the second try opens a new one. Returns 1 if both tries failed.
send_result() {
  local id="$1" try tmp="$REMOTE_RES_DIR/.$1.txt.part"
  echo "==> Request $id: delivering result"
  for try in 1 2; do
    if rscp -q "$LOCAL_RES_DIR/$id.txt" "$DEVDESK:$tmp" </dev/null \
       && rssh "mv -f $(q "$tmp") $(q "$REMOTE_RES_DIR/$id.txt") && rm -f $(q "$REMOTE_REQ_DIR/$id.req") $(q "$REMOTE_RES_DIR/$id.progress") $(q "$REMOTE_RES_DIR/.$id.progress.part")" </dev/null; then
      return 0
    fi
    [[ "$try" == 2 ]] || warn "result upload for request $id failed; resetting the connection and retrying once"
    [[ "$try" == 2 || "$TL_TIMED_OUT" == 1 ]] || reset_control   # a time-out has reset it already
  done
  return 1
}
# handle_request <id>: read one request, run its allowlisted action, upload the
# result, then delete the request. The request text is only compared, never run.
handle_request() {
  local id="$1" content action shown res first latest
  cap content rssh "head -c 64 $(q "$REMOTE_REQ_DIR/$id.req")" \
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
      # Needs the simulator window: start the simulator and the app if not yet.
      if garmin_start; then
        [[ "$GARMIN_JUST_STARTED" == 0 ]] || sleep 3   # let the app draw its first screen
        take_screenshot "$id" "$res"
      else
        echo "error: could not start the Garmin simulator: $GARMIN_ERROR" >"$res"
      fi ;;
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
      if ! cap latest rssh "ls -1 $(q "$REMOTE_FIT_DIR")"; then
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
      if [[ "$GARMIN_ON" == 0 ]]; then   # not started yet: this loads the current build
        if garmin_start; then echo "ok reload $(now)" >"$res"
        else echo "error: could not start the Garmin simulator: $GARMIN_ERROR" >"$res"; fi
      elif reload_prg; then echo "ok reload $(now)" >"$res"
      else echo "error: no $LOCAL_PRG to reload" >"$res"; fi ;;
    ping)
      echo "ok ping $(now)" >"$res" ;;
    android-emu-test|apple-core-test|watch-test|watch-ui-test|ios-test|sync-e2e)
      if [[ "$ALLOW_BUILD" == 1 ]]; then
        run_build_action "$id" "$action" "$res"
      else
        echo "error: build actions not enabled" >"$res"
      fi ;;
    *)
      echo "error: unknown action" >"$res" ;;
  esac
  # Never lose a result: if it cannot be delivered, keep it and send it again on
  # the next poll (handle_requests), without running the action again.
  if send_result "$id"; then
    echo "==> Request $id: result delivered"
  else
    : >"$LOCAL_RES_DIR/$id.pending"
    warn "RESULT OF REQUEST $id NOT DELIVERED ($shown). It is kept in $res and sent again on the next poll. $ssh_hint"
  fi
}
handle_requests() {
  [[ "$UPLOAD" == 1 ]] || return 0
  ensure_remote_sim_dirs || return 0
  local out file id id_re='^[A-Za-z0-9_-]{1,64}$'
  # Results that could not be delivered earlier go first.
  for file in "$LOCAL_RES_DIR"/*.pending; do
    [[ -f "$file" ]] || continue
    id="$(basename "$file" .pending)"
    if [[ ! "$id" =~ $id_re || ! -f "$LOCAL_RES_DIR/$id.txt" ]]; then rm -f "$file"; continue; fi
    if send_result "$id"; then
      rm -f "$file"
      echo "==> Delivered the result of request $id (it failed earlier)"
    else
      warn "RESULT OF REQUEST $id STILL NOT DELIVERED; trying again on the next poll. $ssh_hint"
    fi
  done
  cap out rssh "ls -1 $(q "$REMOTE_REQ_DIR")" || { warn "request poll failed. $ssh_hint"; return 0; }
  [[ -n "$out" ]] || return 0
  while IFS= read -r file <&3; do
    [[ "$file" == *.req ]] || continue
    id="${file%.req}"
    [[ "$id" =~ $id_re ]] || continue   # ignore anything that is not <id>.req
    [[ ! -e "$LOCAL_RES_DIR/$id.pending" ]] || continue   # already done, result being redelivered
    handle_request "$id"
  done 3<<<"$out"
}
# --- watch mode --------------------------------------------------------------
# load_build <remote hash>: download, verify, restart monkeydo. Returns 1 to retry next poll.
load_build() {
  local want="$1" got
  if ! rscp_bulk -q "$DEVDESK:$REMOTE_DIR/bin/futbol.prg" "$LOCAL_PRG.part"; then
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
  local rc
  if [[ "$GARMIN_ON" == 1 ]]; then
    echo "==> Watching $DEVDESK:$REMOTE_DIR/bin/futbol.prg every ${POLL_SECONDS}s (Ctrl-C to stop)"
  else
    echo "==> Watching $DEVDESK:$REMOTE_DIR every ${POLL_SECONDS}s (Ctrl-C to stop)"
    echo "==> Garmin simulator not started: a screenshot or reload request starts it (or restart with --garmin)"
    check_sdk || warn "$SDK_ERROR (screenshot and reload requests will fail until this is fixed)"
  fi
  [[ "$UPLOAD" == 1 ]] && echo "==> Uploading new FIT files to ~/$REMOTE_FIT_DIR/ (match reports: $LOCAL_REPORT_DIR/); requests: ~/$REMOTE_REQ_DIR/"
  if [[ "$ALLOW_BUILD" == 1 && "$UPLOAD" == 1 ]]; then
    echo "==> Build actions ON: requests may sync $DEVDESK:$REMOTE_DIR into $SRC_DIR and run its scripts as $(id -un) (limit ${ACTION_TIMEOUT}s each)"
  fi
  while :; do
    if [[ "$GARMIN_ON" == 1 ]]; then poll_build || true; fi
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
  if [[ "$GARMIN" == 0 && "$UPLOAD" == 0 ]]; then
    echo "==> --no-upload: no requests are read, so the simulator starts now (as with --garmin)"
    GARMIN=1
  fi
  if [[ "$GARMIN" == 1 ]]; then
    check_sdk || die "$SDK_ERROR"
    ensure_sim
    GARMIN_ON=1
  fi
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
check_sdk || die "$SDK_ERROR"
ensure_sim
new_log "$(local_sha "$LOCAL_PRG")"
echo "==> Running $LOCAL_PRG on $DEVICE (log: $LOG)"
start_monkeydo
rc=0
wait "$MONKEYDO_PID" || rc=$?
MONKEYDO_PID=""
sleep 1   # let tail print the last lines
exit "$rc"   # the EXIT trap stops tail and uploads the log
