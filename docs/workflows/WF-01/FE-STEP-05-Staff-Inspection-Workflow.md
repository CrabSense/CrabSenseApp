# WF-01 FE-STEP 05 - Staff Inspection Workflow

## 1. Scope and acceptance

CrabSenseApp; branch `feat/staff-inspection-workflow-ui`.
Baseline: `50c470e4021a4efa1d56a3c9da2840311836fa66`.
Happy Path implementation accepted; integration pending. Desktop is the
Manager client and Mobile is the Staff client. Backend remains authoritative.
No Backend or database changes are part of this step.

## 2. Workflow and transitions

| Operation | Assignment | Report | Lot |
|---|---|---|---|
| Create lot | None | None | Pending |
| Manager assigns Staff | Assigned | None | Pending |
| Staff submits Good or Bad | Assigned | Submitted | Pending |
| Responsible Manager accepts Good | Completed | Accepted | Allocating |
| Responsible Manager accepts Bad | Completed | Accepted | Cancelled |

Accepting a Bad report accepts the report, not the quality of the crabs.
Inspection does not set StockedAt, ClosedAt or registered quantity locally.
Existing Direct Inspection remains available for eligible unassigned lots.

## 3. Business rules

- Manager assignment requires full lot-area scope, a Pending open unstocked
  unregistered lot and authoritatively verified empty inspection state.
- Retrieve candidates across all associated areas; deduplicate identities;
  revalidate the chosen Staff before assignment. Backend decides eligibility.
- Assignment notes are optional, maximum 1000 characters. Existing assignment
  blocks a second initial assignment and Direct Inspection.
- Only assigned Staff may submit the initial report. Tasks and details must
  match Staff identity. Declared quantities are read-only.
- Actual quantity is a positive integer; DOA is between zero and actual
  quantity; live quantity is derived by subtraction. Good requires positive
  live quantity and no rejection reason. Bad may have zero or positive live
  quantity. Optional condition notes and rejection reason: maximum 2000.
- Initial submission binds expected assignment version; evidenceUrls is empty;
  previousReportId is omitted. Submitted reports are read-only.
- Responsible Manager with full scope accepts only the latest Submitted
  StaffInspection report for an Assigned assignment and eligible Pending lot.
  Revalidate identities and versions before POST. Review notes optional,
  maximum 2000. Manager cannot edit inspection measurements.

## 4. Backend API contracts

| Method | Path | Actor in this step |
|---|---|---|
| GET | /api/crab-lots/{lotId}/inspections | Manager or Staff |
| GET | /api/crab-lots/inspection-tasks | Staff |
| GET | /api/harvest-assignments/staff?farmingAreaId={areaId} | Manager |
| POST | /api/crab-lots/{lotId}/inspections/assign | Manager |
| POST | /api/crab-lots/{lotId}/inspections/reports | Assigned Staff |
| POST | /api/crab-lots/{lotId}/inspections/reports/{reportId}/review | Responsible Manager |
| POST | /api/crab-lots/{lotId}/inspections/direct | Manager (existing) |

Assignment example:

```json
{"staffUserId":"<staff-guid>","notes":"Optional notes"}
```

Initial Good report example:

```json
{"actualQuantity":98,"actualDeadOnArrival":3,"result":"Good","expectedAssignmentVersion":0,"conditionNotes":"Optional notes","evidenceUrls":[]}
```

Actual live quantity is derived, not sent. For Bad, optional rejectionReason
follows validation. Versions above are illustrative; use current server versions.

Manager acceptance example:

```json
{"action":"Accept","expectedReportVersion":0,"reviewNotes":"Optional notes"}
```

Do not send client-selected actor, reviewer, timestamps, status or revision.

## 5. Desktop implementation

Existing inspection section integrates typed assignment/review dialogs,
validation, candidate lookup and read-only Staff report display. Dialogs return
requests; inbound service owns execution. Shared operation lock, scoped
preflight and strict response checks protect mutations. Confirmed acceptance
is retained independently of refresh success. The public refresh sequence
refreshes the inbound lot, inspection details and production lot cache using
Backend GET responses. Failed refresh does not repeat the POST.

## 6. Mobile implementation

Scheduled Tasks includes a Staff inspection task section and detail screen.
Repository parses canonical task/report responses and uses existing ApiClient.
Provider binds session identity, prevents duplicates and rejects obsolete
session responses. Initial report form validates actual quantities and result;
confirmed reports are read-only. Mutation uses pinned authorization, disables
redirects and automatic mutation retry, and retains confirmation across refresh.

