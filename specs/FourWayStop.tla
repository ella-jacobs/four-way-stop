---------------------------- MODULE FourWayStop -----------------------------
(***************************************************************************)
(* Formal model of a FOUR-WAY STOP where four cars (from North, South,     *)
(* East, West) each make a RIGHT TURN.                                     *)
(*                                                                         *)
(* The intersection is treated as a single shared resource: at most one    *)
(* car may be inside it at a time (mutual exclusion).  Cars follow the     *)
(* real rule -- "yield to the car on your right" -- with a first-come      *)
(* tie-break so the classic four-way standoff (deadlock) cannot persist.   *)
(* FourWayStop_Naive.tla is the same model without the tie-break.          *)
(*                                                                         *)
(* Each car walks through four states:                                     *)
(*   approaching -> waiting (at the stop line) -> crossing -> gone         *)
(*                                                                         *)
(* VARIABLES                                                               *)
(*   state   which of the four states each car is in                       *)
(*   ticket  each car's arrival stamp (0 until it arrives)                 *)
(*   next    the next arrival stamp to hand out                            *)
(*                                                                         *)
(* ACTIONS                                                                 *)
(*   Arrive(c)  c reaches the stop line and takes a ticket                 *)
(*   Enter(c)   c pulls into the empty intersection if it has the right    *)
(*              of way (see CanEnter)                                      *)
(*   Exit(c)    c finishes its turn and leaves                             *)
(*   AllGone    once every car has left, do nothing (stutter) forever      *)
(*                                                                         *)
(* We verify three properties (see bottom of file):                        *)
(*   (1) Safety       -- no two cars in the intersection at once           *)
(*   (2) Liveness     -- every car eventually crosses                      *)
(*   (3) NoStarvation -- a waiting car is never blocked forever            *)
(* plus TypeOK and deadlock freedom (TLC checks deadlock by default).      *)
(*                                                                         *)
(* Run:  make fixed   (or see FourWayStop.cfg)                             *)
(***************************************************************************)
EXTENDS Naturals

Cars == {"N", "S", "E", "W"}

(***************************************************************************)
(* RightOf[c] = the approach that sits immediately to c's RIGHT once c is  *)
(* facing into the intersection.  A right-turning driver must yield to     *)
(* whoever is in that approach.                                            *)
(*                                                                         *)
(*   N faces South -> its right is West                                    *)
(*   W faces East  -> its right is South                                   *)
(*   S faces North -> its right is East                                    *)
(*   E faces West  -> its right is North                                   *)
(*                                                                         *)
(* Note this forms a clean 4-cycle  N -> W -> S -> E -> N : every car has  *)
(* exactly one car on its right.  That cycle is exactly why a *naive*      *)
(* yield-to-the-right rule deadlocks (see FourWayStop_Naive.tla).          *)
(***************************************************************************)
RightOf == [c \in Cars |->
              IF c = "N" THEN "W"
              ELSE IF c = "W" THEN "S"
              ELSE IF c = "S" THEN "E"
              ELSE "N"]          \* c = "E"

VARIABLES
  state,        \* state[c] \in {"approaching","waiting","crossing","gone"}
  ticket,       \* ticket[c] = arrival-order stamp (0 = hasn't arrived yet)
  next          \* the next arrival stamp to hand out

vars == <<state, ticket, next>>

(* Every variable always holds a value of the expected shape.  Checked as  *)
(* an invariant.  `next` never exceeds 5 (each car arrives once), so the   *)
(* state space is finite even though the type says Nat.                    *)
TypeOK ==
  /\ state  \in [Cars -> {"approaching", "waiting", "crossing", "gone"}]
  /\ ticket \in [Cars -> Nat]
  /\ next   \in Nat

(* Start: every car is still approaching, no tickets handed out yet.       *)
Init ==
  /\ state  = [c \in Cars |-> "approaching"]
  /\ ticket = [c \in Cars |-> 0]
  /\ next   = 1

(***************************************************************************)
(* ACTIONS                                                                 *)
(***************************************************************************)

(* A car rolls up to the stop line and takes the next arrival stamp.       *)
Arrive(c) ==
  /\ state[c] = "approaching"
  /\ state'  = [state  EXCEPT ![c] = "waiting"]
  /\ ticket' = [ticket EXCEPT ![c] = next]
  /\ next'   = next + 1

(* The intersection is empty.                                              *)
NoOneCrossing == \A o \in Cars : state[o] # "crossing"

(* c may pull into the intersection when (a) it is empty, and (b) c has    *)
(* the right of way over the car on its right -- meaning either that car   *)
(* isn't waiting, or c arrived first.  The "arrived first" clause is the   *)
(* tie-break that defeats the all-four standoff.                           *)
(*                                                                         *)
(* The order of the two disjuncts matters for the reader, not for TLC: a   *)
(* right-hand car that has not arrived still has ticket 0, which would     *)
(* "win" a ticket comparison.  The first disjunct already lets c go in     *)
(* that case, so ticket 0 never decides anything.                          *)
CanEnter(c) ==
  /\ state[c] = "waiting"
  /\ NoOneCrossing
  /\ LET r == RightOf[c] IN
       \/ state[r] # "waiting"        \* nobody on my right is contending
       \/ ticket[c] < ticket[r]       \* I got here before my right neighbor

(* c pulls into the intersection.  Tickets are kept (not cleared) because  *)
(* only waiting cars' tickets are ever compared.                           *)
Enter(c) ==
  /\ CanEnter(c)
  /\ state' = [state EXCEPT ![c] = "crossing"]
  /\ UNCHANGED <<ticket, next>>

(* c finishes its right turn and clears the intersection.                  *)
Exit(c) ==
  /\ state[c] = "crossing"
  /\ state' = [state EXCEPT ![c] = "gone"]
  /\ UNCHANGED <<ticket, next>>

(* Once every car is gone, stutter forever so TLC doesn't report the       *)
(* terminal state as a (false) deadlock.                                   *)
AllGone ==
  /\ \A c \in Cars : state[c] = "gone"
  /\ UNCHANGED vars

(* Each step, some car arrives, enters or exits -- or everyone is gone.    *)
Next ==
  \/ \E c \in Cars : Arrive(c) \/ Enter(c) \/ Exit(c)
  \/ AllGone

(***************************************************************************)
(* FAIRNESS                                                                *)
(* Weak fairness on Arrive/Exit: a car that can roll forward eventually    *)
(* does.  STRONG fairness on Enter: even though Enter can flicker on and   *)
(* off (it's disabled whenever someone else is crossing), a car that is    *)
(* able to enter infinitely often must eventually be let in.               *)
(*                                                                         *)
(* Strong fairness is the safe, conservative assumption.  For this model   *)
(* it turns out to be more than needed: tests/MC_WeakFairness.tla shows    *)
(* the properties also hold with WF on Enter, and tests/MC_NoFairness.tla  *)
(* shows they fail with no fairness at all.                                *)
(***************************************************************************)
Fairness ==
  \A c \in Cars :
    /\ WF_vars(Arrive(c))
    /\ SF_vars(Enter(c))
    /\ WF_vars(Exit(c))

(* The full system: start in Init, take only Next (or stutter) steps, and  *)
(* obey the fairness assumption above.                                     *)
Spec == Init /\ [][Next]_vars /\ Fairness

(***************************************************************************)
(* PROPERTIES TO VERIFY                                                    *)
(***************************************************************************)

(* (1) SAFETY -- no two distinct cars are in the intersection together.    *)
Safety ==
  \A a, b \in Cars :
    (a # b) => ~(state[a] = "crossing" /\ state[b] = "crossing")

(* (2) LIVENESS -- every car eventually gets to cross.                     *)
Liveness == \A c \in Cars : <>(state[c] = "crossing")

(* (3) NO STARVATION (fairness) -- once a car is waiting, it eventually    *)
(* crosses.  ( ~>  is TLA+'s "leads to": P ~> Q  ==  [](P => <>Q) )        *)
NoStarvation ==
  \A c \in Cars : (state[c] = "waiting") ~> (state[c] = "crossing")

=============================================================================
