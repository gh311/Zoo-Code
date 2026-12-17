---- MODULE ProviderModelEdit ----
(* Subsystem: provider profile model edits -- the persisted manifest and the
   live handler for one model edit through updateProfileModel.
   Source: ClineProvider.updateProfileModel reads the stored profile
   (ProviderSettingsManager.getProfile), merges the model patch, and saves it
   through persistProviderProfile inside the provider profile mutation queue.
   Sink 1: the named profile store (ProviderSettingsManager.saveConfig).
   Sink 2: the supporting stores: mode config (setModeConfig), profile
   metadata (listApiConfigMeta), and the selection (currentApiConfigName).
   Sink 3: the active provider settings (ContextProxy.setProviderSettings).
   Sink 4: the live task handler (updateTaskApiHandlerIfNeeded).
   ForeignEdit models a second window that saves the same profile while this
   edit is in flight. The local mutation queue does not serialize that window.

   Failures (issue 3084):
   F1. A failed model edit restores the older snapshot over the saved profile,
       so a concurrent newer edit is lost.
   F2. A supporting-store failure still publishes the new active model.
   F3. A failed edit reports a clean result after a storage write started.
   F4. The live handler changes before every storage write succeeds.

   Invariants (each is the opposite of one failure):
   NoStaleRollback -- F1: after a failed edit whose named write ran, the saved
   profile is never the pre-edit snapshot.
   ActiveUnchangedOnFailure -- F2: a failed edit keeps the active model.
   PartialReportOnFailure -- F3: every failed edit reports partial.
   HandlerPublishAfterStorage -- F4: the live handler changes only on success.
   SuccessfulEditPublishes -- the success path publishes the merged model.

   Sabotage configs (one override each, must fail the named invariant only):
   SnapshotRollback sets RollbackMode = "snapshot-replay" -> NoStaleRollback.
   ParallelActive sets ActiveWriteMode = "parallel" -> ActiveUnchangedOnFailure.
   GenericReport sets ReportMode = "clean" -> PartialReportOnFailure.
   EarlyHandler sets HandlerMode = "before-storage" ->
   HandlerPublishAfterStorage.

   Expected before the run: base passes; each variant fails its named
   invariant. Findings after the run: the pre-fix code matches F1 (the
   updateProfileModel rollback save), F2 (Promise.allSettled writes the active
   settings in parallel with the supporting stores), and F3 (a successful
   rollback shows the generic create_api_config error). F4 is a guard: the
   pre-fix code updates the live handler only after the activation writes.
   No separate model defect was found.
   Cost: TLC 1.7.4, base cfg passes with 84 distinct states (every cfg under
   2 seconds). Each variant fails only the invariant its cfg lists; checked
   with direct TLC runs (Invariant <name> is violated).

   Ratchet counts: 0 covered, 0 added, 0 gap (first version, no review round).
*)
EXTENDS Naturals, FiniteSets, TLC

CONSTANTS Models
CONSTANTS RollbackMode        \* "none" | "snapshot-replay"
CONSTANTS ActiveWriteMode     \* "after-supporting" | "parallel"
CONSTANTS ReportMode          \* "partial" | "clean"
CONSTANTS HandlerMode         \* "after-storage" | "before-storage"

VARIABLES snapshot, merged, saved, active, handler, phase, namedCommitted, report
vars == <<snapshot, merged, saved, active, handler, phase, namedCommitted, report>>

Init ==
    /\ snapshot \in Models
    /\ merged \in Models
    /\ merged /= snapshot
    /\ saved = snapshot
    /\ active = snapshot
    /\ handler = snapshot
    /\ phase = "ready"
    /\ namedCommitted = FALSE
    /\ report = "none"

(* First write: the named profile store. *)
SaveNamedOk ==
    /\ phase = "ready"
    /\ phase' = "mode"
    /\ saved' = merged
    /\ namedCommitted' = TRUE
    /\ UNCHANGED <<snapshot, merged, active, handler, report>>

SaveNamedFail ==
    /\ phase = "ready"
    /\ phase' = "failed"
    /\ report' = IF ReportMode = "partial" THEN "partial" ELSE "clean"
    /\ UNCHANGED <<snapshot, merged, saved, active, handler, namedCommitted>>

