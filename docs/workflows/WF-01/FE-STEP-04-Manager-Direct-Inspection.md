# WF-01 FE-STEP 04 - Manager Direct Inspection

## 1. Implementation Status

- Platform: CrabSense Desktop (Windows).
- Actor: Farm Manager.
- Feature branch: feat/crab-lot-manager-inspection-ui.
- Implementation baseline: b328938844030daa94fce58f497759dcfe39da72.
- Verification date: 2026-12-06.
- Implementation mode: Happy Path First.
- Production implementation: completed.
- Automated verification: completed.
- Windows Debug Build: passed.
- Manual Happy Path: 12/12 passed, as reported by the operator.
- Commit, remote synchronization and merge: pending.

## 2. Objective

Enable an authorized Farm Manager to perform a direct inspection
of a newly created crab lot using the existing Desktop inbound
management interface.

The Manager enters actual inspection quantities independently
of the declared inbound quantities. The Backend determines
the accepted inspection result and canonical lot workflow state.

The implementation preserves the existing Desktop layout,
Backend contracts and WF-01 domain rules.

## 3. Scope

### Included

- Manager direct inspection eligibility.
- Dedicated inspection request and response models.
- Actual quantity and evidence validation.
- Dedicated inspection POST and GET integration.
- Session-aware execution protection.
- Shared direct inspection dialog.
- Existing inbound detail panel integration.
- Existing full detail page integration.
- Read-only accepted inspection report.
- Authoritative synchronization of the two existing lot caches.
- Five critical automated tests and targeted regression.

### Excluded

- Backend source changes.
- Database schema and migration changes.
- Admin Web implementation.
- Mobile application implementation.
- Staff inspection assignment and execution.
- Stocking assignment and stocking execution.
- Crab registration and box allocation.
- Stocking summary submission and approval.
- Comprehensive error-case UI hardening.
- Dependency upgrades and unrelated refactoring.

## 4. Business Rules

1. Only an authorized Farm Manager may perform direct inspection.
2. The Manager must have authorization covering the entire lot.
3. The lot must belong to the selected Dashboard Area.
4. The lot must be Pending, open and not yet stocked.
5. Canonical registered quantity must be zero, with no existing
   inspection assignment or report.
6. Actual quantity is independent of the declared quantity.
7. Actual quantity must be a positive integer within Int32 range.
8. Actual dead-on-arrival quantity is required and must be
   between zero and actual quantity.
9. Good inspection requires at least one live crab.
10. Bad inspection may have zero or positive live quantity.
11. Condition notes and rejection reason are optional, with a
    maximum length of 2000 characters each.
12. Good inspection must not contain a nonblank rejection reason.
13. Evidence is optional, limited to ten registered lot image URLs.
    Each URL must satisfy the HTTPS and length validation rules.
14. Successful direct inspection creates an Accepted report.
15. Good transitions the lot to Allocating; Bad transitions it
    to Cancelled.
16. Accepted inspection reports are read-only and cannot be
    submitted again through this workflow.
17. Declared quantity, declared DOA, StockedAt and ClosedAt
    are not modified by direct inspection.
18. Inspection does not start stocking, register crabs or
    allocate physical boxes.
19. Backend-authoritative responses, session isolation and
    cache synchronization govern the displayed result.

The Backend remains the final authority for authorization,
eligibility, evidence provenance and workflow transitions.

## 5. Workflow Transitions

```mermaid
flowchart TD
    A[Pending crab lot] --> B[Manager direct inspection]
    B --> C{Inspection result}
    C -->|Good| D[Accepted inspection report]
    C -->|Bad| E[Accepted inspection report]
    D --> F[Allocating]
    E --> G[Cancelled]
```

An Accepted inspection report describes the report lifecycle,
not necessarily a Good inspection result.

A successful Bad inspection therefore produces an Accepted
report while the associated lot becomes Cancelled.

## 6. Dedicated API Contracts

### Direct inspection mutation

- Method: POST.
- Route: /api/crab-lots/{id}/inspections/direct.
- Authorized actor: Farm Manager.
- Content type: application/json.
- Authentication: existing Bearer token contract.
- Response: ApiResponse containing the dedicated direct
  inspection response DTO.

The request contains only the approved inspection inputs:

```json
{
  "actualQuantity": 110,
  "actualDeadOnArrival": 8,
  "result": "Good",
  "conditionNotes": "Healthy crabs",
  "evidenceUrls": []
}
```

A Bad request may additionally contain rejectionReason.

