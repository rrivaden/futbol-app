#!/usr/bin/env bash
# Build helper for the Futbol Connect IQ app (vivoactive3m, SDK 9.3.0).
#
# Usage: scripts/build.sh <key|release|test|run-tests|run-tests-batched|tour|tour-shots|help>
#
# Typecheck flag: in SDK 9.3.0 `monkeyc --help` lists `-l,--typecheck <arg>`
# with levels 0=off, 1=gradual, 2=informative, 3=strict. We build at 2.
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEVICE="vivoactive3m"
CIQ_HOME="${CIQ_HOME:-$HOME/.Garmin/ConnectIQ}"
SDK_CFG="$CIQ_HOME/current-sdk.cfg"
DEVICE_DIR="$CIQ_HOME/Devices/$DEVICE"
KEY_DER="$PROJECT_ROOT/developer_key.der"
KEY_PEM="$PROJECT_ROOT/developer_key.pem"
GARMIN_DIR="$PROJECT_ROOT/garmin"
JUNGLE="$GARMIN_DIR/monkey.jungle"
BIN_DIR="$PROJECT_ROOT/bin"
TYPECHECK_LEVEL=2
SIM_DOCKER_DIR="$PROJECT_ROOT/tools/sim-docker"
SIM_IMAGE="futbol-ciq-sim:9.3.0"

die() { echo "build.sh: error: $*" >&2; exit 1; }

