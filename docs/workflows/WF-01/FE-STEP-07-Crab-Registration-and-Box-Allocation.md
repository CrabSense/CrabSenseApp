# WF-01 FE-STEP 07 - Crab Registration and Box Allocation

## Scope and baseline
- App branch: `feat/crab-registration-box-allocation-ui`.
- App baseline: `a5463d1fa4203ee38038accc1002e304781be83a`.
- Backend baseline: `79e875fa91895fc6d05afbf99e7aed3d7c5736f4`.
- Frontend only: Mobile Farm Staff registration and Desktop Farm Manager monitoring. Backend, database and migrations are unchanged in this scope.

## Implemented Happy Path
- Staff enters registration from an InProgress stocking task. The Backend remains authoritative for actor, assignment, area, target, identity, concurrency and physical box eligibility.
- Single and batch registration use one atomic POST `/api/crab-lots/{id}/stocking/register`. Single uses one item; batch supports up to 80 items. Manual selection supplies distinct box IDs; Automatic selection delegates allocation to the Backend. Available boxes are candidates, not a guarantee of eligibility.
- Request validation, pinned authentication, fresh preflight, duplicate submission protection, session isolation and authoritative refresh are integrated. No automatic mutation retry. Uncertain outcomes are protected within the current provider lifecycle.
- Mobile refreshes task/detail and invalidates relevant crab/box caches. Desktop monitors scoped crab and allocation data without a new Manager mutation path.
- At RemainingQuantity = 0, registration stops; Lot remains Allocating and Assignment remains InProgress. Summary creation/submission and approval are outside this step.

## Verification evidence
- 07E-FIX1-20261207-064429-966: seven targeted production analyses, 106 info diagnostics, zero analyzer warnings/errors; five new critical tests, 12 Mobile regression tests and 10 Desktop regression tests passed (27/27).
- Windows, Android APK, Desktop Web JS and Mobile Web JS release builds passed (4/4). No actual Wasm build acceptance. Tests use mocked transport and are not independent proof of Backend transaction integrity.
- SDKs: Desktop 3.44.9 (`6b182d2c7585eba26d4edce0f97630effd256c33`); Mobile 3.47.9 (`c197ca5199e9ee5661e865596c9c07294dfab51c`).
- Manual QA: 12/12 PASS, reported by the user; no independent runtime replay by the reviewer.

| Manual QA scenario | Reported result |
|---|---|
| Staff opens InProgress stocking task | PASS |
| Target, registered and remaining quantities | PASS |
| Single manual registration | PASS |
| Single automatic registration | PASS |
| Batch registration | PASS |
| Canonical crab, QR and box codes | PASS |
| Task and detail refresh | PASS |
| Crab and box cache refresh | PASS |
| Manager monitoring and progress | PASS |
| Remaining zero disables additional registration | PASS |
| Lot Allocating and assignment InProgress | PASS |
| No automatic summary submission | PASS |

## Open findings - not accepted as completed
- F07-06: optional gender is not exposed in the registration form.
- F07-07: legacy registration UI does not fully exclude canonical workflow lots; Backend guard remains authoritative.
- Proposed deferral to FIX phase after STEP 09 requires explicit user acceptance before commit/push. Manual QA success does not imply acceptance of these omissions.
- Available box candidate filtering differs from canonical transaction eligibility. Backend validates final allocation.
- Existing asset directory diagnostic, Kotlin plugin warning, deprecated PWA option, Desktop font warning, Mobile Wasm incompatibility, informational lints and persistent uncertain-outcome recovery across restart remain outside this Happy Path checkpoint.

## Release boundary
Documentation and scope verification only. Commit/push require explicit approval; no automatic merge. STEP 08 begins from the canonical registration-complete state after STEP 07 is merged.