The client does not submit declared quantities, calculated live
quantity, workflow status, actor identifiers, lifecycle timestamps
or inspection ownership fields as mutation inputs.

The dedicated POST implementation validates the response identity,
inspection mode, accepted report status, revision, quantity values
and expected workflow transition.

### Inspection details

- Method: GET.
- Route: /api/crab-lots/{id}/inspections.
- Response: ApiResponse containing inspection details DTO.

The GET details DTO is distinct from the POST response DTO.

The details response includes lot identity, declared snapshot,
canonical lot status, nullable assignment, nullable latest report,
report history and lot concurrency version.

An explicitly verified empty inspection response is required
before direct inspection becomes available.

Failed or malformed GET responses are never treated as proof
that an inspection assignment does not exist.

### Existing supporting contracts

The implementation reuses existing lot retrieval, lot list,
lot image upload and authenticated lot photo proxy contracts.

It does not add a generic lot update mutation or change
existing Backend routes.

## 7. Architecture

### Models and validation

Dedicated typed models represent:

- CreateDirectCrabLotInspectionRequest.
- CrabLotDirectInspectionResponse.
- CrabLotInspectionAssignment.
- CrabLotInspectionReport.
- CrabLotInspectionDetails.
- CrabLotInspectionResult.

The inspection validator handles integer boundaries, quantity
relationships, result constraints, optional text limits and
evidence URL validation.

Declared quantities and actual inspection quantities remain
independent.

### API integration

CloudApiClient and ProductionCloudApi are reused.

Inspection responses require a valid success envelope and
canonical typed data. Dedicated requests disable redirects.

No automatic mutation retry is introduced.

### Execution service

CrabLotInboundService owns inspection state, eligibility,
execution and reconciliation.

The inspection state distinguishes:

- Not loaded.
- Loading.
- Loaded.
- Unavailable.
- Submitting.
- Accepted.
- Uncertain.

The service uses per-lot execution locks and session generation
checks to prevent duplicate mutation and stale-session results.

Fresh canonical lot and inspection information are checked
before the dedicated POST.

Execution identity is separated from ordinary lot-cache
refreshes. Current authorization is checked before mutation.

A verified accepted response is retained when subsequent
refresh fails. The lot status is not changed optimistically.

Uncertain outcomes require read-only reconciliation instead
of an automatic second POST.

### Desktop UI

The same inspection section is used by the existing inbound
detail panel and full detail page.

The shared dialog collects and validates inspection input.
It returns a typed request to the caller and does not execute
the Backend mutation independently.

Existing list, table, panel and allocation layouts are retained.

The shared inspection section owns the action presentation,
execution notifications, accepted report display and
read-only synchronization controls.

### Evidence

Only registered lot image URLs are eligible for selection.

The client validates exact URL membership against the lot
image inventory. The Backend independently validates
registered evidence provenance.

Accepted report evidence is resolved through the authenticated
lot photo proxy.

Individual crab fallback images and arbitrary external URLs
are not used as inspection evidence.

An unavailable evidence image is represented by a placeholder.

### Accepted report presentation

The accepted report displays:

- Inspection result and report lifecycle status.
- Inspection mode and revision number.
- Declared quantity and declared DOA snapshot.
- Actual quantity, actual DOA and server-provided live quantity.
- Condition notes and rejection reason.
- Evidence images.
- Inspector, responsible Manager and reviewer identifiers.
- Inspection, submission and review timestamps.
- Review notes when available.

The reconciled Accepted GET report is preferred when available.

The verified POST response is retained as a fallback when
GET reconciliation fails.

Snapshot values are selected from one canonical report source
rather than mixed across different report revisions.

User identifiers are displayed without inventing employee
names or introducing an additional lookup dependency.

Timestamps are presented in local application time.

No report edit, delete, reopen or resubmit action is added.

### Dual-cache synchronization

The existing CrabLotInboundService and CrabService instances
are reused.

Both caches are refreshed using authoritative Backend data.

The synchronization process checks:

- Service identity.
- Session and scope generation.
- Selected Dashboard Area.
- Authentication consistency.
- Lot identity and workflow status.
- Relevant quantity and lifecycle values.

A confirmed inspection remains accepted even when one or both
cache refreshes cannot be completed.

The UI provides a read-only synchronization recovery action.

CrabService itself is not modified.

## 8. Implementation Checkpoints