## 7. Automated verification (historical accepted runs)

| Critical test | Result |
|---|---|
| CT-01 Desktop candidate lookup and assignment | PASS |
| CT-02 Desktop Good/Bad acceptance and service cache refresh | PASS |
| CT-03 Mobile strict task/detail parsing | PASS |
| CT-04 Mobile validation, exact payload and pinned authorization | PASS |
| CT-05 Mobile duplicate and obsolete session isolation | PASS |

| Platform | Analyzed files | Errors | Warnings | Infos | Regression |
|---|---:|---:|---:|---:|---:|
| Desktop | 8 | 0 | 0 | 6 | 26/26 PASS |
| Mobile | 9 | 0 | 0 | 56 | 52/52 PASS |
| Total | 17 | 0 | 0 | 62 | 78/78 PASS |

Regression includes all five new critical tests. Test budget exhausted.
Mocked transport tests do not establish live Backend authorization. CT-02
exercises public cache refresh methods, not the private widget method.

## 8. Release builds (historical accepted runs)

| Platform | Flutter | Dart | Result |
|---|---|---|---|
| Windows x64 Release | 3.44.9 | 3.12.2 | Exit 0, PASS |
| Android Release APK | 3.47.9 | 3.13.7 | Exit 0, PASS |

Historical output: Desktop EXE 145920 bytes; Android APK 94713841 bytes.
The EXE alone is not a deployment bundle. Artifacts are not committed.
Historical fingerprints and current artifact comparison follow below. A current
artifact mismatch does not invalidate the recorded historical run or prove a new
build; it means the current file is not verified as that historical artifact.

## 9. Manual Happy Path acceptance

User-reported acceptance, 2026-12-07. Initial 79 PASS, zero FAIL, one pending.
User explicitly confirmed TC-52 PASS: declared-versus-actual quantity comparison
was correct. Final 80/80 PASS, zero FAIL, zero pending.

| Phase | Checkpoints | Result |
|---|---|---|
| HP-01 Account readiness | TC-01 to TC-03 | 3/3 PASS |
| HP-02 Lot creation | TC-04 to TC-07 | 4/4 PASS |
| HP-03 Staff assignment | TC-08 to TC-18 | 11/11 PASS |
| HP-04 Task retrieval | TC-19 to TC-25 | 7/7 PASS |
| HP-05 Good submission | TC-26 to TC-35 | 10/10 PASS |
| HP-06 Bad submission | TC-36 to TC-43 | 8/8 PASS |
| HP-07 Manager report retrieval | TC-44 to TC-50 | 7/7 PASS |
| HP-08 Accept Good | TC-51 to TC-62 | 12/12 PASS |
| HP-09 Accept Bad | TC-63 to TC-72 | 10/10 PASS |
| HP-10 Synchronization and persistence | TC-73 to TC-80 | 8/8 PASS |

Both workflows reached correct states. Declared data remained unchanged;
registration remained zero; stocking time remained unset. Direct Inspection
remained operational. Cancelled lot visibility and refresh passed TC-70,
TC-71 and TC-74: F4-R01 verified in the tested environment only.
Manual results are user-confirmed, not independently observed by this script.

## 10. Environment recovery

After manual QA, audit found both package configurations pointed to global
Flutter at C:/flutter/flutter (Dart generator 3.14.0; 100 and 246 entries).
This indicates environment drift; the exact SDK of every manual operation was
not independently established. Manual QA is not a pinned-SDK rerun.

Recovery restored both baseline lockfiles using offline enforced lockfile
resolution with the pinned SDKs. Desktop: Dart 3.12.2, 99 entries; Mobile:
Dart 3.13.7, 245 entries. Ten generated files were restored to baseline after
reviewing three plugin ordering differences (Mobile macOS/Windows). Original
12 backups and later 10 generated backups were preserved. Final recovery
reported 17/17 accepted implementation files preserved and zero unexpected files.
No tests or builds were rerun during recovery. Use absolute per-app SDK paths
and --no-pub for future runs; do not use global Flutter.

## 11. Deferred findings and verification boundaries