(* A concurrent window saves a newer value for the same profile. *)
ForeignEdit ==
    /\ phase \in {"mode", "metadata", "active"}
    /\ saved' \in Models \ {snapshot, merged}
    /\ UNCHANGED <<snapshot, merged, active, handler, phase, namedCommitted, report>>

(* Supporting stores: mode, then profile metadata. *)
ModeOk ==
    /\ phase = "mode"
    /\ phase' = "metadata"
    /\ UNCHANGED <<snapshot, merged, saved, active, handler, namedCommitted, report>>

ModeFail ==
    /\ phase = "mode"
    /\ phase' = "failed"
    /\ report' = IF ReportMode = "partial" THEN "partial" ELSE "clean"
    /\ saved' = IF RollbackMode = "snapshot-replay" THEN snapshot ELSE saved
    /\ active' = IF ActiveWriteMode = "parallel" THEN merged ELSE active
    /\ handler' = IF HandlerMode = "before-storage" THEN merged ELSE handler
    /\ UNCHANGED <<snapshot, merged, namedCommitted>>

MetadataOk ==
    /\ phase = "metadata"
    /\ phase' = "active"
    /\ UNCHANGED <<snapshot, merged, saved, active, handler, namedCommitted, report>>

MetadataFail ==
    /\ phase = "metadata"
    /\ phase' = "failed"
    /\ report' = IF ReportMode = "partial" THEN "partial" ELSE "clean"
    /\ saved' = IF RollbackMode = "snapshot-replay" THEN snapshot ELSE saved
    /\ active' = IF ActiveWriteMode = "parallel" THEN merged ELSE active
    /\ handler' = IF HandlerMode = "before-storage" THEN merged ELSE handler
    /\ UNCHANGED <<snapshot, merged, namedCommitted>>

(* Active snapshot write: runs only after the supporting stores succeed. *)
ActiveOk ==
    /\ phase = "active"
    /\ phase' = "handler"
    /\ active' = merged
    /\ UNCHANGED <<snapshot, merged, saved, handler, namedCommitted, report>>

ActiveFail ==
    /\ phase = "active"
    /\ phase' = "failed"
    /\ report' = IF ReportMode = "partial" THEN "partial" ELSE "clean"
    /\ saved' = IF RollbackMode = "snapshot-replay" THEN snapshot ELSE saved
    /\ handler' = IF HandlerMode = "before-storage" THEN merged ELSE handler
    /\ UNCHANGED <<snapshot, merged, active, namedCommitted>>

(* Live handler publish: runs only after every storage write succeeds. *)
PublishHandler ==
    /\ phase = "handler"
    /\ phase' = "succeeded"
    /\ handler' = merged
    /\ report' = "success"
    /\ UNCHANGED <<snapshot, merged, saved, active, namedCommitted>>

Next ==
    \/ SaveNamedOk
    \/ SaveNamedFail
    \/ ForeignEdit
    \/ ModeOk
    \/ ModeFail
    \/ MetadataOk
    \/ MetadataFail
    \/ ActiveOk
    \/ ActiveFail
    \/ PublishHandler

TypeOK ==
    /\ phase \in {"ready", "mode", "metadata", "active", "handler", "succeeded", "failed"}
    /\ report \in {"none", "partial", "clean", "success"}
    /\ snapshot \in Models
    /\ merged \in Models
    /\ saved \in Models
    /\ active \in Models
    /\ handler \in Models
    /\ namedCommitted \in BOOLEAN

(* F1 opposite: a failed edit never replays the pre-edit snapshot. *)
NoStaleRollback == (phase = "failed" /\ namedCommitted) => saved /= snapshot

(* F2 opposite: a failed edit keeps the active model. *)
ActiveUnchangedOnFailure == phase = "failed" => active = snapshot

(* F3 opposite: a failed edit reports a partial write. *)
PartialReportOnFailure == phase = "failed" => report = "partial"

(* F4 opposite: the live handler changes only after storage succeeds. *)
HandlerPublishAfterStorage == handler /= snapshot => phase = "succeeded"

(* Success path: the merged model reaches the active settings and handler. *)
SuccessfulEditPublishes == phase = "succeeded" => (active = merged /\ handler = merged)

Spec == Init /\ [][Next]_vars

====
