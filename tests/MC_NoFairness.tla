---------------------------- MODULE MC_NoFairness ----------------------------
(***************************************************************************)
(* Test model: the fixed spec with no fairness assumption.                 *)
(*                                                                         *)
(* MC_NoFairness.cfg replaces Fairness with NoFairness (TRUE), so Spec     *)
(* becomes Init /\ [][Next]_vars.  That allows a behavior that simply      *)
(* stops (stutters forever) while a car is still waiting.                  *)
(*                                                                         *)
(* Expected TLC verdict: "Temporal properties were violated." (exit 13).   *)
(* This shows Liveness and NoStarvation depend on the fairness             *)
(* assumption, so the passing result for the fixed spec is not vacuous.    *)
(***************************************************************************)
EXTENDS FourWayStop

(* Stand-in for Fairness that assumes nothing.                             *)
NoFairness == TRUE

=============================================================================
