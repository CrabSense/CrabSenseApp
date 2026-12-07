# WF-01 FE-STEP 08 — Stocking Summary and Readiness

## Status and scope

Happy Path scope accepted on 2026-12-07, with explicit user-approved deferral of F08-02. This is not acceptance of the Registration Correction execution workflow. STEP 09 submission, approval, rejection and resubmission remain outside this step. Feature integration/merge status must be confirmed separately.

## Implementation

- Staff Mobile: canonical summary review, generate/regenerate, notes, validity findings, registration/allocation snapshot and revision history; existing stocking detail entry point and authoritative refresh.
- Manager Desktop: read-only summary review, snapshot, validity and revision history, with scoped access and refresh. No manager mutation introduced.
- Backend remains authoritative for IDs, revisions, quantities, timestamps, validity and concurrency. Generate/regenerate does not submit or close the lot. Happy Path retains lot Allocating and assignment InProgress.
- Mobile session sequencing, mutation locking and stale/uncertain response protections; Desktop scoped reads and consistency checks. Persistent recovery after app restart remains deferred.
- Correction route and DTO foundation present; PATCH execution unavailable. Do not infer or substitute a Crab version.

## Backend contracts

Under `/api/crab-lots/{id}`: GET and POST `/stocking/summary` (POST generates/regenerates), GET `/stocking/summary/history`; PATCH `/stocking/crabs/{crabId}/registration` is not enabled in this frontend scope. Readiness comes from the canonical review response, not solely registration completion. History is read-only metadata. Authorization and concurrency are governed by Backend.

## Reviewed baselines

- App base and reviewed remote main: `588fa180f83f0bd07d7b36f826dbc80d3f9bc25b`.
- Backend local: `79e875fa91895fc6d05afbf99e7aed3d7c5736f4`.
- Backend reviewed remote main: `d29a4cc694ece69e03f7f6a9e610b1677cd91d01`.
- Desktop SDK revision: `6b182d2c7585eba26d4edce0f97630effd256c33`.
- Mobile SDK revision: `c197ca5199e9ee5661e865596c9c07294dfab51c`.

## Verification

- Targeted static analysis: no errors or warnings in the reported checks; informational diagnostics retained.
- CT08-01 through CT08-04: 4/4 PASS (model/contract behavior, not comprehensive provider transport testing).
- Mobile targeted regression: 8/8 PASS; Desktop targeted regression: 2/2 PASS; total 14/14.
- Windows Release, Android APK Release, Desktop Web JavaScript Release, Mobile Web JavaScript Release: PASS; artifact SHA-256 verified. Local compilation only; hosted deployment and Wasm Release not verified.
- User-reported Manual Happy Path QA: 15/15 PASS, including generate/regenerate, canonical validity/history, duplicate tap, obsolete session response isolation, Manager refresh and STEP 09 boundary.
- F08-02 excluded from QA PASS counts; CT08-05 reserved for FIX phase. No new Backend changes.

## Deferred findings and STEP 09 handoff

F08-02 (explicitly approved for deferral after STEP 09): first Correction requires a verified canonical `ExpectedCrabVersion`/`CrabConcurrencyVersion` read source. `RegistrationDataVersion` is not a substitute. Absence of a suitable contract across the entire Backend has not been proven. Audit remaining read contracts in FIX phase; if a Backend change is required, obtain separate approval. Do not enable unsafe PATCH or claim Correction is implemented. Rejection/resubmission UI in STEP 09 must not assume Correction is available; correction-dependent paths remain limited until FIX.

Earlier deferred items remain open: F07-06 optional registration gender field; F07-07 legacy registration UI gating; persistent uncertain-outcome recovery; reassignment UI; detailed mutation error handling; realtime polling; secondary detail panel; names fallback; full edge-case verification. Existing diagnostics include unused `_place`, informational lints, missing mobile icons assets, KGP compatibility, Desktop CupertinoIcons, Mobile Wasm incompatibility, deprecated PWA flag and NuGet fallback. No new completion claims for these items.
