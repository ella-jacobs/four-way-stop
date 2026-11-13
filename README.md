# four-way-stop

A TLA+ model of a four-way stop, checked with TLC: the plain "yield to the
car on your right" rule deadlocks, and a first-come ticket tie-break fixes it.

Built with Carys as the final project for COSC 94 (Building Correct
Software) at Dartmouth.

<!-- TODO(Ella): one or two sentences on why you built this -->

## Demo

```
$ make check
TLC checks:
  PASS  naive: exit 11, "Error: Deadlock reached."
  PASS  naive: deadlocked state has all four cars waiting
  PASS  naive: docs/naive-deadlock-trace.txt matches TLC's output
  PASS  naive-stuck-states: exit 0, "Model checking completed. No error has been found."
  PASS  fixed: exit 0, "Model checking completed. No error has been found."
  PASS  no-tiebreak: exit 11, "Error: Deadlock reached."
  PASS  no-mutex: exit 12, "Error: Invariant Safety is violated."
  PASS  no-fairness: exit 13, "Error: Temporal properties were violated."
  PASS  weak-fairness: exit 0, "Model checking completed. No error has been found."
All checks passed.
```

The whole run takes a few seconds.

## The problem

Four cars, one from each direction (N, S, E, W), all turning right. The
intersection is modeled as one shared resource: at most one car inside at a
time. That makes it a mutual-exclusion problem.

Each car moves through four phases:

```
approaching -> waiting (at the stop line) -> crossing -> gone
```

"The car on your right" forms a cycle. Facing into the intersection, N's
right is W, W's right is S, S's right is E, and E's right is N:

```
              N
              |
     W  ------+------  E          right-of:  N -> W -> S -> E -> N
              |
              S
```

## The two rules

**Naive** (`specs/FourWayStop_Naive.tla`): a waiting car may enter if the
intersection is empty and nobody is waiting on its right.

**Fixed** (`specs/FourWayStop.tla`): each car takes an increasing ticket when
it arrives. A waiting car may enter if the intersection is empty and either
nobody is waiting on its right *or it arrived before that car*:

```tla
CanEnter(c) ==
  /\ state[c] = "waiting"
  /\ NoOneCrossing
  /\ LET r == RightOf[c] IN
       \/ state[r] # "waiting"        \* nobody on my right is contending
       \/ ticket[c] < ticket[r]       \* I got here before my right neighbor
```

The waiting car with the lowest ticket can always go, so the circle of
waiting can never close.

## What TLC found

Model checked with TLC 2.19 (tla2tools v1.7.4), breadth-first, one worker.

**Naive spec: deadlock.** TLC stops after 135 states generated (71 distinct)
with a 4-step counterexample. The full trace is in
[`docs/naive-deadlock-trace.txt`](docs/naive-deadlock-trace.txt):

| State | N | S | E | W |
|---|---|---|---|---|
| 1 (initial) | approaching | approaching | approaching | approaching |
| 2 | waiting | approaching | approaching | approaching |
| 3 | waiting | waiting | approaching | approaching |
| 4 | waiting | waiting | waiting | approaching |
| 5 (stuck) | waiting | waiting | waiting | waiting |

In state 5 every car is waiting on the car to its right, so no car may
enter. This is the same circular wait as Dining Philosophers.

TLC stops at the first deadlock, so a separate test model
(`tests/MC_NaiveStuckStates`) turns deadlock checking off and checks every
reachable state of the naive spec: whenever no step is possible, either all
four cars are waiting or all four are gone. With three or fewer cars waiting,
someone can always move.

**Fixed spec: no error.** TLC explores the full state space, 1,621 states
generated (889 distinct, depth 13), and finds:

| Property | Kind | Result |
|---|---|---|
| `TypeOK` | invariant | holds |
| `Safety`: no two cars crossing at once | invariant | holds |
| Deadlock freedom | TLC built-in check | holds |
| `Liveness`: every car eventually crosses | temporal | holds |
| `NoStarvation`: waiting leads to crossing | temporal | holds |

