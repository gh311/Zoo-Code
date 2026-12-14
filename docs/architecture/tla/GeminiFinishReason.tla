---- MODULE GeminiFinishReason ----
\* Source: GeminiHandler.createMessage reads candidate.finishReason and
\*   promptFeedback.blockReason per chunk. It yields usage, then throws.
\*   The stop check runs after the chunk yields its parts. The catch-all
\*   OTHER counts only when no content reached the consumer.
\* Sink: Task.attemptApiRequest first-chunk ask and the consumer loop
\*   usage recording in Task.ts.
\* Failure: a blocked finish reason ends with no content chunks. The provider
\*   yields usage only. Task reports the model response as empty.
\* Failure: a blocked finish reason keeps its usage off the request row, or
\*   counts it twice (once from the stream, once from the error).
\* Failure: a catch-all OTHER stop follows delivered content. The provider
\*   throws after the content. Task masks the complete answer as a failure.
\* Invariants: FilterStopSurfaced, NoSilentEmpty, UsageRecorded,
\*   CatchAllGuarded.
\* Expected before the run: Raw fails the first three invariants.
\*   Eager fails CatchAllGuarded only (the sabotage mode). Both
\*   sabotage cfgs list all four invariants. fixed lists all four too.
\* Replay: the provider test drives SAFETY with empty parts into createMessage.
\*   The unfixed stream yields usage only. Task then shows the empty error.
\*   The OTHER-with-text test drives the same-chunk order on the real handler.
\* Result: GeminiFinishReason.cfg (fixed) passes (28 distinct states).
\*   Raw fails (22 states). Eager fails (22 states). check.sh stops
\*   DFS at the first violation, so sabotage counts are run prefixes.
\*   The fixed count is 28, not 40: each Init tuple has two End
\*   successors that differ only in silent. TLC merges the pair when
\*   silent takes the same value, so 12 tuples yield one end state.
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
\* The catch-all surfaces only with no content (any chunk, final included).
End ==
    /\ ~ended
    /\ ended' = TRUE
    /\ surfaced' = (IF Mode = "fixed"
                     THEN finish = "blocked"
                          \/ (finish = "other_error" /\ ~content)
                     ELSE IF Mode = "eager"
                          THEN finish = "blocked" \/ finish = "other_error"
                          ELSE FALSE)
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
UsageRecorded == ended => recorded = usage
\* Safety Rule 4: a catch-all stop after content never masks the answer.
CatchAllGuarded == ended /\ finish = "other_error" /\ content => ~surfaced
====
