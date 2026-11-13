------------------------- MODULE FourWayStop_Naive --------------------------
(***************************************************************************)
(* The NAIVE four-way stop: pure "yield to the car on your right," with    *)
(* NO tie-break.  This is the intuitive rule everyone learns in driver's   *)
(* ed -- and it is BROKEN.                                                 *)
(*                                                                         *)
(* Run TLC on this and it finds a 4-step counterexample: all four cars     *)
(* arrive, each is now waiting on the car to its right, and the circular   *)
(* wait (N->W->S->E->N) locks the intersection forever.  This is the       *)
(* literal "four-way standoff" you've seen in real life, and it's the      *)
(* same circular-wait deadlock as Dining Philosophers.                     *)
(*                                                                         *)
(* VARIABLES                                                               *)
(*   state   each car's phase: approaching, waiting, crossing or gone      *)
(*                                                                         *)
(* ACTIONS                                                                 *)
(*   Arrive(c)  c reaches the stop line                                    *)
(*   Enter(c)   c pulls in if the intersection is empty and nobody is      *)
(*              waiting on its right                                       *)
(*   Exit(c)    c finishes its turn and leaves                             *)
(*                                                                         *)
(* TLC will report:  "Deadlock reached."  (saved in                        *)
(* docs/naive-deadlock-trace.txt).  Compare with FourWayStop.tla, where    *)
(* the first-come tie-break fixes it.                                      *)
(*                                                                         *)
(* Run:  make naive   (or see FourWayStop_Naive.cfg)                       *)
(***************************************************************************)
EXTENDS Naturals

Cars == {"N", "S", "E", "W"}

(* The car to each car's right; same 4-cycle as in FourWayStop.tla.        *)
RightOf == [c \in Cars |->
              IF c = "N" THEN "W"
              ELSE IF c = "W" THEN "S"
              ELSE IF c = "S" THEN "E"
              ELSE "N"]          \* c = "E"

VARIABLES state
vars == <<state>>

(* state always maps every car to one of the four phases.                  *)
TypeOK == state \in [Cars -> {"approaching", "waiting", "crossing", "gone"}]

(* Start: every car is still approaching.                                  *)
Init == state = [c \in Cars |-> "approaching"]

(* A car rolls up to the stop line.  No ticket: arrival order is not       *)
(* remembered, which is exactly what the fixed spec adds.                  *)
Arrive(c) ==
  /\ state[c] = "approaching"
  /\ state' = [state EXCEPT ![c] = "waiting"]

(* The intersection is empty.                                              *)
NoOneCrossing == \A o \in Cars : state[o] # "crossing"

(* PURE yield-to-the-right: enter only if empty AND nobody is on my right. *)
(* No tie-break -> all four waiting = everybody blocks everybody.          *)
CanEnter(c) ==
  /\ state[c] = "waiting"
  /\ NoOneCrossing
  /\ state[RightOf[c]] # "waiting"

(* c pulls into the intersection.                                          *)
Enter(c) ==
  /\ CanEnter(c)
  /\ state' = [state EXCEPT ![c] = "crossing"]

(* c finishes its right turn and clears the intersection.                  *)
Exit(c) ==
  /\ state[c] = "crossing"
  /\ state' = [state EXCEPT ![c] = "gone"]

(* Deliberately NO AllGone stutter: we WANT TLC to surface the deadlock.   *)
(* (Adding AllGone would not actually hide the standoff, since it is only  *)
(* enabled once every car is gone.  What leaving it out does is make the   *)
(* harmless "everyone has left" state a second deadlock.  TLC searches     *)
(* breadth-first, so it reaches the 4-step standoff long before that       *)
(* 12-step end state; scripts/check.sh asserts the reported deadlock is    *)
(* the standoff, and tests/MC_NaiveStuckStates checks every stuck state.)  *)
Next == \E c \in Cars : Arrive(c) \/ Enter(c) \/ Exit(c)

(* No fairness: a deadlock is a safety-style failure that fairness         *)
(* cannot fix, so none is assumed.                                         *)
Spec == Init /\ [][Next]_vars

(* No two distinct cars are in the intersection together.                  *)
Safety ==
  \A a, b \in Cars :
    (a # b) => ~(state[a] = "crossing" /\ state[b] = "crossing")

=============================================================================