The liveness results assume fairness: weak fairness on `Arrive` and `Exit`,
strong fairness on `Enter`.

**How we know the checks mean something.** The other test models in
`tests/` each remove one piece of the fixed spec and confirm TLC notices:

| Test | Change | TLC result |
|---|---|---|
| `no-tiebreak` | `CanEnter` without the ticket comparison | deadlock (181 distinct states) |
| `no-mutex` | the "intersection is empty" guard switched off | `Safety` violated |
| `no-fairness` | no fairness assumption | `Liveness` / `NoStarvation` violated (cars may just stop) |
| `weak-fairness` | weak instead of strong fairness on `Enter` | no error |

The last one shows that strong fairness on `Enter` is more than this model
needs. Every behavior keeps making progress until all cars are gone, so
`Enter` cannot be switched on and off forever, and weak fairness is enough.

## How it works

`make check` runs `scripts/check.sh`, which runs TLC once per model and
compares TLC's exit code and message with the expected verdict. A pass for
the naive spec means TLC *did* find the deadlock. The script also checks
that the deadlock is the four-way standoff and that the saved trace still
matches what TLC prints. Design notes and the edge cases behind each check
are in [`DESIGN.md`](DESIGN.md).

## Setup

You need Java 11 or newer and `make`. The TLA+ tools are a single jar,
which is not checked in:

```bash
make fetch    # downloads tla2tools.jar v1.7.4 into tools/ and verifies its SHA-256
```

Or download `tla2tools.jar` from the
[TLA+ releases page](https://github.com/tlaplus/tlaplus/releases/tag/v1.7.4)
yourself and point at it with `TLA2TOOLS=/path/to/tla2tools.jar`.

## Run the checks

```bash
make check    # every model, verdicts asserted (also: make test)
make naive    # raw TLC output for the naive spec
make fixed    # raw TLC output for the fixed spec
make trace    # regenerate docs/naive-deadlock-trace.txt
```

If `java` is not on your `PATH`, pass it in: `make check JAVA=/path/to/java`.

## Project structure

```
specs/
  FourWayStop_Naive.tla   pure yield-to-the-right (deadlocks on purpose)
  FourWayStop_Naive.cfg   TLC config: TypeOK, Safety, deadlock check
  FourWayStop.tla         yield-to-the-right + first-come ticket tie-break
  FourWayStop.cfg         TLC config: TypeOK, Safety, Liveness, NoStarvation
tests/
  MC_NaiveStuckStates.*   every stuck state of the naive spec is the standoff
                          or the all-gone end
  MC_*.tla / MC_*.cfg     (the rest) the fixed spec with one definition
                          swapped out
scripts/check.sh          runs all models and asserts each verdict
docs/naive-deadlock-trace.txt   TLC's counterexample for the naive spec
DESIGN.md                 design notes, edge cases, expected verdicts
Makefile                  fetch / check / trace / naive / fixed
```

## Changes since the course version

The two specs are the ones written for the course; their logic is
unchanged. The course README noted they had been reviewed by hand but never
run in TLC. For this repo:

- Ran both specs in TLC. Both behaved as the course README predicted; no
  spec changes were needed to run them.
- Added comments to the specs (variables and actions in each header, notes
  on `TypeOK`, `Init`, `Next`, `Spec`, the ticket-0 case and fairness).
  Comment-only: TLC reports the same state counts as before.
- Added the test models in `tests/`, `scripts/check.sh`, the `Makefile` and
  the saved counterexample trace.
- Dropped a comment-free duplicate of the fixed spec that was used for
  submission.

## Credits

Ella Jacobs and Carys, COSC 94: Building Correct Software, Dartmouth
College. TLA+ and TLC are by Leslie Lamport and the TLA+ community
([tlaplus/tlaplus](https://github.com/tlaplus/tlaplus)).

## License

MIT. See [LICENSE](LICENSE).
