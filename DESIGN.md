# Design notes

How the model is put together, what can go wrong with it, and how the
checks prove each claim the README makes.

## The pieces

```
specs/FourWayStop_Naive.tla   the "before": pure yield-to-the-right
specs/FourWayStop.tla         the "after": yield-to-the-right + first-come ticket
specs/*.cfg                   what TLC checks for each spec
tests/MC_*.tla + .cfg         test models, each with a known expected verdict
                              (see "Tests" below): one classifies every stuck
                              state of the naive spec, the rest are variations
                              of the fixed spec
scripts/check.sh              runs every model in TLC and compares the verdict
                              to the expected one; non-zero exit on any mismatch
scripts/selftest.sh           tests check.sh's error handling with a fake java
Makefile                      fetch / check / selftest / test / trace / naive /
                              fixed / clean
docs/naive-deadlock-trace.txt the counterexample TLC prints for the naive spec
docs/standoff.html            source of the README diagram, docs/standoff.png
                              (the regeneration command is in its header)
```

Data flow: `make check` -> `scripts/check.sh` -> one TLC run per model ->
the script reads TLC's exit code and output and prints PASS or FAIL for each
assertion. Before the runs it confirms that java runs, that the jar is
TLC 2.19, and that each config still lists the properties its verdict
relies on.

## Why it is shaped this way

- **One car per approach, four approaches.** That is the smallest
  configuration in which the circular wait can form, and it keeps the state
  space small enough (889 distinct states for the fixed spec) to check
  exhaustively in about a second.
- **The intersection is one shared resource.** Every car turns right, so in
  real life two right-turners from opposite sides would not collide. The
  model is deliberately stricter (at most one car inside at a time), which
  turns the problem into plain mutual exclusion.
- **Arrival tickets instead of timestamps.** `next` is a counter handed out
  on arrival. Each car arrives exactly once, so `next` never exceeds 5 and
  the state space stays finite without a state constraint.
- **`AllGone` stutter step in the fixed spec only.** Once every car has left
  there is nothing to do, and TLC would call that terminal state a deadlock.
  The fixed spec allows an explicit "do nothing" step there. The naive spec
  is kept as submitted, without it. Adding it would not hide the standoff,
  because `AllGone` is only enabled once every car has left; leaving it out
  just makes the all-gone end a second, harmless deadlock. Breadth-first
  search reaches the standoff first, and `MC_NaiveStuckStates` shows these
  two are the only stuck states.
- **Tests as config overrides, not copied specs.** Each test module
  `EXTENDS` the spec it tests. The fixed-spec variations swap exactly one
  definition through the `.cfg` file (`Name <- Replacement`);
  `MC_NaiveStuckStates` only adds an invariant. The spec under test is never
  duplicated, so a test cannot drift away from it.

## Edge cases and failure modes (written before the checks)

| # | Situation | What must happen | Checked by |
|---|-----------|------------------|------------|
| 1 | All four cars waiting at once | Naive: circular wait, deadlock. Fixed: the waiting car with the lowest ticket can always go. | `naive` (expects deadlock), `fixed` (expects no deadlock) |
| 2 | Fewer than four cars waiting | Someone can always go, even under the naive rule; the cycle needs all four links. | `naive-stuck-states`: in every reachable naive state with no enabled step, all four cars are waiting or all four are gone. |
| 3 | My right-hand neighbor has not arrived (ticket 0) | I may go. The `state[r] # "waiting"` clause decides this before tickets are compared, so ticket 0 never wins a comparison by accident. | `fixed` (Safety, deadlock freedom, liveness); `ticket-only` removes the clause (see row 4) |
| 4 | My right-hand neighbor already left (keeps an old ticket) | I may go; a car that is gone is not waiting. | `fixed`; `ticket-only` (expects deadlock: without the clause, E waits forever behind N, which has left but still holds the older ticket 1) |
| 5 | Someone is already in the intersection | Nobody else enters. | `Safety` invariant in `fixed`; `no-mutex` shows the invariant is not vacuous. |
| 6 | Every car has left | Not a deadlock in the fixed spec (stutter step). | `fixed` passes with deadlock checking on. |
| 7 | The tie-break line is removed | The fixed spec must fall back to the naive deadlock. | `no-tiebreak` (expects deadlock) |
| 8 | No fairness at all | Liveness must fail: the system is allowed to just stop. | `no-fairness` (expects a temporal-property violation) |
| 9 | Weak instead of strong fairness on `Enter` | Liveness still holds here (see README); this documents that the strong-fairness assumption is stronger than needed. | `weak-fairness` (expects no error) |
| 10 | The committed counterexample goes stale | `docs/naive-deadlock-trace.txt` must match what TLC prints today. Its locations are spec line numbers, so even a comment edit above `Arrive` needs `make trace`; the comparison assumes the pinned TLC 2.19. | `scripts/check.sh` compares it after the naive run. |

## Failure modes of the tooling

What `scripts/check.sh` does when the problem is the setup rather than a
model. Each row is a case in `scripts/selftest.sh`.

| Situation | What must happen |
|-----------|------------------|
| Unknown argument (`--write-tarce`) | Usage line, exit 2; nothing runs. |
| `java` not on the PATH, or it exists but does not run (macOS's `/usr/bin/java` with no JDK) | One message, exit 2, instead of a FAIL for every model. |
| The jar is a TLC release other than 2.19 | One message naming the version, exit 2. The checks compare TLC 2.19's exact wording and trace. |
| The naive run fails (parse error, TLC crash) | `make trace` does not write the saved trace, and neither `make trace` nor `make check` prints the "run 'make trace'" hint, since following it would overwrite the trace. |
| TLC prints a record's fields in another order | The standoff is still recognized: each car is checked on its own. |
| A deadlock that is not the standoff | Reported as a FAIL. |
| A property deleted from a config | Reported as a FAIL, since a "no error" run cannot notice it. |

## Tests

`make check` runs these, after one `configs` assertion that each `.cfg`
still lists the properties its verdict relies on. `make selftest` runs the
tooling cases above, and `make test` runs both.

| Name | Model | Expected verdict | TLC exit code |
|------|-------|------------------|---------------|
| `naive` | `specs/FourWayStop_Naive` | deadlock; the final state has all four cars `"waiting"`, and the saved trace matches | 11 |
| `naive-stuck-states` | `tests/MC_NaiveStuckStates` | no error: every stuck state is the standoff or the all-gone end (deadlock check off) | 0 |
| `fixed` | `specs/FourWayStop` | no error (TypeOK, Safety, deadlock freedom, Liveness, NoStarvation), and the output shows the temporal properties were checked | 0 |
| `no-tiebreak` | `tests/MC_NoTieBreak` | deadlock | 11 |
| `ticket-only` | `tests/MC_TicketOnly` | deadlock | 11 |
| `no-mutex` | `tests/MC_NoMutex` | invariant `Safety` violated | 12 |
| `no-fairness` | `tests/MC_NoFairness` | temporal property violated | 13 |
| `weak-fairness` | `tests/MC_WeakFairness` | no error | 0 |
