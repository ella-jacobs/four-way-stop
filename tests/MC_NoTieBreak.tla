---------------------------- MODULE MC_NoTieBreak ----------------------------
(***************************************************************************)
(* Test model: the fixed spec with its tie-break line removed.             *)
(*                                                                         *)
(* MC_NoTieBreak.cfg replaces CanEnter with NaiveCanEnter below, which is  *)
(* the naive rule from FourWayStop_Naive.tla.  Everything else (tickets,   *)
(* the AllGone stutter step, fairness) stays as in FourWayStop.tla.        *)
(*                                                                         *)
(* Expected TLC verdict: "Deadlock reached." (exit code 11).  This shows   *)
(* the ticket comparison is the one line that removes the deadlock.        *)
(***************************************************************************)
EXTENDS FourWayStop

(* Pure yield-to-the-right, as in the naive spec.                          *)
(*   c -- a car in Cars.                                                   *)
(* TRUE when c is waiting, the intersection is empty, and the car on c's   *)
(* right is not waiting.  No ticket comparison.                            *)
NaiveCanEnter(c) ==
  /\ state[c] = "waiting"
  /\ NoOneCrossing
  /\ state[RightOf[c]] # "waiting"

=============================================================================