| Checkpoint | Description | Result |
|---|---|---|
| 04A | Contract audit, architecture and repository preparation | PASS |
| 04B | Inspection models and validator | PASS |
| 04C.1 | Dedicated API integration | PASS |
| 04C.2 | Inspection state and eligibility | PASS |
| 04C.3 | Direct inspection execution service | PASS |
| 04D.1 | Shared inspection dialog | PASS |
| 04D.2A | Execution guard hardening | PASS |
| 04D.2B | Existing detail UI integration | PASS |
| 04D.2C | Analyzer baseline comparison | PASS |
| 04E.1 | Accepted inspection report display | PASS |
| 04E.2 | Authoritative dual-cache synchronization | PASS |
| 04F.1A | Critical test contract verification | PASS |
| 04F.1B | Critical tests and targeted regression | PASS |
| 04F.2 | Full analyzer and Windows Debug Build | PASS |
| 04F.3 | Operator-reported manual Happy Path verification | PASS |
| 04G.1 | Workflow documentation | Prepared |
| 04G.2 | Final changeset verification and commit | Pending |
| 04G.3 | Remote synchronization and feature push | Pending |

## 9. Automated Verification

### New critical tests

Test file:

`crabsensedesktop/test/wf01_manager_direct_inspection_test.dart`

| Test | Description | Result |
|---|---|---|
| CT-04-01 | Strict actual inspection validation | PASS |
| CT-04-02 | Exact dedicated POST wire contract | PASS |
| CT-04-03 | Strict canonical response parsing | PASS |
| CT-04-04 | Eligibility and session isolation | PASS |
| CT-04-05 | Execution, duplicate guard and refresh | PASS |

CT-04-05 covers Good, Bad and confirmed POST with failed
subsequent refresh.

Critical test budget: 5/5.

### Existing targeted regression

| Suite | Passed | Failed |
|---|---:|---:|
| wf01_domain_workflow_foundation_test.dart | 4 | 0 |
| wf01_crab_lot_creation_test.dart | 5 | 0 |
| wf01_manager_direct_inspection_test.dart | 5 | 0 |
| Total | 14 | 0 |

Automated HTTP transport uses MockClient with an inert loopback
configuration. No live Backend or shared database is required
by these tests.

The original local environment bytes were restored following
automated verification.

No additional automated tests were introduced beyond the
approved budget.

## 10. Static Analysis and Build

### Full Desktop analyzer

- Errors: 0.
- Warnings: 31.
- Informational diagnostics: 519.
- Analyzer exit code: 2 due to warnings.
- WF-01 scoped warnings: 2 previously verified baseline warnings.
- New WF-01 warnings: 0.

Both scoped warnings concern existing unused _place declarations.

The isolated baseline comparison at 04D.2C verified identical
warning and informational diagnostic signatures in the two
existing inbound screens.

The remaining 29 warnings occur outside the STEP 04
implementation files. A full historical diagnostic comparison
for all unrelated modules was not performed.

Seven new test informational diagnostics concern relative
library imports. They were accepted under the existing test
import convention.

Two new widget Material import informational diagnostics
were also accepted without changing dependencies.

### Windows Debug Build

- Result: PASS.
- Build duration: 45.9 seconds.
- Executable: crab_farm_monitor_desktop.exe.
- Architecture: Windows x64.
- Executable size: 1336320 bytes.
- Generated source semantic changes: 0.
- Generated source raw-byte changes: 0.
- Additional generated worktree entries: 0.

Build executable SHA256:

```text
19B81EDBEE41B94E273D4B96876D0EDCE10C677AE75D4826A7292E3DDCD58134
```

The verification build used an inert environment. It was not
used as evidence of live Backend connectivity.

The original local environment configuration was restored.

## 11. Manual Happy Path Verification

Verification results were supplied by the project operator.

| ID | Scenario | Result |
|---|---|---|
| HP-04-01 | Manager Login and Area | PASS |
| HP-04-02 | Pending Lot | PASS |
| HP-04-03 | Detail Panel | PASS |
| HP-04-04 | Full Detail Page | PASS |
| HP-04-05 | Inspection Dialog | PASS |
| HP-04-06 | Actual Live Preview | PASS |
| HP-04-07 | Evidence Selection | PASS |
| HP-04-08 | Good Inspection | PASS |
| HP-04-09 | Accepted Report | PASS |
| HP-04-10 | Bad Inspection | PASS |
| HP-04-11 | Dual-cache Synchronization | PASS |
| HP-04-12 | Read-only Persistence | PASS |

- Passed: 12/12.
- Failed: 0.
- Pending: 0.
- Additional operator notes: none supplied.

These results represent operator-reported manual acceptance.
No independent runtime recording, network trace or Backend
deployment identity was supplied for this documentation.

## 12. Known Limitations and Deferred Work

