#!/usr/bin/env bash
# check.sh -- run every TLA+ model in this repo through TLC and assert that
# each one gets the verdict we expect.
#
# Role: this is the repo's test suite. `make check` calls it. A "pass" here
# does not mean "TLC found no error"; it means "TLC said exactly what the
# model is supposed to make it say". The naive spec is SUPPOSED to deadlock.
#
# Usage:
#   scripts/check.sh                 run every case and compare the saved trace
#   scripts/check.sh --write-trace   run every case and rewrite the saved trace
#                                    (docs/naive-deadlock-trace.txt) instead;
#                                    the file is written only if the naive run
#                                    ended in the standoff, so a broken run
#                                    never replaces a good trace
#
# Environment:
#   TLA2TOOLS  path to tla2tools.jar     (default: tools/tla2tools.jar)
#   JAVA       java executable           (default: java on PATH)
#
# Exit status: 0 if every case matched, 1 if any case did not, 2 for a bad
# argument or if java, the jar or the pinned TLC release is missing.
#
# scripts/selftest.sh tests this script's error handling with a fake java.

# No `set -e`: TLC's non-zero exit codes are the results under test, so each
# one is captured and compared instead of aborting the script.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TLA2TOOLS="${TLA2TOOLS:-$ROOT/tools/tla2tools.jar}"
# run_tlc changes directory before starting Java, so a relative jar path
# (e.g. the Makefile's default tools/tla2tools.jar) must be made absolute
# against the directory the caller ran us from.
[[ "$TLA2TOOLS" == /* ]] || TLA2TOOLS="$PWD/$TLA2TOOLS"
JAVA="${JAVA:-java}"
BUILD="$ROOT/build"
TRACE_FILE="$ROOT/docs/naive-deadlock-trace.txt"

# Verdicts: the exit code TLC returns (tlc2.output.EC.ExitStatus in the TLA+
# tools source) and the line it prints with it. A case must match both.
readonly EXIT_OK=0
readonly EXIT_DEADLOCK=11
readonly EXIT_SAFETY=12
readonly EXIT_LIVENESS=13
readonly MSG_OK="Model checking completed. No error has been found."
readonly MSG_DEADLOCK="Error: Deadlock reached."
readonly MSG_SAFETY="Error: Invariant Safety is violated."
readonly MSG_LIVENESS="Error: Temporal properties were violated."

# The messages above, the saved trace and the field order of printed records
# are all TLC 2.19's (tla2tools v1.7.4, the jar `make fetch` pins). Other
# releases word things differently, so any other version is refused up front.
readonly TLC_BANNER="TLC2 Version 2.19 "

# Lines each config must contain. A run alone cannot notice one of these
# being deleted: "no error" stays "no error" with fewer properties, and the
# naive spec deadlocks with or without its invariants.
readonly REQUIRED_CONFIG_LINES='
specs/FourWayStop_Naive.cfg    INVARIANT TypeOK
specs/FourWayStop_Naive.cfg    INVARIANT Safety
tests/MC_NaiveStuckStates.cfg  INVARIANT StuckOnlyInStandoffOrDone
specs/FourWayStop.cfg          INVARIANT TypeOK
specs/FourWayStop.cfg          INVARIANT Safety
specs/FourWayStop.cfg          PROPERTY Liveness
specs/FourWayStop.cfg          PROPERTY NoStarvation
tests/MC_WeakFairness.cfg      PROPERTY Liveness
tests/MC_WeakFairness.cfg      PROPERTY NoStarvation
'

# One worker and a fixed fingerprint index make the breadth-first search
# order, and therefore the printed counterexample, the same on every run.
# That is what lets us compare the committed trace file byte for byte.
readonly TLC_FLAGS=(-workers 1 -fp 0 -cleanup)

usage() { echo "usage: scripts/check.sh [--write-trace]"; }

write_trace=false
case "$#:${1:-}" in
  0:)               ;;
  1:--write-trace)  write_trace=true ;;
  1:-h | 1:--help)  usage; exit 0 ;;
  *)                usage >&2; exit 2 ;;
esac

failures=0

# log LEVEL MESSAGE -- the one place this script prints results.
log() { printf '  %-5s %s\n' "$1" "$2"; }

# pass MESSAGE / fail MESSAGE -- report one assertion; fail also counts it.
pass() { log PASS "$1"; }
fail() { log FAIL "$1"; failures=$((failures + 1)); }

# tlc ARG... -- run TLC from the jar with this repo's JVM settings and pass
# ARG... to it; returns TLC's exit code.
#   ParallelGC      the collector TLC asks for (it warns without it)
#   java.io.tmpdir  TLC unpacks standard modules such as Naturals.tla into
#                   the temp folder and logs their path; keeping them in
#                   build/tmp keeps system paths out of the logs
#   TLA-Library     specs/, so test modules can `EXTENDS FourWayStop`
tlc() {
  "$JAVA" -XX:+UseParallelGC -Djava.io.tmpdir="$BUILD/tmp" \
    -DTLA-Library="$ROOT/specs" -cp "$TLA2TOOLS" tlc2.TLC "$@"
}

# run_tlc DIR MODULE -- run TLC on DIR/MODULE.tla with DIR/MODULE.cfg.
#   DIR     directory holding the module, relative to the repo root
#           (specs or tests)
#   MODULE  module name without extension
# Prints TLC's combined output to stdout and returns TLC's exit code.
# Side effects: writes TLC's state files under build/MODULE (removed by
# -cleanup on success).
run_tlc() {
  local dir="$1" module="$2"
  (cd "$ROOT/$dir" && tlc "${TLC_FLAGS[@]}" -metadir "$BUILD/$module" \
     -config "$module.cfg" "$module.tla" 2>&1)
}

# strip_root -- copy stdin to stdout with every "$ROOT/" prefix removed, so
# a saved log names specs/FourWayStop.tla instead of a machine-specific
# absolute path. awk's index() matches literally, so characters in the path
# that are special to sed or regexes are safe.
strip_root() {
  ROOT_PREFIX="$ROOT/" awk '
    {
      rest = $0; out = ""
      while ((i = index(rest, ENVIRON["ROOT_PREFIX"])) > 0) {
        out = out substr(rest, 1, i - 1)
        rest = substr(rest, i + length(ENVIRON["ROOT_PREFIX"]))
      }
      print out rest
    }
  '
}

# extract_trace -- read TLC output on stdin, print only the counterexample
# and the state-space summary. Drops version banners, timestamps, pids and
# absolute paths, so the result is stable and safe to commit.
extract_trace() {
  awk '
    /^Error: Deadlock reached\./              { on = 1 }
    on && /states generated, .* distinct/     { print; on = 2; next }
    on == 1                                    { print }
    on == 2 && /^The depth of the complete/   { print; exit }
  '
}

# trace_header -- print the fixed comment block that opens the trace file.
trace_header() {
  cat <<'HEADER'
# Counterexample TLC prints for specs/FourWayStop_Naive.tla.
# Generated by `make trace` (scripts/check.sh --write-trace); `make check`
# fails if this file no longer matches a fresh TLC run.
#
# Read it as: all four cars arrive one after another, and in State 5 every
# car is waiting on the car to its right (N->W->S->E->N), so no Enter step is
# enabled and nothing else can happen.
#
# Locations such as "line 51, col 3" are line numbers in the spec, so any
# edit above Arrive, even to a comment, needs `make trace`. The comparison
# assumes the pinned tla2tools v1.7.4 (TLC 2.19).

HEADER
}

# expect NAME DIR MODULE WANT_EXIT WANT_TEXT
#   Runs one model (see run_tlc for DIR and MODULE) and records PASS or FAIL.
#   WANT_EXIT  TLC exit code this model must produce
#   WANT_TEXT  a fixed string that must appear in TLC's output
# Side effects: counts a failure on mismatch; leaves the output (paths made
# repo-relative) in build/NAME.out for debugging; sets LAST_OUTPUT for
# follow-up assertions.
# Returns 0 on PASS and 1 on FAIL, so callers can act on the verdict.
expect() {
  local name="$1" dir="$2" module="$3" want_exit="$4" want_text="$5"
  local out code
  out="$(run_tlc "$dir" "$module")"; code=$?
  strip_root <<<"$out" > "$BUILD/$name.out"
  LAST_OUTPUT="$out"
  if [[ $code -eq $want_exit ]] && grep -qF "$want_text" <<<"$out"; then
    pass "$name: exit $code, \"$want_text\""
  else
    fail "$name: wanted exit $want_exit + \"$want_text\", got exit $code (see build/$name.out)"
    return 1
  fi
}

# check_configs -- one FAIL per line of REQUIRED_CONFIG_LINES missing from
# its config (matched as a whole line), or a single PASS if none is.
check_configs() {
  local cfg kind prop missing=0
  while read -r cfg kind prop; do
    [[ -n "$cfg" ]] || continue
    if ! grep -qxF "$kind $prop" "$ROOT/$cfg"; then
      fail "configs: $cfg no longer has '$kind $prop'"
      missing=1
    fi
  done <<<"$REQUIRED_CONFIG_LINES"
  [[ $missing -eq 1 ]] || pass "configs: each .cfg still lists the properties its verdict relies on"
}

# preflight -- exit 2 with one clear message if the tools cannot run the
# checks, instead of printing a FAIL for every model.
preflight() {
  local out banner
  if ! command -v "$JAVA" >/dev/null 2>&1; then
    echo "check.sh: java not found (install Java 11 or newer, or set JAVA=/path/to/java)" >&2
    exit 2
  fi
  # macOS ships a /usr/bin/java that exists but only prints an error until
  # a JDK is installed, so finding java is not enough.
  if ! out="$("$JAVA" -version 2>&1)"; then
    echo "check.sh: '$JAVA -version' failed: $(head -n 1 <<<"$out")" >&2
    echo "check.sh: install Java 11 or newer, or set JAVA=/path/to/java" >&2
    exit 2
  fi
  if [[ ! -f "$TLA2TOOLS" ]]; then
    echo "check.sh: $TLA2TOOLS not found (run 'make fetch' or set TLA2TOOLS)" >&2
    exit 2
  fi
  # Run with no arguments, TLC prints its version banner and exits without
  # writing anything. The JVM may print notes first (and warns if the temp
  # folder is missing), so look for the banner line rather than line 1.
  mkdir -p "$BUILD/tmp"
  out="$(tlc 2>&1)"
  banner="$(grep -m 1 '^TLC2 Version ' <<<"$out")"
  if [[ "$banner" != "$TLC_BANNER"* ]]; then
    echo "check.sh: these checks are pinned to TLC 2.19 (tla2tools v1.7.4), but $TLA2TOOLS printed: ${banner:-$(head -n 1 <<<"$out")}" >&2
    echo "check.sh: run 'make fetch' to get the pinned jar" >&2
    exit 2
  fi
}

preflight

echo "TLC checks:"
check_configs

# 1. Naive spec: must deadlock, and the deadlock must be the four-way
#    standoff (every car waiting), not some other stuck state.
naive_ok=true
expect naive specs FourWayStop_Naive $EXIT_DEADLOCK "$MSG_DEADLOCK" || naive_ok=false
trace="$(trace_header; extract_trace <<<"$LAST_OUTPUT")"
final_state="$(grep '^state = ' <<<"$trace" | tail -n 1)"
# One car at a time: the order TLC prints a record's fields in is not part
# of what is being checked.
standoff=true
for car in N S E W; do
  [[ "$final_state" == *"$car |-> \"waiting\""* ]] || standoff=false
done
if $standoff; then
  pass "naive: deadlocked state has all four cars waiting"
else
  fail "naive: deadlocked state is not the four-way standoff: $final_state"
  naive_ok=false
fi
# The saved trace is only written or compared after a good naive run. A
# broken run must not replace it, and must not print the "run 'make trace'"
# hint either, because following that hint would replace it.
if ! $naive_ok; then
  if $write_trace; then
    fail "naive: trace not written, because the naive run did not end in the standoff"
  else
    fail "naive: trace not compared, because the naive run did not end in the standoff"
  fi
elif $write_trace; then
  mkdir -p "$(dirname "$TRACE_FILE")"
  printf '%s\n' "$trace" > "$TRACE_FILE"
  log INFO "wrote ${TRACE_FILE#"$ROOT"/}"
elif [[ -f "$TRACE_FILE" ]] && diff -q <(printf '%s\n' "$trace") "$TRACE_FILE" >/dev/null; then
  pass "naive: docs/naive-deadlock-trace.txt matches TLC's output"
else
  fail "naive: docs/naive-deadlock-trace.txt is missing or stale (run 'make trace')"
fi
# TLC stops at the first deadlock, so check the naive spec's other stuck
# states separately: each one must be the standoff or the all-gone end.
expect naive-stuck-states tests MC_NaiveStuckStates $EXIT_OK "$MSG_OK"

# 2. Fixed spec: TypeOK, Safety, deadlock freedom, Liveness, NoStarvation.
#    check_configs confirmed the config asks for them; this confirms TLC
#    really ran a temporal check rather than skipping it.
expect fixed specs FourWayStop $EXIT_OK "$MSG_OK"
if grep -qE 'Checking [0-9]+ branches of temporal properties' <<<"$LAST_OUTPUT"; then
  pass "fixed: TLC checked the temporal properties"
else
  fail "fixed: TLC did not check the temporal properties"
fi

# 3. Variations of the fixed spec that show each piece is load-bearing.
expect no-tiebreak   tests MC_NoTieBreak   $EXIT_DEADLOCK "$MSG_DEADLOCK"
expect ticket-only   tests MC_TicketOnly   $EXIT_DEADLOCK "$MSG_DEADLOCK"
expect no-mutex      tests MC_NoMutex      $EXIT_SAFETY   "$MSG_SAFETY"
expect no-fairness   tests MC_NoFairness   $EXIT_LIVENESS "$MSG_LIVENESS"
expect weak-fairness tests MC_WeakFairness $EXIT_OK       "$MSG_OK"

if [[ $failures -eq 0 ]]; then
  echo "All checks passed."
  exit 0
fi
echo "$failures check(s) failed."
exit 1
