#!/usr/bin/env bash
# Behaviour_Vector helper (task 2.2, Requirements 11.3, 11.6).
#
# Usage: scripts/vectors.sh <check|gen|help>
#
# Both commands run 'npm ci' in tools/vectorgen first when node_modules is
# missing or older than package-lock.json. Full output goes to
# bin/vectors/<command>.log; the summary lines are printed.
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL_DIR="$PROJECT_ROOT/tools/vectorgen"
GEN="$TOOL_DIR/gen.mjs"
LOG_DIR="$PROJECT_ROOT/bin/vectors"
die() { echo "vectors.sh: error: $*" >&2; exit 1; }
usage() {
  cat <<EOF
Usage: scripts/vectors.sh <command>
Commands:
  check  Validate shared/vectors/*.json against shared/vectors/vector.schema.json
         (an empty set passes) and shared/fixtures/match-record/*.json against
         shared/schema/match-record.schema.json (valid-* must pass; invalid-*
         with a schema rule must fail at that rule). Writes nothing.
  gen    Validate the vectors, delete stale garmin/test/Vec*Test.mc, then write
         garmin/test/Vec<Name>Test.mc for every vector file targeting garmin.
  help   Show this help.
Logs: bin/vectors/<command>.log
EOF
}
# npm ci when node_modules is missing or older than package-lock.json.
ensure_deps() {
  command -v node >/dev/null || die "node not found on PATH"
  command -v npm >/dev/null || die "npm not found on PATH"
  local stamp="$TOOL_DIR/node_modules/.package-lock.json"
  if [[ ! -d "$TOOL_DIR/node_modules" || ! -f "$stamp" || "$TOOL_DIR/package-lock.json" -nt "$stamp" ]]; then
    echo "npm ci in tools/vectorgen"
    ( cd "$TOOL_DIR" && npm ci --no-audit --no-fund ) >>"$LOG" 2>&1 \
      || { tail -n 20 "$LOG" >&2; die "npm ci failed (log: $LOG)"; }
  fi
}
# Runs gen.mjs with the given arguments, appends its output to $LOG, prints
# the SUMMARY and ERROR lines. Returns gen.mjs's exit code.
run_gen() {
  local rc=0
  echo "+ node tools/vectorgen/gen.mjs $*" >>"$LOG"
  node "$GEN" "$@" >>"$LOG.part" 2>&1 || rc=$?
  cat "$LOG.part" >>"$LOG"
  grep -E '^(SUMMARY|ERROR|gen\.mjs:)| -> ' "$LOG.part" || true
  rm -f "$LOG.part"
  return "$rc"
}
cmd_check() {
  local fail=0
  run_gen --check || fail=1
  run_gen --check-records || fail=1
  (( fail == 0 )) || die "check failed (log: $LOG)"
  echo "vectors.sh check: OK"
}
cmd_gen() {
  # gen.mjs deletes stale garmin/test/Vec*Test.mc before writing.
  run_gen || die "gen failed (log: $LOG)"
  echo "vectors.sh gen: OK"
}
main() {
  local cmd="${1:-help}"
  case "$cmd" in
    check|gen)
      mkdir -p "$LOG_DIR"
      LOG="$LOG_DIR/$cmd.log"
      : >"$LOG"
      ensure_deps
      "cmd_$cmd"
      ;;
    help|-h|--help) usage ;;
    *) usage >&2; die "unknown command: $cmd" ;;
  esac
}
main "$@"
