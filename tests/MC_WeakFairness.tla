--------------------------- MODULE MC_WeakFairness ---------------------------
(***************************************************************************)
(* Test model: the fixed spec with WEAK fairness on Enter instead of       *)
(* strong fairness.                                                        *)
(*                                                                         *)
(* Weak fairness only promises a step that stays enabled forever.  Strong  *)
(* fairness also covers a step that keeps turning on and off.  Here every  *)
(* behavior makes progress until all cars are gone (the only cycle in the  *)
(* state graph is the final AllGone stutter), so Enter cannot flicker      *)
(* forever and weak fairness is already enough.                            *)
(*                                                                         *)
(* Expected TLC verdict: no error (exit code 0).                           *)
(***************************************************************************)
EXTENDS FourWayStop

(* Same as Fairness in FourWayStop.tla, with WF in place of SF on Enter.   *)
WeakFairness ==
  \A c \in Cars :
    /\ WF_vars(Arrive(c))
    /\ WF_vars(Enter(c))
    /\ WF_vars(Exit(c))

=============================================================================
