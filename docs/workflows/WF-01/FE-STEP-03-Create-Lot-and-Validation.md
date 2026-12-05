# WF-01 FE-STEP 03 - Create Lot and Validation

## 1. Acceptance Status

Status: Implemented and accepted for the targeted Happy Path scope.

Platform: Flutter Desktop (Windows).
Actor: Farm Manager.
Feature branch: feat/crab-lot-creation-ui.

Backend and Web repositories are outside the implementation scope.

The frontend implementation follows the existing WF-01 backend
contract. No backend schema, endpoint, migration, or domain rule
was changed by this frontend step.

## 2. Objective

Complete the Manager Create Lot experience while preserving
the existing Desktop layout and component styling.

The dialog validates declared inbound information, resolves the
current authorized farming area, requests a non-reserved lot code
preview, and submits the lot through the existing backend API.

## 3. Repository Baselines

- App: 7a49378ddc96d4b3626dd99e934f34012f4ac32d
- Backend: c5398a310f5b00f5aa48a651515131fd223e16bc
- Web: fcd54675a2a471ec7ea982ebcf35bfa158a06895

## 4. Business Rules

### 4.1 Actor and Area Scope

- Only an authorized Farm Manager may use the Create Lot flow.
- The selected Dashboard area defines the Desktop creation scope.
- The area must belong to the Manager's assigned areas.
- Explicit active metadata and active status are required.
- Missing, contradictory, or inactive area metadata is rejected
  by the area eligibility resolver.
- The dialog binds the current area and session generation when opened.
- The displayed area name is read-only.
- Saving is guarded against a changed dialog service, area, or session.
- The Desktop dialog submits exactly one farmingAreaId.
- The backend remains authoritative for permissions and eligibility.

### 4.2 Multi-Area Compatibility

The original implementation provided a multi-area checkbox selector.

Following manual acceptance, the project owner requested a
Dashboard-scoped Create Lot experience instead.

The final Desktop dialog does not allow selection of additional areas.

This is a frontend interaction restriction, not a change to the
backend rule allowing a Crab Lot to be associated with multiple areas.

The existing service and API multi-area capability is preserved.
Existing multi-area contract tests remain valid.

### 4.3 Declared Inbound Information

The Create Lot form validates:

- Required trimmed lot name, maximum 128 characters.
- Positive quantity within the Int32 range.
- Dead on arrival between zero and declared quantity.
- Optional finite, nonnegative weight and cost inputs.
- Supported numeric precision and storage boundaries.
- Minimum and maximum weight consistency.
- Supported initial declared condition.

Optional empty inputs are supported.

The initial declared condition is not an accepted inspection result.

Derived frontend cost and weight calculations are informational.
Backend validation and calculations remain authoritative.

### 4.4 LotCode

GET /api/crab-lots/next-code provides a preview.

The preview uses the selected import date and time.
Changing the import date or time refreshes the preview.

A preview is not a code reservation.

The Desktop Create Lot dialog omits the lotCode field so that
the backend allocates the official code at creation time.

No fabricated official code is generated on the frontend.

### 4.5 Initial Workflow State

A newly created lot is expected to have:

- Workflow status: Pending.
- StockedAt: null.
- ClosedAt: null.
- RegisteredQuantity: zero.
- Initial declared live target: Quantity minus DeadOnArrival.

The declared live target is not the accepted inspection target.

Inspection, stocking authorization, crab registration, and box
allocation are separate subsequent WF-01 steps.

### 4.6 Create Success and Optional Images

The successful Create Lot API response is the creation success boundary.

Optional image upload and subsequent detail refresh are handled
separately from the confirmed creation result.

An auxiliary failure must not convert a confirmed creation into
a failed Create Lot response.

A nonfatal warning is exposed when auxiliary processing fails.

This implementation does not introduce automatic Create Lot retries
or an idempotency protocol for an ambiguous network failure.

### 4.7 List and Detail Synchronization

- The authoritative created lot is used for scoped cache updates.
- Only lots belonging to the current area are inserted into its cache.
- Existing list filters are preserved.
- The selected detail is updated when the created lot is in scope.
- Refresh failures are reported separately from confirmed creation.
- Stale asynchronous responses are guarded by session generation.

## 5. API Integration

Existing backend endpoints:

- GET /api/farming-areas
- GET /api/crab-lots/next-code
- POST /api/crab-lots
- GET /api/crab-lots

Existing optional lot photo upload and detail retrieval are reused.

The final Desktop Create Lot request uses farmingAreaId from the
bound Dashboard area. It does not submit farmingAreaIds, lotCode,
workflow status, StockedAt, or ClosedAt from the dialog.

The service continues to support compatible single-area and
multi-area request forms.

## 6. Implementation Files

### production_models.dart

Adds explicit area eligibility metadata without changing the
existing area status display contract.

### crab_service.dart

Adds eligible area resolution and compatible area request handling.

Separates confirmed creation from optional image processing.
Provides scoped cache behavior, nonfatal import warnings,
and a result-returning refresh method.

### production_cloud_api.dart

Supports compatible single-area and multi-area payloads.
Validates lot code preview responses and preserves backend
authority over official lot code allocation.

### crab_lot_creation_validator.dart

Provides strict inbound form validation, numeric parsing,
precision checks, storage limits, and condition validation.