The current acceptance scope is Happy Path First.

The five automated tests primarily cover model, API and
inbound execution service behavior.

Dedicated widget-level tests for evidence rendering,
navigation lifecycle and dual-cache synchronization were
not added.

Dual-cache synchronization is not an atomic client-side
transaction. One cache may refresh before the other.

Synchronization is currently coordinated by the shared UI
section. Navigation or widget unmount during asynchronous
execution may interrupt subsequent UI-driven synchronization.

The synchronization warning is widget-local and is not
guaranteed to persist across every navigation lifecycle.

Comprehensive overlapping refresh, interrupted execution
and uncertain-outcome recovery scenarios remain candidates
for later error-handling hardening.

The service conservatively blocks repeated mutation after
an uncertain outcome until reconciliation or session reset.

No full application automated regression suite, production
deployment or independent live database verification was
performed for this Frontend checkpoint.

No claim of comprehensive concurrency or error-case
coverage is made.

## 13. Implementation Inventory

### New files

1. crabsensedesktop/lib/models/crab_lot_inspection_models.dart
2. crabsensedesktop/lib/utils/crab_lot_inspection_validator.dart
3. crabsensedesktop/lib/widgets/lot/crab_lot_direct_inspection_dialog.dart
4. crabsensedesktop/lib/widgets/lot/crab_lot_inspection_section.dart
5. crabsensedesktop/test/wf01_manager_direct_inspection_test.dart
6. docs/workflows/WF-01/FE-STEP-04-Manager-Direct-Inspection.md

### Modified files

1. crabsensedesktop/lib/services/cloud_api_client.dart
2. crabsensedesktop/lib/services/production_cloud_api.dart
3. crabsensedesktop/lib/services/crab_lot_inbound_service.dart
4. crabsensedesktop/lib/screens/lot/crab_lot_inbound_page.dart
5. crabsensedesktop/lib/screens/lot/crab_lot_inbound_detail_page.dart
6. crabsensedesktop/lib/widgets/lot/crab_lot_inbound_detail_panel.dart

Total approved changeset: 12 files.

Production implementation: 10 files.
Critical automated test implementation: 1 file.
Workflow documentation: 1 file.

## 14. Protected Components

The implementation preserves:

- Existing CrabService implementation.
- Existing production models.
- Existing authentication and workflow status contracts.
- MainShell service construction.
- Existing STEP 03 lot creation dialog.
- Existing targeted regression test files.
- Desktop pubspec.yaml and pubspec.lock.
- Mobile source.
- Admin Web source.
- Backend source and database migrations.

Generated files, environment files and build outputs must
not be included in the feature commit.

## 15. Verification Evidence

The following report fingerprints identify the supplied
verification artifacts.

### Critical test contract report

- Lines: 4351.
- Bytes: 162647.
- SHA256:

```text
FE3F1B4D25F8671153EA0279402007707F269747A3A86439B9BFC51CF9F21BA5
```

### Full analyzer and Windows build verification summary

- Report: verification-summary.txt.
- SHA256:

```text
8E719E1513B1EB4BC66277EAD704A0BE6FD2A6A9234D4285FA51C8359E1E0B39
```

The local verification reports are not part of the
approved feature commit.

## 16. Final Acceptance

The Manager Direct Inspection implementation has passed:

- Five critical automated tests.
- Nine existing targeted regression tests.
- Full Desktop analysis with zero errors.
- Windows Debug Build.
- Twelve operator-reported manual Happy Path checks.

The implementation is accepted within the approved
Happy Path First scope.

Final changeset review, commit, remote synchronization,
feature push and pull request merge remain pending.

The next WF-01 Frontend workflow is FE-STEP 05 -
Staff Inspection Assignment and Execution.

STEP 05 must begin from its own read-only contract and
repository audit after STEP 04 merge verification.

## 17. Accepted Implementation Fingerprints

The following SHA256 values identify the accepted
implementation and test source at documentation preparation.

~~~text
crabsensedesktop/lib/models/crab_lot_inspection_models.dart
SHA256: BDB497B93BB8AE7B4EB12FFCA484F05B4D86FF69A0BE005E16CF4251ACABE983

crabsensedesktop/lib/utils/crab_lot_inspection_validator.dart
SHA256: 2D985C35BB080E4F1969779DD104CB3BF5C4B7387B776D0DFB7C7F14EB6C0D6D

crabsensedesktop/lib/services/cloud_api_client.dart
SHA256: 4822C6355F678F126971ED15AB70A89FF9F22DCF64EB1C38821D22E6B599A5C5

