# four-way-stop

A model of a four-way stop in TLA+ (a formal specification language),
checked with TLC (its model checker, which explores every reachable state):
the plain "yield to the car on your right" rule deadlocks, and a first-come
ticket tie-break fixes it.

Built with Carys as the final project for COSC 94 (Building Correct
Software) at Dartmouth.

<!-- TODO(Ella): one or two sentences on why you built this -->

![Two four-way-stop diagrams. Left, the naive rule: all four cars are waiting and each points to the car on its right, closing a red cycle, so no car may enter. Right, the fixed rule: the same cars hold arrival tickets 1 to 4, only W and E still have to yield, and N and S may enter.](docs/standoff.png)

## Demo

```
$ make check
TLC checks:
  PASS  configs: each .cfg still lists the properties its verdict relies on
  PASS  naive: exit 11, "Error: Deadlock reached."
  PASS  naive: deadlocked state has all four cars waiting
  PASS  naive: docs/naive-deadlock-trace.txt matches TLC's output
  PASS  naive-stuck-states: exit 0, "Model checking completed. No error has been found."
  PASS  fixed: exit 0, "Model checking completed. No error has been found."
  PASS  fixed: TLC checked the temporal properties
  PASS  no-tiebreak: exit 11, "Error: Deadlock reached."
  PASS  ticket-only: exit 11, "Error: Deadlock reached."
  PASS  no-mutex: exit 12, "Error: Invariant Safety is violated."
  PASS  no-fairness: exit 13, "Error: Temporal properties were violated."
  PASS  weak-fairness: exit 0, "Model checking completed. No error has been found."
All checks passed.
```

Eight TLC runs; the whole thing takes a few seconds.

## How it works

### The model

Four cars, one from each direction (N, S, E, W), all turning right. The
intersection is modeled as one shared resource: at most one car inside at a
time. That is deliberately stricter than real traffic, where right-turners
from different approaches never cross paths; it makes the problem plain
mutual exclusion (see [`DESIGN.md`](DESIGN.md)).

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

### The two rules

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

The waiting car with the lowest ticket can always go once the intersection
is empty, so the chain of yields can never close into a cycle.

### How the checks work

`make check` runs `scripts/check.sh`, which runs TLC once per model and
compares TLC's exit code and message with that model's expected verdict.
A pass for the naive spec means TLC *did* find the deadlock.

```mermaid
flowchart LR
  make["make check"] --> sh["scripts/check.sh"]
  sh -->|"one run per model"| tlc["TLC"]
  tlc -->|"exit code + output"| cmp{"expected<br/>verdict?"}
  cmp -->|"yes"| pass["PASS"]
  cmp -->|"no"| fail["FAIL<br/>log kept in build/"]
  models["naive and fixed spec in specs/<br/>six test models in tests/"] --> tlc
```

For the naive spec, the script also checks that the deadlock is the
four-way standoff and that the saved trace in `docs/` still matches what
TLC prints. For the fixed spec, it checks that TLC really ran the temporal
properties. Before any run, it checks that each config still lists the
properties its verdict relies on, since a "no error" run cannot notice one
going missing. Design notes and the edge cases behind each check are in
[`DESIGN.md`](DESIGN.md).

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
four cars are waiting or all four are gone. Until every car has left, some
car can always move unless all four are waiting.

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

**How we know the checks mean something.** Four of the other test models
in `tests/` each remove one piece of the fixed spec and confirm TLC
notices; the fifth weakens the fairness assumption to show that the
stronger one is not needed:

| Test | Change | TLC result |
|---|---|---|
| `no-tiebreak` | `CanEnter` without the ticket comparison | deadlock (181 distinct states) |
| `ticket-only` | `CanEnter` without the "nobody on my right is waiting" check | deadlock (229 distinct states): E waits forever behind N, which has left but kept the older ticket |
| `no-mutex` | the "intersection is empty" guard switched off | `Safety` violated |
| `no-fairness` | no fairness assumption | `Liveness` / `NoStarvation` violated (cars may just stop) |
| `weak-fairness` | weak instead of strong fairness on `Enter` | no error |

The last one shows that strong fairness on `Enter` is more than this model
needs. Every behavior keeps making progress until all cars are gone, so
`Enter` cannot be switched on and off forever, and weak fairness is enough.

## Quick start

You need Java 11 or newer (any JDK, for example
[Temurin](https://adoptium.net/)) and `make`. On macOS, `/usr/bin/java` is
only a placeholder until a JDK is installed; `make check` says so if that is
the `java` it finds. `make fetch` also uses `curl` and either `sha256sum`
or `shasum`.

```bash
git clone https://github.com/ella-jacobs/four-way-stop.git
cd four-way-stop
make fetch    # downloads tla2tools.jar v1.7.4 into tools/ and verifies its SHA-256
make check    # runs every model and asserts each verdict
```

The TLA+ tools are a single jar and are not checked in. If you already
have tla2tools v1.7.4 (TLC 2.19), skip `make fetch` and point at it instead:
`make check TLA2TOOLS=/path/to/tla2tools.jar`. It has to be that release
([TLA+ releases page](https://github.com/tlaplus/tlaplus/releases/tag/v1.7.4)),
because the checks compare TLC's exact output; `make check` stops with a
message if the jar reports a different version.

## Run the checks

```bash
make check     # every model, verdicts asserted
make selftest  # check.sh's own error handling, with a fake java (no TLC needed)
make test      # selftest, then check
make naive     # raw TLC output for the naive spec
make fixed     # raw TLC output for the fixed spec
make trace     # regenerate docs/naive-deadlock-trace.txt
make clean     # remove TLC's scratch output in build/
```

If `java` is not on your `PATH`, pass it in: `make check JAVA=/path/to/java`.
When a check fails, TLC's full output for that model is in `build/<name>.out`.

## Project structure

```
specs/
  FourWayStop_Naive.tla     pure yield-to-the-right (deadlocks on purpose)
  FourWayStop_Naive.cfg     TLC config: TypeOK, Safety, deadlock check
  FourWayStop.tla           yield-to-the-right + first-come ticket tie-break
  FourWayStop.cfg           TLC config: TypeOK, Safety, Liveness, NoStarvation
tests/                      each test is a .tla module plus its .cfg
  MC_NaiveStuckStates       every stuck state of the naive spec is the
                            standoff or the all-gone end
  MC_NoTieBreak             fixed spec without the ticket comparison
  MC_TicketOnly             fixed spec with only the ticket comparison
  MC_NoMutex                fixed spec without the "intersection is empty" guard
  MC_NoFairness             fixed spec with no fairness assumption
  MC_WeakFairness           fixed spec with weak fairness on Enter
scripts/
  check.sh                  runs every model and asserts each verdict
  selftest.sh               tests check.sh's error handling with a fake java
docs/
  naive-deadlock-trace.txt  TLC's counterexample for the naive spec
  standoff.png              the diagram at the top of this README
  standoff.html             its source (regeneration command in the header)
DESIGN.md                   design notes, edge cases, expected verdicts
Makefile                    fetch / check / selftest / test / trace / naive /
                            fixed / clean
LICENSE                     MIT
.github/workflows/ci.yml    runs make check on every push (Java 11 and 21)
```

`tools/` (the downloaded jar) and `build/` (TLC output) are created on demand
and ignored by git.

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
