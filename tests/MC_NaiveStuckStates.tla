------------------------ MODULE MC_NaiveStuckStates -------------------------
(***************************************************************************)
(* Test model: every stuck state of the NAIVE spec, not just the first one *)
(* TLC happens to report.                                                  *)
(*                                                                         *)
(* The naive run stops at the first deadlock it finds, so on its own it    *)
(* cannot show that fewer than four waiting cars always leave someone free *)
(* to move.  This model turns TLC's deadlock check off and instead checks, *)
(* in every reachable state, that if no step is enabled then the state is  *)
(* either the four-way standoff or the harmless "everyone has left" end.   *)
(*                                                                         *)
(* Expected TLC verdict: no error (exit code 0).                           *)
(***************************************************************************)
EXTENDS FourWayStop_Naive

(* Every car is waiting at its stop line: the circular wait.               *)
AllWaiting == \A c \in Cars : state[c] = "waiting"

(* Every car has crossed and left: the normal end of a run.                *)
EveryoneGone == \A c \in Cars : state[c] = "gone"

(* If nothing can happen next, it is one of the two states above.  TLC     *)
(* evaluates ENABLED Next per state, so this covers every stuck state.     *)
StuckOnlyInStandoffOrDone == ~ENABLED Next => (AllWaiting \/ EveryoneGone)

=============================================================================