crabsensedesktop/lib/services/production_cloud_api.dart
SHA256: 6943C59CC4AEC1755B76FE4AFC1EFF8033D2054363C69FC1C40A8A82383F51A0

crabsensedesktop/lib/services/crab_lot_inbound_service.dart
SHA256: 6A798A18C476D5283A1BC4CEC0F2DEC21B00BF74F90F59606A53530B57E3CF0B

crabsensedesktop/lib/widgets/lot/crab_lot_direct_inspection_dialog.dart
SHA256: 3B913810EFCD66D2E9736B51F6EB1D0372E5F96517A40AAF785DF54BA1891D86

crabsensedesktop/lib/widgets/lot/crab_lot_inbound_detail_panel.dart
SHA256: E2E726779B29E0813C5A571B0E2A9686B8911F6BF9AEF49E76D1F86BE4757814

crabsensedesktop/lib/widgets/lot/crab_lot_inspection_section.dart
SHA256: ADBF1EE2D4EAFABB5DC2CA2547E736BBA112FDF5CF8E70F83C0202DBE1DD4D75

crabsensedesktop/lib/screens/lot/crab_lot_inbound_page.dart
SHA256: 1C67BF9FC2FC029E54D3415831B6D192430AD1D8229CA624087CEB56BCF8FFAA

crabsensedesktop/lib/screens/lot/crab_lot_inbound_detail_page.dart
SHA256: 64149D38C57D2D8DB46D1C99CD1C839C7E4AE246F8726F34B97E37DB38FDC380

crabsensedesktop/test/wf01_manager_direct_inspection_test.dart
SHA256: F5CBC841FE4541F50AF9A4A1E47DA2BD66C5AA3D2508CE3F3415411DD560D48B

~~~

## 18. Post-Verification Dependency Drift and Recovery

### Detection

The documentation preflight identified four unexpected
working tree entries after the operator-reported manual
Happy Path verification.

The dependency and generated source audit identified
three content-changing files and one non-semantic entry.

The exact command responsible for the dependency drift
was not independently established.

### Reviewed dependency differences

| Dependency | Repository baseline | Local resolved version |
|---|---|---|
| clock | 1.1.2 | 1.1.3 |
| matcher | 0.12.19 | 0.12.20 |
| meta | 1.18.0 | 1.19.0 |
| stack_trace | 1.12.1 | 1.12.2 |
| test_api | 0.7.11 | 0.7.14 |
| vector_math | 2.2.0 | 2.4.4 |
| listen | Absent | Present |

The modified lockfile also contained a changed minimum
Dart SDK constraint.

Generated Windows plugin files contained registration
ordering changes. No plugin membership changes were
identified in the reviewed diff.

### Targeted repository recovery

The following four files were backed up and restored
to the accepted repository baseline:

- crabsensedesktop/pubspec.lock
- crabsensedesktop/windows/flutter/generated_plugin_registrant.cc
- crabsensedesktop/windows/flutter/generated_plugin_registrant.h
- crabsensedesktop/windows/flutter/generated_plugins.cmake

Recovery verification:

- Reviewed recovery inputs: 4/4 passed.
- Recovery backups: 4/4 verified.
- Restored normalized blobs: 4/4 passed.
- Restored index blobs: 4/4 passed.
- Accepted implementation fingerprints: 11/11 preserved.
- Protected repository fingerprints: 6/6 passed.
- Approved implementation changeset before documentation: 11 files.
- Unexpected repository changes after recovery: none.

No dependency upgrades or generated plugin changes are
included in the approved STEP 04 feature changeset.

### Remaining local dependency environment limitation

Restoring the tracked lockfile did not reconcile the
local package configuration.

The subsequent read-only package configuration audit
identified seven dependency mismatches relative to
the restored repository lockfile.

No unknown versions were reported for the audited packages.

The local dependency environment remains unreconciled.
No dependency resolution or SDK modification was performed.

The seven-package audit does not constitute a complete
dependency graph comparison.

### Verification evidence qualification

The previously recorded automated tests and Windows Debug
Build remain valid evidence of their respective historical
executions.

The operator-reported 12/12 manual Happy Path results are
retained.

However, equivalence between the manual verification
dependency environment and the restored repository
lockfile was not established.

No post-recovery automated test rerun, application build
or manual runtime verification was performed.

Before subsequent build or runtime verification, the
development toolchain and resolved dependency graph
must be reviewed and reconciled with the intended
repository dependency baseline.

This limitation does not alter the accepted source
fingerprints, but must not be interpreted as proof of
complete runtime dependency reproducibility.
