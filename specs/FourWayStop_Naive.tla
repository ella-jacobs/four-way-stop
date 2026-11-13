------------------------- MODULE FourWayStop_Naive -------------------------
(***************************************************************************)
(* The NAIVE four-way stop: pure "yield to the car on your right," with    *)
(* NO tie-break.  This is the intuitive rule everyone learns in driver's   *)
(* ed -- and it is BROKEN.                                                  *)
(*                                                                         *)
(* Run TLC on this and it finds a 4-step counterexample: all four cars     *)
(* arrive, each is now waiting on the car to its right, and the circular   *)
(* wait (N->W->S->E->N) locks the intersection forever.  This is the       *)
(* literal "four-way standoff" you've seen in real life, and it's the      *)
(* same circular-wait deadlock as Dining Philosophers.                     *)
(*                                                                         *)
(* TLC will report:  "Deadlock reached."                                    *)
(* Compare with FourWayStop.tla, where the first-come tie-break fixes it.   *)
(***************************************************************************)
EXTENDS Naturals

Cars == {"N", "S", "E", "W"}

RightOf == [c \in Cars |->
              IF c = "N" THEN "W"
              ELSE IF c = "W" THEN "S"
              ELSE IF c = "S" THEN "E"
              ELSE "N"]          \* c = "E"

VARIABLES state
vars == <<state>>

TypeOK == state \in [Cars -> {"approaching", "waiting", "crossing", "gone"}]

Init == state = [c \in Cars |-> "approaching"]

Arrive(c) ==
  /\ state[c] = "approaching"
  /\ state' = [state EXCEPT ![c] = "waiting"]

NoOneCrossing == \A o \in Cars : state[o] # "crossing"

(* PURE yield-to-the-right: enter only if empty AND nobody is on my right. *)
(* No tie-break -> all four waiting = everybody blocks everybody.          *)
CanEnter(c) ==
  /\ state[c] = "waiting"
  /\ NoOneCrossing
  /\ state[RightOf[c]] # "waiting"

Enter(c) ==
  /\ CanEnter(c)
  /\ state' = [state EXCEPT ![c] = "crossing"]

Exit(c) ==
  /\ state[c] = "crossing"
  /\ state' = [state EXCEPT ![c] = "gone"]

(* Deliberately NO AllGone stutter: we WANT TLC to surface the deadlock.   *)
Next == \E c \in Cars : Arrive(c) \/ Enter(c) \/ Exit(c)

Spec == Init /\ [][Next]_vars

Safety ==
  \A a, b \in Cars :
    (a # b) => ~(state[a] = "crossing" /\ state[b] = "crossing")

=============================================================================
