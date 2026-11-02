#!/usr/bin/env bash
# Runs inside the futbol-ciq-sim image (see Dockerfile); invoked by
# `scripts/build.sh run-tests`. Starts the Connect IQ simulator under xvfb-run,
# waits for it to listen, then runs `monkeydo <prg> <device> -t`.
#
# Usage: run-in-container.sh <prg> <device>
# Env:   SIM_READY_TIMEOUT (s, default 60), TEST_TIMEOUT (s, default 300)
#
# monkeydo exits non-zero even when every test passes, so the result is taken
# from its summary line: success only on "PASSED (passed=N, failed=0, errors=0)"
# with N >= 1. Anything else (FAILED, errors, no summary, timeout) exits 1.
set -euo pipefail
PRG="$1"
DEVICE="$2"
SIM_READY_TIMEOUT="${SIM_READY_TIMEOUT:-60}"
TEST_TIMEOUT="${TEST_TIMEOUT:-300}"
SIM_PORT=1234
SDK_ROOT="$(head -n 1 "$HOME/.Garmin/ConnectIQ/current-sdk.cfg" | tr -d '\r' | sed 's:/*$::')"
SIM_LOG="$(mktemp /tmp/sim.XXXXXX.log)"
OUT_LOG="$(mktemp /tmp/monkeydo.XXXXXX.log)"
die() { echo "run-tests: error: $*" >&2; exit 1; }

[[ -x "$SDK_ROOT/bin/connectiq" ]] || die "connectiq not found under $SDK_ROOT/bin"
[[ -f "$PRG" ]] || die "$PRG not found"

xvfb-run -a -s "-screen 0 1280x1024x24" "$SDK_ROOT/bin/connectiq" >"$SIM_LOG" 2>&1 &
sim_pid=$!

ready=0
for ((i = 0; i < SIM_READY_TIMEOUT; i++)); do
  kill -0 "$sim_pid" 2>/dev/null || { cat "$SIM_LOG" >&2; die "simulator exited during startup"; }
  if (echo >"/dev/tcp/127.0.0.1/$SIM_PORT") 2>/dev/null; then ready=1; break; fi
  sleep 1
done
[[ "$ready" == 1 ]] || { cat "$SIM_LOG" >&2; die "simulator not listening on port $SIM_PORT after ${SIM_READY_TIMEOUT}s"; }
echo "Simulator ready after ${i}s"
sleep 2  # let the simulator finish its device setup after the socket opens

set +e
timeout "$TEST_TIMEOUT" "$SDK_ROOT/bin/monkeydo" "$PRG" "$DEVICE" -t 2>&1 | tee "$OUT_LOG"
rc=${PIPESTATUS[0]}
set -e
[[ "$rc" != 124 ]] || die "monkeydo timed out after ${TEST_TIMEOUT}s"

if grep -Eq '^PASSED \(passed=[1-9][0-9]*, failed=0, errors=0\)' "$OUT_LOG"; then
  echo "run-tests: all tests passed"
  exit 0
fi
echo "run-tests: tests failed or no result summary (monkeydo exit $rc)" >&2
exit 1
