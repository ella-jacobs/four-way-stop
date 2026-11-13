--------------------------- MODULE MC_TicketOnly ----------------------------
(***************************************************************************)
(* Test model: the fixed spec with only the ticket comparison left in      *)
(* CanEnter, i.e. without the "nobody on my right is waiting" clause.      *)
(*                                                                         *)
(* MC_TicketOnly.cfg replaces CanEnter with TicketOnlyCanEnter below.  A   *)
(* car now yields whenever the car on its right holds a lower ticket,      *)
(* including a car that has already left and kept its old ticket.          *)
(*                                                                         *)
(* Expected TLC verdict: "Deadlock reached." (exit code 11).  In TLC's     *)
(* trace N arrives first, crosses and leaves; E is then stuck behind N's   *)
(* old ticket forever, and S and W queue up behind E.  This shows the      *)
(* "not waiting" clause matters: tickets only mean something between two   *)
(* cars that are both waiting.                                             *)
(***************************************************************************)
EXTENDS FourWayStop

(* CanEnter without the state[r] # "waiting" disjunct.                     *)
(*   c -- a car in Cars.                                                   *)
(* TRUE when c is waiting, the intersection is empty, and c's ticket is    *)
(* lower than the ticket of the car on its right, whatever that car is     *)
(* doing.                                                                  *)
TicketOnlyCanEnter(c) ==
  /\ state[c] = "waiting"
  /\ NoOneCrossing
  /\ ticket[c] < ticket[RightOf[c]]

=============================================================================
