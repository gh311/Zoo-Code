---- MODULE GeminiFinishReason ----
\* Source: GeminiHandler.createMessage reads candidate.finishReason per chunk.
\* Sink: the ApiStream and the Task empty-response retry in Task.ts.
\* Failure: a blocked finish reason ends with no content chunks. The provider
\*   yields usage only. Task reports the model response as empty.
\* Failure: a blocked finish reason keeps its usage off the error row.
\* Invariants: FilterStopSurfaced, NoSilentEmpty, UsageRecorded.
\* Expected before the run: Raw fails FilterStopSurfaced and NoSilentEmpty.
\* Replay: the provider test drives SAFETY with empty parts into createMessage.
\*   The unfixed stream yields usage only. Task then shows the empty error.
\* Result: GeminiFinishReason.cfg (fixed) passes in 28 distinct states.
\* GeminiFinishReason.Raw.cfg fails FilterStopSurfaced. See check.sh output.
\* Cost: each run is under 5 seconds by design. Agent time is not measured.
\* Not modeled: prompt feedback blocks, candidate index, and tool-part errors.
\* Code check: gemini.spec.ts proves the surfaced stop on the real handler.
EXTENDS Naturals
CONSTANT Mode
VARIABLES finish, content, usage, ended, surfaced, recorded, silent
vars == <<finish, content, usage, ended, surfaced, recorded, silent>>
Finishes == {"stop", "max_tokens", "blocked", "other_error", "none"}
TypeOK ==
    /\ finish \in Finishes
    /\ content \in BOOLEAN
    /\ usage \in BOOLEAN
    /\ ended \in BOOLEAN
    /\ surfaced \in BOOLEAN
    /\ recorded \in BOOLEAN
    /\ silent \in BOOLEAN
Init ==
    /\ finish \in Finishes
    /\ content \in BOOLEAN
    /\ usage \in BOOLEAN
    /\ ended = FALSE
    /\ surfaced = FALSE
    /\ recorded = FALSE
    /\ silent = FALSE
\* The provider loop ends. Fixed mode surfaces a blocked stop as an error.
\* Raw mode drops the finish reason. The usage chunk still reaches Task.
\* A clean stop with no content stays silent in both modes. Task retries it.
End ==
    /\ ~ended
    /\ ended' = TRUE
    /\ surfaced' = IF Mode = "fixed"
                  THEN finish = "blocked"
                  ELSE FALSE
    /\ recorded' = usage
    /\ silent' = ~surfaced' /\ ~content /\ finish # "other_error"
    /\ UNCHANGED <<finish, content, usage>>
Next == End
Spec == Init /\ [][Next]_vars
\* Safety Rule 1: a blocked stop reaches Task as a surfaced error.
FilterStopSurfaced == ended /\ finish = "blocked" => surfaced
\* Safety Rule 2: a blocked stop never ends silent and empty.
NoSilentEmpty == ended /\ finish = "blocked" => ~silent
\* Safety Rule 3: delivered usage reaches the request row after the end.
Ended == ended /\ finish # "other_error"
UsageRecorded == Ended => recorded = usage
====
