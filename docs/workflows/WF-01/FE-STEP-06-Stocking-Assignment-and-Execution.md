# WF-01 FE-STEP 06 — Stocking Assignment and Execution

## Scope and baseline

- Feature branch: `feat/stocking-assignment-execution-ui`.
- App implementation baseline: `59d3f0210b5f1d2866b95691e899c46aa9ed9800`.
- Backend reference baseline: `79e875fa91895fc6d05afbf99e7aed3d7c5736f4`.
- Happy Path first; Backend, database, migrations and dependencies unchanged.
- Manager uses Desktop; assigned Staff uses Mobile. No Admin Web changes.

## Business workflow

1. A Manager responsible for a completed, accepted Good inspection can assign stocking for an open Allocating lot with no prior assignment, no stocking timestamp and zero registered crabs.
2. Whole-lot scope is required. Select one execution area belonging to the lot, then an eligible Staff member for that area. Staff need not be the inspector. Backend is authoritative for current membership and ownership.
3. The stocking target is actual received quantity minus actual dead-on-arrival quantity. Capacity is validated by the server; assignment does not reserve boxes.
4. Assign Stocking creates an Assigned assignment and leaves the lot Allocating. StartedAt and StockedAt remain null; no crab registration occurs.
5. The assigned Staff sees the task and authoritative details on Mobile and confirms Start Stocking. Backend transitions the assignment to InProgress, keeps the lot Allocating and sets StartedAt and StockedAt to the same server timestamp.
6. Desktop and Mobile expose status, progress and timestamps through authorized reads. Crab registration and box allocation belong to STEP 07.

## API contracts

All routes use the existing authenticated API and server response envelope.

| Method | Route | Actor |
|---|---|---|
| GET | `/api/crab-lots/{id}/stocking` | Authorized Manager or assigned Staff |
| GET | `/api/crab-lots/stocking-tasks` | Manager or Staff, scoped |
| GET | `/api/harvest-assignments/staff?farmingAreaId={id}` | Manager |
| POST | `/api/crab-lots/{id}/stocking/assign` | Responsible Manager |
| POST | `/api/crab-lots/{id}/stocking/start` | Assigned Staff |

Assign request: `staffUserId`, `farmingAreaId`, `expectedLotVersion`, optional `notes` (maximum 1000 UTF-16 units). Start request: `expectedLotVersion`, `expectedAssignmentVersion`. Do not synthesize client timestamps or a capacity reservation. Reassignment is deferred.

## Architecture and implementation

- Dedicated Desktop models, validator and API extension; Stocking Service owned by Inbound Service and updated/disposed with its session.
- Independent Desktop assignment dialog and stocking section; preserve existing inspection and detail UI.
- Area-first lookup, immutable reviewed snapshot, fresh preflight, actor/lot lock and a single mutation invocation. Exact assignment-not-found recognition is corroborated by scoped reads.
- Mobile feature owns models, validator, repository, scoped provider, task list and detail screen; integration with Scheduled Tasks preserves inspection workflow.
- Pinned authentication, request sequencing, identity and version checks, actor/assignment locks, uncertain outcome markers, no automatic mutation retry.
- Refresh authoritative detail and task list after Start; refresh Desktop lot caches and compare status, quantities and timestamps. Canonical GET may reconcile an uncertain assignment or start when persisted state is observed.
- Only authorized read data is displayed; no optimistic lot status or timestamp changes. Concurrency and final permission decisions remain with Backend.

## Verification (06G)

| Check | Result |
|---|---|
| Desktop critical tests | 2/2 PASS |
| Mobile critical tests | 3/3 PASS |
| Desktop targeted regression | 26/26 PASS |
| Mobile targeted regression | 21/21 PASS |
| Total executed automated tests | 52/52 PASS |
| Static analysis (targeted) | PASS; one known Desktop baseline warning |
| Windows Release | PASS |
| Android Release | PASS |
| Desktop Web Release | PASS |
| Mobile Web Release | PASS (JavaScript, not Wasm) |
| Manual Happy Path | 10/10 PASS, user-reported |

Critical cases: eligibility and exact absence/area lookup; Assign payload and duplicate guard; Mobile task/detail identity and envelope; Start payload, versions and server timestamps; duplicate start and obsolete-session isolation.

Manual QA covered Manager accepted inspection, actual-live target, area/staff assignment, unchanged lot lifecycle before start, Staff task visibility, Start confirmation, canonical InProgress and timestamps, Desktop refresh, duplicate prevention, and STEP 07 boundary.

Evidence: `06G-20261207-054419-827/00-Final-Verification.txt` (external local report; not included in repository). SHA256: `B63743EE34E33206EAAC7F0A961585ECE97A279DA52F60479FAF728166ED212E`.

## Deferred findings and limitations