| ID | Finding | Disposition |
|---|---|---|
| F4-R01 | Cancelled lot visibility | Verified in tested Happy Path environment |
| F4-R02 | Desktop busy flags after session changes | Deferred FIX |
| F4-R03 | Accepted report renderer fallback | Deferred FIX |
| ENV-01 | Missing baseline assets/icons directory | Open, non-blocking in historical build |
| ENV-02 | Kotlin Gradle Plugin migration warnings | Dependency maintenance |
| ENV-03 | Java 8 target/source and deprecated APIs | Dependency maintenance |
| QA-01 | Analyzer informational diagnostics | Accepted for current scope |
| QA-02 | Provider subscription lint | Review disposal in FIX phase |

Android SDK Build-Tools 36, Platform 36 and CMake 3.22.1 were installed during
historical build. No dependency upgrade is included in feature source.
Reassignment, RequestChanges, corrected revisions, evidence upload, extended
error recovery and realtime synchronization remain outside Happy Path scope.
No comprehensive security, lifecycle, deployment, signing or all-platform
verification is claimed. Recovery is not a new build or regression run.

## 12. Evidence fingerprints

Local reports remain outside the feature commit.

| Report | SHA256 |
|---|---|
| 05G.2-Desktop-Critical-Tests-20261207-004747-631.txt | 332E72007CB0474EBB1F5BB0E2DE57D259FDC8C2344B3666EF361FA504AC0A7E |
| 05G.3-Mobile-Critical-Tests-20261207-005737-923.txt | 12FC1158AD5EEE8426EE9DC485850132A687DF9DADB5D6C03D78E2EC05BB24E6 |
| 05G.4-20261207-011907-652/00-Final-Summary.txt | E020598581C02755C99F79AFB0EA073A87FC050FFAF50F4F98372AD913EA2562 |
| 05G.5-20261207-012537-534/00-Final-Summary.txt | D4F5FCD09755475C77963E118E072F106E8DF5F4F19889E5245860BDE14BC824 |
| 05H.1-FIX.1B.2-Final-Recovery-20261207-025205-254.txt | FA7EF5EA10146F8254A216DA472B42CCF795BC8F2D88FB18FD98001174DA3880 |

### Historical artifacts

| Path | Historical SHA256 | Current comparison |
|---|---|---|
| crabsensedesktop/build/windows/x64/runner/Release/crab_farm_monitor_desktop.exe | 98C14934B51BEE99BA55FE6622C4517D71357C40CA0B0A4F72C0B041D584D448 | MATCH |
| crabsensemobile/build/app/outputs/flutter-apk/app-release.apk | 613B3ED1B4549880C32763C99C1E4D7AE7C1B4D5DFED28B2073FBA4B9F0BB6B6 | MATCH |

## 13. Approved file inventory

| File | Verified Git blob |
|---|---|
| crabsensedesktop/lib/models/crab_lot_inspection_models.dart | 731b872c20befb9099196989c6a77ec94acb8376 |
| crabsensedesktop/lib/utils/crab_lot_inspection_validator.dart | eda8e5502fbf607bbb60042e61973697a566b9eb |
| crabsensedesktop/lib/services/production_cloud_api.dart | c10bbf39455ff3f9b7375bdb6f216479fcabf5f3 |
| crabsensedesktop/lib/services/crab_lot_inbound_service.dart | 18cb6f17783eed70b773115b73ae77a59e9ec11c |
| crabsensedesktop/lib/widgets/lot/crab_lot_staff_assignment_dialog.dart | 59b9c8e17dbfa4fcd772a0b41dc6a9bef7798614 |
| crabsensedesktop/lib/widgets/lot/crab_lot_staff_review_dialog.dart | 67896802c2873b7830d7d5e96aff5fa3f24085c1 |
| crabsensedesktop/lib/widgets/lot/crab_lot_inspection_section.dart | 9b1e0ea03d2ee3b0ac00db14fe3094f24a54d004 |
| crabsensedesktop/test/wf01_staff_inspection_test.dart | 8d693ac9eece3670c99e62b31e4d1df620627217 |
| crabsensemobile/lib/core/constants/api_constants.dart | 8077df05893d929d43fe31d64e6f252f28c5d50b |
| crabsensemobile/lib/features/crab_lot_inspection/domain/models/crab_lot_inspection_models.dart | af878071ab32fe5a6d7b0045d64ec44d0e4eaf9a |
| crabsensemobile/lib/features/crab_lot_inspection/domain/validators/crab_lot_inspection_validator.dart | e896eda3f1550511d359e3258db6d3d9cddb1a09 |
| crabsensemobile/lib/features/crab_lot_inspection/data/crab_lot_inspection_repository.dart | 0fb328685355da3a34028a18f5a51947ea480cdc |
| crabsensemobile/lib/features/crab_lot_inspection/presentation/providers/crab_lot_inspection_provider.dart | 53ccc23503992cabcd8f3575438fc59c82db287d |
| crabsensemobile/lib/features/crab_lot_inspection/presentation/widgets/crab_lot_inspection_tasks_section.dart | 5a0df98c728277721dfd1c7781f2eee764d2cdfc |
| crabsensemobile/lib/features/crab_lot_inspection/presentation/screens/crab_lot_inspection_detail_screen.dart | 268141a435727be7caf3cefee271af319190e969 |
| crabsensemobile/lib/features/scheduled_tasks/presentation/scheduled_tasks_screen.dart | 70177f71bc9914af9a84828bc8382083cb4f29d0 |
| crabsensemobile/test/features/crab_lot_inspection/wf01_staff_inspection_test.dart | 28e654f4b12a26b64f1d119bcc25aa33c4255326 |
| docs/workflows/WF-01/FE-STEP-05-Staff-Inspection-Workflow.md | Documentation |

