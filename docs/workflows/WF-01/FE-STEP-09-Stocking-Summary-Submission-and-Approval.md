# FE-STEP 09 - Stocking Summary Submission and Approval

## Scope and acceptance

WF-01 Frontend Happy Path STEP 01-08 were merged into main per owner confirmation. STEP 09 extends Staff Mobile and Manager Desktop, preserving Admin Web and Backend contracts. Final merge of STEP 09 remains pending at documentation time.

- App baseline: `fb2f55c60d776c306ecb9deb9b5a0089eaf396a6`.
- Backend baseline: `279eeb497846a48ca0c3f57e81e8ed17cb997f6a`.
- Branch: `feat/stocking-summary-approval-ui`.
- No Backend, database or migration changes.

## Workflow

Staff submits a canonical valid Draft via POST `/api/crab-lots/{id}/stocking/summary/{summaryId}/submit`. Responsible Manager uses the corresponding `/approve` or `/reject` POST. All mutations require expected lot, assignment and summary versions. Approval accepts optional review notes; rejection requires a nonblank reason (maximum 2000 characters). Backend owns identity, versions, timestamps and transitions.

| Operation | Lot | Assignment | Summary |
| --- | --- | --- | --- |
| Before submit | Allocating | InProgress | Draft |
| Submit | PendingApproval | SummarySubmitted | Submitted |
| Approve | Completed | Completed | Approved |
| Reject | Allocating | InProgress | Rejected |

Rejected history remains immutable; staff generates a new working revision and submits its canonical ID. Approval does not independently close the lot; StockedAt is preserved. Reject may permit stale submitted summaries where Backend authorizes it. Submitted and completed views are read-only according to lifecycle. Existing refresh, authentication and mutation protections are reused.

## Verification

- Mobile critical 3/3, Desktop critical 2/2; Mobile regression 12/12, Desktop regression 2/2; total 19/19 passed.
- Windows, Android APK, Desktop Web JavaScript and Mobile Web JavaScript: all four release builds passed.
- Targeted analysis: zero errors and warnings; 247 informational diagnostics across ten production files.
- FIX.1 corrected two test fixtures only; no production source change.
- Manual QA confirmed by project owner on 2026-12-07: Submit/Approve 12/12; Reject/Regenerate/Resubmit 10/10; protections 5/5. Total 27/27. This is owner-reported runtime evidence, not independently observed.
- Five new tests focus on contracts and revision semantics; they do not independently establish all transport/session behavior.
- Evidence: external `09D-Verification` directory; eight successful gate manifests and logs, twelve source fingerprints.

## Deferred findings and limitations

F07-06 optional registration gender; F07-07 legacy registration UI gating; F08-02 registration correction execution unavailable because canonical CrabConcurrencyVersion read source remains unresolved. RegistrationDataVersion is not a substitute. Resubmission is accepted only within supported regeneration/notes scope.

Preserve previously deferred stocking reassignment UI, detailed mutation errors, persistent uncertain-outcome recovery, realtime polling, secondary detail integration, staff/area name fallback, full edge-case verification, missing mobile assets/icons, Kotlin plugin compatibility, Desktop CupertinoIcons font diagnostic, Mobile Wasm incompatibility, deprecated PWA strategy, unused _place and informational lint diagnostics. NuGet fallback and LF/CRLF diagnostics are nonblocking in the accepted run. JavaScript builds do not establish Wasm readiness.

## Handoff

After owner-confirmed merge, close WF-01 Frontend Happy Path and prepare FIX phase separately. No automatic merge, WF-02 or FIX implementation. Happy Path acceptance is not absolute production readiness.