usage() {
  cat <<EOF
Usage: scripts/build.sh <command>

Commands:
  key        Generate developer_key.der (and .pem) with openssl if missing.
             Existing keys are never overwritten.
  release    Build bin/futbol.prg for $DEVICE (typecheck level $TYPECHECK_LEVEL).
  test       Build bin/futbol-test.prg with Run No Evil tests (--unit-test).
             test, run-tests and run-tests-batched first run
             'scripts/vectors.sh gen' (writes garmin/test/Vec*Test.mc).
  run-tests  Build the test .prg, then run it headless in Docker ($SIM_IMAGE:
             Ubuntu 22.04 + Xvfb, SDK mounted read-only) with
             'monkeydo bin/futbol-test.prg $DEVICE -t'. Exits non-zero unless
             every test passes.
  run-tests-batched
             Split garmin/test/*.mc (sorted by name) into batches of at most
             \$TEST_BATCH_SIZE test files. Helper files without tests
             (Fakes.mc, Prng.mc) go into every batch; test files sharing a
             helper class (e.g. ScoreRig) stay in one batch. Builds each batch
             to bin/futbol-test-batchK.prg (--unit-test, size-checked), runs
             each in its own fresh container, prints one line per batch and
             a TOTAL. Exits non-zero if any batch fails to build, fails a
             test or reports no result. Logs: bin/test-batches/.
  tour       Build bin/futbol-tour.prg: the app plus the (:tour) screenshot
             script (garmin/source/ui/Tour.mc), fake time/metrics/recorder. Never
             part of 'release' or 'test'.
  tour-shots Build the tour .prg, run it (no -t) in the simulator under Xvfb
             in Docker and save one PNG per "TOUR n name" log line to
             \$TOUR_OUT (default: ~/futbol-sim/tour), plus sheet1.png and
             sheet2.png (4x3 contact sheets of the cropped watch face).
  help       Show this help.

Environment:
  CIQ_HOME           Connect IQ home (default: ~/.Garmin/ConnectIQ)
  SIM_READY_TIMEOUT  Seconds to wait for the simulator to start (default: 60)
  TEST_TIMEOUT       Seconds allowed for the test run (default: 900; per
                     batch for run-tests-batched)
  TEST_BATCH_SIZE    Max test files per batch for run-tests-batched (default: 15)
  TOUR_OUT           tour-shots output dir (default: ~/futbol-sim/tour)
  TOUR_TIMEOUT       Seconds allowed for the tour run (default: 600)

Fallback without Docker (macOS SDK 9.3.0, after 'scripts/build.sh test'):
  connectiq &
  monkeydo bin/futbol-test.prg $DEVICE -t
EOF
}

# Resolve monkeyc: PATH first, then the SDK root named in current-sdk.cfg.
find_monkeyc() {
  if command -v monkeyc >/dev/null 2>&1; then
    MONKEYC="$(command -v monkeyc)"
    return
  fi
  [[ -f "$SDK_CFG" ]] || die "monkeyc not on PATH and $SDK_CFG not found; install Connect IQ SDK 9.3.0 via the SDK Manager"
  local sdk_root
  sdk_root="$(head -n 1 "$SDK_CFG" | tr -d '\r' | sed 's:/*$::')"
  [[ -n "$sdk_root" ]] || die "$SDK_CFG is empty; select an SDK in the SDK Manager"
  MONKEYC="$sdk_root/bin/monkeyc"
  [[ -x "$MONKEYC" ]] || die "monkeyc not found at $MONKEYC (SDK root from $SDK_CFG)"
}

check_device() {
  [[ -d "$DEVICE_DIR" ]] || die "device files for $DEVICE missing: $DEVICE_DIR not found; download $DEVICE in the SDK Manager"
  [[ -f "$DEVICE_DIR/compiler.json" ]] || die "device files for $DEVICE incomplete: $DEVICE_DIR/compiler.json missing; re-download $DEVICE in the SDK Manager"
}

check_key() {
  [[ -f "$KEY_DER" ]] || die "signing key $KEY_DER missing; run: scripts/build.sh key"
}

cmd_key() {
  if [[ -f "$KEY_DER" ]]; then
    echo "developer_key.der already exists; leaving it unchanged."
    return
  fi
  command -v openssl >/dev/null 2>&1 || die "openssl not found on PATH"
  if [[ ! -f "$KEY_PEM" ]]; then
    openssl genrsa -out "$KEY_PEM" 4096
  fi
  openssl pkcs8 -topk8 -inform PEM -outform DER -in "$KEY_PEM" -out "$KEY_DER" -nocrypt
  echo "Created $KEY_DER"
}

# compile <output.prg> [extra monkeyc args...]
compile() {
  local out="$1"; shift
  find_monkeyc
  check_device
  check_key
  mkdir -p "$BIN_DIR"
  cd "$PROJECT_ROOT"
  "$MONKEYC" -d "$DEVICE" -f "$JUNGLE" -o "$out" -y "$KEY_DER" -l "$TYPECHECK_LEVEL" "$@"
  [[ -f "$out" ]] || die "monkeyc reported success but $out was not produced"
  echo "Built $out"
  check_size "$out"
}
# check_size <file.prg>: compare the .prg size with the Req 10.5 budget (75%
# of the watchApp memoryLimit in compiler.json). Warns above 90% of the budget;
# never fails the build. The .prg size is only a proxy for peak memory, which
# a debug build logs as "I/FutbolApp: mem peak ..." once a minute.
check_size() {
  local prg="$1" limit size budget
  limit="$(python3 -c 'import json,sys; print(next(t["memoryLimit"] for t in json.load(open(sys.argv[1]))["appTypes"] if t["type"]=="watchApp"))' "$DEVICE_DIR/compiler.json" 2>/dev/null)" || limit=""
  if [[ -z "$limit" ]]; then
    echo "WARNING: could not read watchApp memoryLimit from $DEVICE_DIR/compiler.json; size check skipped" >&2
    return 0
  fi
  size="$(wc -c < "$prg" | tr -d ' ')"
  budget=$(( limit * 75 / 100 ))
  echo "Size: $(basename "$prg") $size bytes, budget $budget bytes (75% of $limit), $(( size * 100 / budget ))% of budget"
  if (( size * 10 > budget * 9 )); then
    echo "WARNING: $(basename "$prg") is above 90% of the memory budget" >&2
  fi
  return 0
}

cmd_release() { compile "$BIN_DIR/futbol.prg"; }

# Regenerate garmin/test/Vec*Test.mc from shared/vectors/ (design 5.4) before
# any test build. 'run-tests' gets this through cmd_test.
gen_vectors() {
  "$PROJECT_ROOT/scripts/vectors.sh" gen || die "scripts/vectors.sh gen failed; fix the vectors before building tests (log: bin/vectors/gen.log)"
}

cmd_test() { gen_vectors; compile "$BIN_DIR/futbol-test.prg" --unit-test; }
# Screenshot tour build: same sources plus garmin/tour.jungle, which swaps the
# excluded annotation from `tour` to `notour` (see garmin/monkey.jungle).
cmd_tour() { JUNGLE="$GARMIN_DIR/monkey.jungle;$GARMIN_DIR/tour.jungle" compile "$BIN_DIR/futbol-tour.prg"; }

# Build the --unit-test .prg on the host (required gate), then run it in the
# headless simulator container: tools/sim-docker/run-in-container.sh starts
# `connectiq` under xvfb-run and runs `monkeydo <prg> $DEVICE -t`.
# CIQ_HOME and the project are bind-mounted read-only at their host paths; the
# container HOME is a tmpfs so the simulator has somewhere to write.
cmd_run_tests() {
  cmd_test
  command -v docker >/dev/null 2>&1 || die "docker not found on PATH (needed for the headless simulator; see 'help' for the Mac fallback)"
  docker info >/dev/null 2>&1 || die "docker daemon not reachable (try: sudo systemctl start docker)"
  echo "Building simulator image $SIM_IMAGE (cached after first run)..."
  docker build -q -t "$SIM_IMAGE" "$SIM_DOCKER_DIR" >/dev/null || die "docker build of $SIM_IMAGE failed"
  SIM_CONTAINER="futbol-sim-$$"
  # The simulator reads $HOME/.Garmin/ConnectIQ; current-sdk.cfg holds an
  # absolute SDK path, so a non-default CIQ_HOME is also mounted at its own path.
  local extra_mounts=()
  if [[ "$CIQ_HOME" != "$HOME/.Garmin/ConnectIQ" ]]; then
    extra_mounts=(-v "${CIQ_HOME}:${CIQ_HOME}:ro")
  fi
  trap 'docker rm -f "$SIM_CONTAINER" >/dev/null 2>&1 || true' EXIT
  trap 'exit 130' INT TERM
  docker run --rm --name "$SIM_CONTAINER" \
    --user "$(id -u):$(id -g)" \
    -e HOME="$HOME" \
    -e SIM_READY_TIMEOUT="${SIM_READY_TIMEOUT:-60}" \
    -e TEST_TIMEOUT="${TEST_TIMEOUT:-900}" \
    --tmpfs "${HOME}:exec,uid=$(id -u),gid=$(id -g)" \
    -v "${CIQ_HOME}:${HOME}/.Garmin/ConnectIQ:ro" \
    ${extra_mounts[@]+"${extra_mounts[@]}"} \
    -v "${PROJECT_ROOT}:${PROJECT_ROOT}:ro" \
    -w "$PROJECT_ROOT" \
    "$SIM_IMAGE" \
    bash "$SIM_DOCKER_DIR/run-in-container.sh" "$BIN_DIR/futbol-test.prg" "$DEVICE"
}

# Shared docker invocation for the simulator image. Args: extra docker run
# options..., then -- and the command to run in the container.
docker_sim() {
  command -v docker >/dev/null 2>&1 || die "docker not found on PATH (needed for the headless simulator; see 'help' for the Mac fallback)"
  docker info >/dev/null 2>&1 || die "docker daemon not reachable (try: sudo systemctl start docker)"
  echo "Building simulator image $SIM_IMAGE (cached after first run)..."
  docker build -q -t "$SIM_IMAGE" "$SIM_DOCKER_DIR" >/dev/null || die "docker build of $SIM_IMAGE failed"
}
# Tour screenshots: CIQ_HOME and the project stay read-only; only TOUR_OUT is
# mounted writable.
cmd_tour_shots() {
  cmd_tour
  docker_sim
  local out="${TOUR_OUT:-$HOME/futbol-sim/tour}"
  mkdir -p "$out"
  SIM_CONTAINER="futbol-tour-$$"
  local extra_mounts=()
  if [[ "$CIQ_HOME" != "$HOME/.Garmin/ConnectIQ" ]]; then
    extra_mounts=(-v "${CIQ_HOME}:${CIQ_HOME}:ro")
  fi
  trap 'docker rm -f "$SIM_CONTAINER" >/dev/null 2>&1 || true' EXIT
  trap 'exit 130' INT TERM
  local rc=0
  docker run --rm --name "$SIM_CONTAINER" \
    --user "$(id -u):$(id -g)" \
    -e HOME="$HOME" \
    -e SIM_READY_TIMEOUT="${SIM_READY_TIMEOUT:-60}" \
    -e TOUR_TIMEOUT="${TOUR_TIMEOUT:-600}" \
    --tmpfs "${HOME}:exec,uid=$(id -u),gid=$(id -g)" \
    -v "${CIQ_HOME}:${HOME}/.Garmin/ConnectIQ:ro" \
    ${extra_mounts[@]+"${extra_mounts[@]}"} \
    -v "${PROJECT_ROOT}:${PROJECT_ROOT}:ro" \
    -v "${out}:/out" \
    -w "$PROJECT_ROOT" \
    "$SIM_IMAGE" \
    bash "$SIM_DOCKER_DIR/tour.sh" "$BIN_DIR/futbol-tour.prg" "$DEVICE" /out || rc=$?
  echo "Screenshots in $out:"
  ls -l "$out"/*.png 2>/dev/null || echo "  (none)"
  return "$rc"
}
# plan_test_batches <batch size>: print one line per batch, each a
# space-separated list of garmin/test/ file names (sorted by name, at most N test
# files per batch) followed by every shared helper file.
#  - Helper files: garmin/test/*.mc with no test function (no `logger as
#    Test.Logger` parameter), e.g. Fakes.mc and Prng.mc. They go into every
#    batch and do not count toward N.
#  - A test file that also defines a top-level class/module used by another
#    test file (e.g. ScoreRig in MatchControllerScoreTest.mc, used by
#    InputPolicyTapHalvesTest.mc) cannot be copied into every batch without
#    running its tests twice, so those files are kept together in one batch.
#    Such a group counts as its size toward N; a group larger than N gets a
#    batch of its own.
plan_test_batches() {
  python3 - "$GARMIN_DIR/test" "$1" <<'PY'
import os, re, sys
test_dir, n = sys.argv[1], int(sys.argv[2])
if n < 1:
    sys.exit("TEST_BATCH_SIZE must be >= 1")
files = sorted(f for f in os.listdir(test_dir) if f.endswith(".mc"))
code = {}
for f in files:
    with open(os.path.join(test_dir, f), encoding="utf-8") as fh:
        code[f] = "\n".join(l.split("//", 1)[0] for l in fh.read().splitlines())
helpers = [f for f in files if not re.search(r"logger\s+as\s+Test\.Logger", code[f])]
tests = [f for f in files if f not in helpers]
parent = {f: f for f in tests}
def find(f):
    while parent[f] != f:
        parent[f] = parent[parent[f]]
        f = parent[f]
    return f
decl = re.compile(r"^(?:\(:\w+\)\s*)?(?:class|module)\s+([A-Za-z_]\w*)", re.M)
for f in tests:
    for name in decl.findall(code[f]):
        for g in tests:
            if g != f and re.search(r"\b%s\b" % re.escape(name), code[g]):
                parent[find(g)] = find(f)
batches, cur, seen = [], [], set()
for f in tests:  # a group is placed where its first (by name) file falls
    root = find(f)
    if root in seen:
        continue
    seen.add(root)
    g = [x for x in tests if find(x) == root]
    if cur and len(cur) + len(g) > n:
        batches.append(cur)
        cur = []
    cur += g
if cur:
    batches.append(cur)
for b in batches:
    print(" ".join(b + helpers))
PY
}

# Build and run one simulator container for a .prg; output goes to <log>.
# Same docker options as cmd_run_tests. Returns the container's exit code.
run_prg_in_sim() {
  local prg="$1" log="$2" name="$3"
  local extra_mounts=()
  if [[ "$CIQ_HOME" != "$HOME/.Garmin/ConnectIQ" ]]; then
    extra_mounts=(-v "${CIQ_HOME}:${CIQ_HOME}:ro")
  fi
  SIM_CONTAINER="$name"
  local rc=0
  docker run --rm --name "$SIM_CONTAINER" \
    --user "$(id -u):$(id -g)" \
    -e HOME="$HOME" \
    -e SIM_READY_TIMEOUT="${SIM_READY_TIMEOUT:-60}" \
    -e TEST_TIMEOUT="${TEST_TIMEOUT:-900}" \
    --tmpfs "${HOME}:exec,uid=$(id -u),gid=$(id -g)" \
    -v "${CIQ_HOME}:${HOME}/.Garmin/ConnectIQ:ro" \
    ${extra_mounts[@]+"${extra_mounts[@]}"} \
    -v "${PROJECT_ROOT}:${PROJECT_ROOT}:ro" \
    -w "$PROJECT_ROOT" \
    "$SIM_IMAGE" \
    bash "$SIM_DOCKER_DIR/run-in-container.sh" "$prg" "$DEVICE" >"$log" 2>&1 || rc=$?
  return "$rc"
}

# Split garmin/test/*.mc into batches (plan_test_batches), build each to
# bin/futbol-test-batchK.prg from a generated jungle, and run each in its own
# fresh simulator container. Prints one result line per batch and a TOTAL.
# Per-batch build/run logs: bin/test-batches/batchK.{build,run}.log.
cmd_run_tests_batched() {
  local size="${TEST_BATCH_SIZE:-15}"
  [[ "$size" =~ ^[1-9][0-9]*$ ]] || die "TEST_BATCH_SIZE must be a positive integer (got '$size')"
  gen_vectors
  local work="$BIN_DIR/test-batches"
  rm -rf "$work"
  mkdir -p "$work"
  local plan
  plan="$(plan_test_batches "$size")" || die "could not plan test batches"
  [[ -n "$plan" ]] || die "no test files found in $GARMIN_DIR/test"

  # Build every batch first so a compile error fails fast, before Docker.
  # Each batch jungle overlays garmin/monkey.jungle and replaces only the source
  # path: garmin/source/ plus a directory holding copies of that batch's files.
  local k=0 line f nfiles prgs=() fail=0
  while IFS= read -r line; do
    k=$((k + 1))
    local dir="$work/batch$k"
    mkdir -p "$dir"
    nfiles=0
    for f in $line; do cp "$GARMIN_DIR/test/$f" "$dir/"; nfiles=$((nfiles + 1)); done
    printf 'base.sourcePath = %s;%s\n' "$GARMIN_DIR/source" "$dir" > "$work/batch$k.jungle"
    echo "Batch $k: $nfiles files (incl. helpers): $line"
    local prg="$BIN_DIR/futbol-test-batch$k.prg"
    rm -f "$prg"
    if ( JUNGLE="$JUNGLE;$work/batch$k.jungle" compile "$prg" --unit-test ) >"$work/batch$k.build.log" 2>&1; then
      grep -E '^(Size:|WARNING:)' "$work/batch$k.build.log" || true
      prgs+=("$prg")
    else
      echo "Batch $k: BUILD FAILED (log: $work/batch$k.build.log)" >&2
      tail -n 20 "$work/batch$k.build.log" >&2
      fail=1
    fi
  done <<< "$plan"
  (( fail == 0 )) || die "one or more test batches failed to build"

  docker_sim
  trap 'docker rm -f "$SIM_CONTAINER" >/dev/null 2>&1 || true' EXIT
  trap 'exit 130' INT TERM
  local tp=0 tf=0 te=0 results=() res p fl er
  for ((k = 1; k <= ${#prgs[@]}; k++)); do
    local log="$work/batch$k.run.log" rc=0
    echo "Running batch $k in a fresh container..."
    run_prg_in_sim "${prgs[k-1]}" "$log" "futbol-sim-$$-b$k" || rc=$?
    res="$(grep -Eo '^(PASSED|FAILED) \(passed=[0-9]+, failed=[0-9]+, errors=[0-9]+\)' "$log" | tail -n 1 || true)"
    if [[ -z "$res" ]]; then
      results+=("batch$k: NO RESULT (exit $rc, log: $log)")
      echo "Batch $k reported no result; log tail:" >&2
      tail -n 20 "$log" >&2
      fail=1
      continue
    fi
    p="$(sed -E 's/.*passed=([0-9]+).*/\1/' <<< "$res")"
    fl="$(sed -E 's/.*failed=([0-9]+).*/\1/' <<< "$res")"
    er="$(sed -E 's/.*errors=([0-9]+).*/\1/' <<< "$res")"
    tp=$((tp + p)); tf=$((tf + fl)); te=$((te + er))
    results+=("batch$k: $res")
    if [[ "$res" != PASSED* || "$fl" != 0 || "$er" != 0 || "$p" == 0 || "$rc" != 0 ]]; then
      echo "Batch $k failed (exit $rc); failing lines:" >&2
      grep -E 'FAIL|ERROR' "$log" | head -n 20 >&2 || true
      fail=1
    fi
  done
  echo "=== Batched test results ==="
  printf '%s\n' "${results[@]}"
  echo "TOTAL passed=$tp failed=$tf errors=$te"
  (( fail == 0 )) || die "batched test run failed"
}

main() {
  local cmd="${1:-help}"
  case "$cmd" in
    key)       cmd_key ;;
    release)   cmd_release ;;
    test)      cmd_test ;;
    run-tests) cmd_run_tests ;;
    run-tests-batched) cmd_run_tests_batched ;;
    tour)      cmd_tour ;;
    tour-shots) cmd_tour_shots ;;
    help|-h|--help) usage ;;
    *) usage >&2; die "unknown command: $cmd" ;;
  esac
}

# tools/vectorgen/capture.sh sources this file for compile, docker_sim and
# run_prg_in_sim; main runs only when the script is executed.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
