----------------------------- MODULE MC_NoMutex -----------------------------
(***************************************************************************)
(* Test model: the fixed spec with the "intersection is empty" check       *)
(* switched off.                                                           *)
(*                                                                         *)
(* MC_NoMutex.cfg replaces NoOneCrossing with AlwaysClear, so a car may    *)
(* pull in while another car is still inside.                              *)
(*                                                                         *)
(* Expected TLC verdict: "Invariant Safety is violated." (exit code 12).   *)
(* This shows the Safety invariant is not vacuous: it really does catch    *)
(* two cars in the intersection when the model allows it.                  *)
(***************************************************************************)
EXTENDS FourWayStop

(* Stand-in for NoOneCrossing that ignores who is in the intersection.     *)
AlwaysClear == TRUE

=============================================================================
