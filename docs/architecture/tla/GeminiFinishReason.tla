---- MODULE GeminiFinishReason ----
\* Source: GeminiHandler.createMessage reads candidate.finishReason and
\*   promptFeedback.blockReason per chunk. It yields usage, then throws.
\* Sink: Task.attemptApiRequest first-chunk ask and the consumer loop
\*   usage recording in Task.ts.
\* Failure: a blocked finish reason ends with no content chunks. The provider
\*   yields usage only. Task reports the model response as empty.
\* Failure: a blocked finish reason keeps its usage off the request row, or
\*   counts it twice (once from the stream, once from the error).
\* Invariants: FilterStopSurfaced, NoSilentEmpty, UsageRecorded.
\* Expected before the run: Raw fails all three invariants.
\* Replay: the provider test drives SAFETY with empty parts into createMessage.
\*   The unfixed stream yields usage only. Task then shows the empty error.
\* Result: GeminiFinishReason.cfg (fixed) passes. Raw fails. See check.sh.
\* Cost: each run is under 5 seconds by design. Agent time is not measured.
\* Not modeled: candidate index and tool-part errors.
\* Code check: gemini.spec.ts and Task.spec.ts prove the surfaced stop and
\*   the single usage record on the real handler and the real Task loop.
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
    /\ recorded' = IF Mode = "fixed" THEN usage ELSE FALSE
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
