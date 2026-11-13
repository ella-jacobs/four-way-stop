#!/usr/bin/env bash
# selftest.sh -- tests for scripts/check.sh's own error handling.
#
# Role: check.sh is the repo's test suite, and most of it only matters when
# something is wrong: a bad argument, a java that does not run, the wrong
# TLC release, a property deleted from a config, a naive run that fails
# under `make trace`, or TLC printing a record's fields in another order.
# This script checks each of those paths. `make selftest` runs it, and
# `make test` runs it together with `make check`.
#
# It needs neither Java nor the TLA+ jar. Each case runs check.sh on a
# scratch copy of the repo with JAVA pointing at a fake java (written below)
# that prints canned TLC output, so the real repo is never modified.
#
# Usage:        scripts/selftest.sh
# Exit status:  0 if every case behaved as expected, 1 otherwise.

set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/four-way-stop-selftest.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT

failures=0

# log LEVEL MESSAGE / pass MESSAGE / fail MESSAGE -- same report format as
# check.sh; fail also counts the failure.
log() { printf '  %-5s %s\n' "$1" "$2"; }
pass() { log PASS "$1"; }
fail() { log FAIL "$1"; failures=$((failures + 1)); }

# check.sh writes build/ and, with --write-trace, docs/ under its own repo
# root, so it runs from a copy. The jar only has to exist: the fake java
# never opens it.
REPO="$SCRATCH/repo"
mkdir -p "$REPO"
cp -R "$ROOT/scripts" "$ROOT/specs" "$ROOT/tests" "$ROOT/docs" "$REPO/"
TRACE="$REPO/docs/naive-deadlock-trace.txt"
cp "$TRACE" "$SCRATCH/trace.orig"
touch "$SCRATCH/tla2tools.jar"

# The fake java. FAKE_JAVA picks what it does:
#   broken        every call fails, like macOS's /usr/bin/java with no JDK
#   other-tlc     Java runs, but the jar reports a TLC release other than 2.19
#   tlc-fails     TLC 2.19 starts, then every model run fails (exit 150, the
#                 code TLC uses for a parse error)
#   reordered     the naive run deadlocks in the four-way standoff but prints
#                 the record fields as S, N, E, W; every other run fails
#   not-standoff  the naive run deadlocks with W still approaching
cat > "$SCRATCH/java" <<'FAKE'
#!/usr/bin/env bash
if [[ "$FAKE_JAVA" == broken ]]; then
  echo "The operation couldn't be completed. Unable to locate a Java Runtime." >&2
  exit 1
fi
if [[ "$1" == -version ]]; then
  echo 'openjdk version "21.0.5" 2024-10-15' >&2
  exit 0
fi
if [[ "$FAKE_JAVA" == other-tlc ]]; then
  echo "TLC2 Version 2.20 of 01 January 2026 (rev: 0000000)"
else
  echo "TLC2 Version 2.19 of 08 August 2024 (rev: 5a47802)"
fi
for module; do :; done      # the last argument: MODULE.tla on a model run
case "$FAKE_JAVA:$module" in
  reordered:FourWayStop_Naive.tla)    last_w=waiting;     order="S N E W" ;;
  not-standoff:FourWayStop_Naive.tla) last_w=approaching; order="N S E W" ;;
  *) echo "Error: canned failure"; exit 150 ;;
esac
record() {      # record PHASE W_PHASE -- one state line, fields in $order
  local out="" car phase
  for car in $order; do
    phase="$1"; [[ $car == W ]] && phase="$2"
    out="$out${out:+, }$car |-> \"$phase\""
  done
  echo "state = [$out]"
}
echo "Error: Deadlock reached."
echo "Error: The behavior up to this point is:"
echo "State 1: <Initial predicate>"
record approaching approaching
echo
echo "State 2: <Arrive line 51, col 3 to line 52, col 45 of module FourWayStop_Naive>"
record waiting "$last_w"
echo
echo "2 states generated, 2 distinct states found, 0 states left on queue."
echo "The depth of the complete state graph search is 2."
exit 11
FAKE
chmod +x "$SCRATCH/java"

# run_check MODE [ARG...] -- run the scratch check.sh with the fake java in
# MODE. Sets OUT (stdout and stderr) and CODE (exit status). JAVA_UNDER_TEST
# overrides the java path for the one case that needs a missing java.
run_check() {
  local mode="$1"; shift
  OUT="$(cd "$SCRATCH" && FAKE_JAVA="$mode" \
         JAVA="${JAVA_UNDER_TEST:-$SCRATCH/java}" \
         TLA2TOOLS="$SCRATCH/tla2tools.jar" \
         "$REPO/scripts/check.sh" "$@" 2>&1)"
  CODE=$?
}

# expect_exit NAME WANT_EXIT WANT_TEXT -- PASS if the last run_check exited
# with WANT_EXIT and printed the fixed string WANT_TEXT.
expect_exit() {
  local name="$1" want_exit="$2" want_text="$3"
  if [[ $CODE -eq $want_exit ]] && grep -qF -- "$want_text" <<<"$OUT"; then
    pass "$name"
  else
    fail "$name: wanted exit $want_exit + \"$want_text\", got exit $CODE:"
    sed 's/^/        | /' <<<"$OUT"
  fi
}

# expect_absent NAME TEXT -- PASS if the last run_check did not print TEXT.
expect_absent() {
  if grep -qF -- "$2" <<<"$OUT"; then
    fail "$1: printed \"$2\""
  else
    pass "$1"
  fi
}

echo "check.sh self-test:"

run_check tlc-fails --write-tarce
expect_exit "unknown argument: usage and exit 2" 2 "usage: scripts/check.sh [--write-trace]"

JAVA_UNDER_TEST="$SCRATCH/no-such-java" run_check tlc-fails
expect_exit "java not found: exit 2" 2 "java not found"

run_check broken
expect_exit "java that does not run: exit 2 with java's message" 2 \
  "Unable to locate a Java Runtime"

run_check other-tlc
expect_exit "TLC other than 2.19: exit 2" 2 "pinned to TLC 2.19"

run_check tlc-fails --write-trace
expect_exit "make trace after a failed naive run: refuses to write" 1 \
  "naive: trace not written"
if cmp -s "$TRACE" "$SCRATCH/trace.orig"; then
  pass "make trace after a failed naive run: saved trace untouched"
else
  fail "make trace after a failed naive run: saved trace was overwritten"
  cp "$SCRATCH/trace.orig" "$TRACE"
fi
expect_absent "make trace after a failed naive run: no 'make trace' hint" \
  "run 'make trace'"

run_check tlc-fails
expect_absent "make check after a failed naive run: no 'make trace' hint" \
  "run 'make trace'"

run_check reordered
expect_exit "standoff found whatever the field order" 1 \
  "PASS  naive: deadlocked state has all four cars waiting"

run_check not-standoff
expect_exit "a deadlock that is not the standoff is reported" 1 \
  "FAIL  naive: deadlocked state is not the four-way standoff"

# Delete one property from the fixed spec's config in the scratch copy.
grep -vx "PROPERTY NoStarvation" "$ROOT/specs/FourWayStop.cfg" \
  > "$REPO/specs/FourWayStop.cfg"
run_check tlc-fails
expect_exit "property deleted from a config is reported" 1 \
  "FAIL  configs: specs/FourWayStop.cfg no longer has 'PROPERTY NoStarvation'"
cp "$ROOT/specs/FourWayStop.cfg" "$REPO/specs/FourWayStop.cfg"

if [[ $failures -eq 0 ]]; then
  echo "All self-test cases passed."
  exit 0
fi
echo "$failures self-test case(s) failed."
exit 1