- Existing unused `_place` warning and informational lints retained. No unrelated cleanup.
- Mobile missing `assets/icons/` directory diagnostic occurred in tests/builds despite successful exits; assess asset availability in FIX phase.
- Kotlin Gradle plugin migration warning, Desktop Web CupertinoIcons font warning and Mobile Wasm incompatibility remain. JavaScript Web builds passed; no Wasm support claim.
- Persistent uncertain-outcome recovery across app restart, reassignment, detailed mutation error handling, realtime polling and full edge-case verification are deferred. In-memory markers and server constraints protect current Happy Path; failed or absent reads do not grant mutation permission.
- Staff/area IDs may appear where names are not available. Secondary detail panel not included. Monitoring uses refresh, not live push.
- Targeted regression is not the full test suite; manual QA is user-reported; no deployment verified.

## Approved inventory

| File | SHA256 (working source) |
| --- | --- |
| crabsensedesktop/lib/models/crab_lot_stocking_models.dart | 7F297338104B49555B04D13C8E9ADCEA2D18F86FCBF3BDD58932210EC2D4AB98 |
| crabsensedesktop/lib/utils/crab_lot_stocking_validator.dart | F4C85F98C56A4EB7E9255A7E735D47A954C3E035E123613D0D2041DEAF61D9C6 |
| crabsensedesktop/lib/services/cloud_api_client.dart | A0950AD6EF54D44E5FCAD177F47C3DA6ACEC360DEB5E2B6F8B6D6DB1CC6C27B8 |
| crabsensedesktop/lib/services/production_cloud_api.dart | 7F98652954987DAAD121B18EFA05C5D13A37E6E5D280984745D95C7DB6BB3E66 |
| crabsensemobile/lib/features/crab_lot_stocking/domain/models/crab_lot_stocking_models.dart | 3D45371FD5D7638995D6DFEFD644A3A0BE7A18E73A4BFF7380EB075267E70A77 |
| crabsensemobile/lib/core/constants/api_constants.dart | 5EF29B7DBC0A92848815EDB751B2C783BFAB3EFB816CD4A64E28F401B35D4928 |
| crabsensemobile/lib/features/crab_lot_stocking/domain/validators/crab_lot_stocking_validator.dart | FFAD6A490D7AC3E0A9960C5B07F032B543A0EDA4F87308BE28062E4844018C3B |
| crabsensemobile/lib/features/crab_lot_stocking/data/crab_lot_stocking_repository.dart | 1498970728630B46018470735A426E2A1EE762EED95328CC15E4D1414F733F66 |
| crabsensedesktop/lib/services/crab_lot_stocking_service.dart | A818FF2AEEFA3E45898C0BFE9308BD7EF368054028BEC6B2BD24F63E0DD44450 |
| crabsensedesktop/lib/widgets/lot/crab_lot_stocking_assignment_dialog.dart | 9D16C56058BE688E304656C7793DCCCDA460370179F884CBC054324755F22362 |
| crabsensedesktop/lib/widgets/lot/crab_lot_stocking_section.dart | DBB2F81728E8488EAF046BD22FD19448FFA5ED627AC8726E9FA88107EE0A8678 |
| crabsensedesktop/lib/screens/lot/crab_lot_inbound_detail_page.dart | CFBF08467ABEE0A6CFB72FBEAF09572D571FA424FB596C736111B6F4A6671380 |
| crabsensedesktop/lib/services/crab_lot_inbound_service.dart | 7F993C0BEABC7393F75DF01024F945D9E486FC4A05C2775CBFDEDD075120DB1F |
| crabsensemobile/lib/features/crab_lot_stocking/presentation/providers/crab_lot_stocking_provider.dart | 0E9CF8D1D36712A7CBD34B930FA4B6CF0AE81D0F252E172A8AC98329C5A91369 |
| crabsensemobile/lib/features/crab_lot_stocking/presentation/widgets/crab_lot_stocking_tasks_section.dart | DE7356087BB4A1F9E8E492CAF2259E7963364DDB6A2B702AD44042A15A044E50 |
| crabsensemobile/lib/features/crab_lot_stocking/presentation/screens/crab_lot_stocking_detail_screen.dart | 804BDACA651A170F0DCF0EC576E30CF7496F3345C68377A62C7276E10DA19C9B |
| crabsensemobile/lib/features/scheduled_tasks/presentation/scheduled_tasks_screen.dart | 7ADB48364A81BD14E0738DC25F0451A0F9891141A964DBD63FE9B958B26F97CC |
| crabsensedesktop/test/wf01_stocking_assignment_test.dart | 1B7828AEB28410F063A92911A8DD7FA0BB572FD3D88BB783B9DC141707DE95DE |
| crabsensemobile/test/features/crab_lot_stocking/wf01_stocking_execution_test.dart | 3F3853BED9B3B2BBBC6763B6E3765156E08BDBFC6FA97F5D9F041AEF4FF65396 |

19 accepted source/test files plus this document = 20 files. Commit, push and PR merge require separate confirmation.