### crab_lot_import_dialog.dart

Integrates inbound validation, automatic lot code allocation,
date/time preview refresh, and current area binding.

The final implementation displays the current area name
in a read-only field with a lock indicator.

The obsolete multi-area checkbox selector has been removed.

### crab_lot_inbound_page.dart

Preserves confirmed creation feedback and updates the list
and detail state only within the appropriate current area.

### wf01_crab_lot_creation_test.dart

Contains exactly five new targeted critical tests.

## 7. Current Area Binding Adjustment

Checkpoint FE-STEP 03F-FIX.1 implemented the final UI policy.

Incremental production modification: one dialog file.

The final dialog captures:

- Bound CrabService identity.
- Bound Dashboard area ID.
- Bound session scope generation.

The current area is resolved through fetchEligibleLotAreas().
The area name is displayed without an editable selector.

The Create Lot request supplies the bound farmingAreaId.

No changes were made to backend multi-area support.

## 8. Automated Verification

Final verification was performed after the Current Area Binding fix.

### Static Analysis

- Exit code: 0.
- Errors: 0.
- Warnings: 30.
- Infos: 510.
- Total diagnostics: 540.

Nonfatal diagnostics remain. Global lint cleanup and framework
deprecation migrations are outside the WF-01 scope.

### Targeted Regression

New critical tests:

| ID | Coverage | Result |
| --- | --- | --- |
| CT-03-01 | Strict declared input validation | PASS |
| CT-03-02 | Active metadata and assigned area scope | PASS |
| CT-03-03 | Multi-area payload and automatic backend LotCode | PASS |
| CT-03-04 | Confirmed creation survives optional image failure | PASS |
| CT-03-05 | Scoped cache, refresh failure and session isolation | PASS |

Existing Manager permission tests: 6 passed.
Existing workflow foundation tests: 4 passed.

Total targeted regression: 15 passed, zero failed.

New test budget: 5 of 5.

No additional tests were introduced during the Current Area fix.

### Windows Build

- Configuration: Windows Debug.
- Flutter build exit code: 0.
- Final reported build duration: 20.3 seconds.
- Expected Windows executable: verified.
- Dependencies: preserved.

The build used the existing toolchain and an inert temporary
environment configuration.

The original source and packaged environment files were restored.

## 9. Manual Happy Path Verification

The original implementation received user-reported PASS results
for all twelve Happy Path scenarios.

| ID | Scenario | Result |
| --- | --- | --- |
| HP-03-01 | Open Create Lot dialog | PASS |
| HP-03-02 | Default area | PASS |
| HP-03-03 | Original multi-area selection | PASS - superseded |
| HP-03-04 | Active assigned area eligibility | PASS |
| HP-03-05 | LotCode preview | PASS |
| HP-03-06 | Full valid input | PASS |
| HP-03-07 | Optional fields | PASS |
| HP-03-08 | Official backend LotCode | PASS |
| HP-03-09 | Initial Pending status | PASS |
| HP-03-10 | Initial lifecycle | PASS |
| HP-03-11 | Area-aware list and detail | PASS |
| HP-03-12 | Existing layout preservation | PASS |

HP-03-03 describes the original UI and is superseded by the
final read-only Current Area policy.

### Post-Fix Manual Verification

| ID | Scenario | Result |
| --- | --- | --- |
| HP-FIX-01 | Current Area Display | PASS |
| HP-FIX-02 | Read-only Area | PASS |
| HP-FIX-03 | Single Area Creation | PASS |
| HP-FIX-04 | Dashboard Area Switching | PASS |
| HP-FIX-05 | Existing UI Regression | PASS |

Final focused manual verification: 5 of 5 passed,
as reported by the project owner.

The original twelve results and the five post-fix results
describe successive implementations. They are not seventeen
independent automated tests of the final implementation.

## 10. Source Integrity

The final production and test change set contains seven files.

The documentation adds one further authorized file.

Final pre-publication verification includes:

- Accepted source fingerprints: 7/7.
- Preserved fingerprints: 10/10.
- Generated normalized content: 11/11.
- Existing test and dependency lock raw hashes: preserved.
- Protected Backend and Web repositories: unchanged.
- Local main: preserved.
- Git diff check: PASS.

Generated files with line-ending-only status differences
are excluded from the publication change set.

## 11. Known Limitations

- The automated verification is targeted, not a full regression suite.
- The image failure test does not independently prove successful upload
  followed by a failed detail refresh.
- Current Area Binding is covered by source verification and manual
  scenarios, but does not have a dedicated widget test.
- A changed session while the same dialog remains open was not separately
  exercised in the reported manual scenarios.
- Runtime database identity and backend commit were not independently
  verified during the reported manual acceptance.
- Manual PASS results are based on the project owner's report.
- No production deployment or VPS deployment is claimed.
- Windows Release and Android builds are outside this step.
- Broader error paths and UI hardening remain outside Happy Path scope.
- No migrations or backend database changes were executed by the
  automated implementation and verification scripts.

Acceptance does not constitute unrestricted production readiness.

## 12. Handoff

The next frontend workflow step is:

FE-STEP 04 - Manager Direct Inspection.

New lots created by the Desktop flow begin in Pending status
and are available for the subsequent inspection workflow.

Preserve the existing area-scoped Dashboard interaction,
backend authorization rules, and current visual design.