Total approved files: 18.

## 14. Integration checklist

- [x] Happy Path implementation, automated verification and historical release builds.
- [x] User-confirmed manual Happy Path: 80/80 PASS.
- [x] Repository and pinned SDK recovery.
- [x] Deferred findings documented.
- [ ] Explicit staging and commit.
- [ ] Remote synchronization and feature push.
- [ ] Pull request and merge confirmation.

## 15. CI hotfix - Web integer compatibility

The original verification covered Windows and Android, but omitted Desktop
Web Preview. PR #135 exposed dart2js compilation failures from Int64.MaxValue
literals in three Staff review guards. The dependency availability and PWA
warnings were not the compilation blocker.

Four Desktop files were patched. Review input must be nonnegative and strictly
below 9007199254740991 (JavaScript maximum safe integer), leaving room for the
accepted report version increment. Validator, service and dialog use the shared
validator constant; the API part uses the identical numeric bound. Backend
Int64 DTOs, JSON contract, database, UI and CI workflows are unchanged.
This is a targeted review-input safeguard, not a comprehensive audit of every
Int64 response or all concurrency fields.

| Post-hotfix verification | Result |
|---|---|
| Targeted analyzer (4 files) | No issues, exit 0 |
| Existing CT-01 and CT-02 | 2/2 PASS |
| Native validator boundary assertions | 5/5 PASS |
| Web Debug, preview=true | PASS, 73.71 s |
| Web Release, preview=true | PASS, 58.55 s |

Boundary cases: -1 rejected, 0 accepted, 1 accepted, 9007199254740990
accepted, 9007199254740991 rejected. Assertions were temporary and external
to the repository. No new permanent tests or dependencies were added.

Pinned Desktop Flutter 3.44.9, Dart 3.12.2. Historical debug JavaScript output:
21710046 bytes, SHA256 97E7C20601E75D99ADB3C9FF9B25426CF2CCBBA411140AF435F6B2307133A041.
Release JavaScript output: 5979858 bytes, SHA256
F3F74049820B0F9F050F018CA7F86C1517C89DD9E014A6A5265E5206A6C80576.
Release overwrote the debug output. CupertinoIcons font warning was nonfatal;
icon rendering was not independently verified. No native release or manual QA
rerun was performed after this hotfix. Earlier evidence remains historical.

Verification report: 05H.3-FIX.1C-20261207-032820-848/00-Final-Summary.txt
SHA256: BA52709A6A728AAA9480FF19463E70B5ADAEF23F14A905E63039D006628CD29E.
Original inventory in section 13 describes the pre-hotfix accepted commit;
the four updated blobs below supersede the corresponding entries for this fix.
Get-Wf05RemoteRef CI and merge acceptance remain pending.

| Updated file | Verified Git blob |
|---|---|
| crabsensedesktop/lib/services/crab_lot_inbound_service.dart | 810413a5607b4554c9873ecc58954f446708778d |
| crabsensedesktop/lib/services/production_cloud_api.dart | bac08516bd3128ae43c7dc90993e27aeca21ec5c |
| crabsensedesktop/lib/utils/crab_lot_inspection_validator.dart | be3a62be49ef1f3d26a21a9369bb231ba45b4ce6 |
| crabsensedesktop/lib/widgets/lot/crab_lot_staff_review_dialog.dart | c7269803e33f46a00039fa48f67a374314a732ce |
