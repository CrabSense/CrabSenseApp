# WF-01 FE-STEP 02 - Domain Rules and Workflow Foundation

## 1. Acceptance Status

- Workflow: WF-01 Crab Lot Inbound and Stocking.
- Repository: CrabSenseApp.
- Feature branch: feat/domain-workflow-foundation-ui.
- Implementation strategy: Happy Path First.
- Verification strategy: Fast Implementation Mode.
- Acceptance: CONDITIONAL.
- Implementation and available Desktop happy paths accepted.
- Android native build and remaining runtime scenarios deferred.
- Commit, push and merge are separate release actions.

## 2. Repository Baselines

| Repository | Baseline commit |
| --- | --- |
| CrabSenseApp | 36a6a85f67024ab9d69c5a0ca623838808bc279b |
| CrabSenseBE | 6d90399cfe33268b0fae0396127a8251e8721baf |
| CrabSenseFE | fcd54675a2a471ec7ea982ebcf35bfa158a06895 |

Backend and Web repositories remained read-only during implementation.
Existing Desktop and Mobile designs were preserved.

## 3. Implementation Scope

### 3.1 Canonical Workflow Status

The five canonical persisted states are:

- Pending
- Allocating
- PendingApproval
- Completed
- Cancelled

Supported legacy aliases are normalized for compatibility.

Inspecting remains a temporary Desktop compatibility enum value,
not a canonical persisted state.

Unknown is a UI-only fallback for unsupported or unavailable state.

Workflow status is not derived from crab quantities or allocation
percentage. A fully allocated lot is not automatically Completed.

### 3.2 Workflow Transitions

Backend remains the authoritative workflow state machine.

| Current state | Next state | Business operation |
| --- | --- | --- |
| Pending | Allocating | Accepted good inspection |
| Pending | Cancelled | Accepted bad inspection |
| Allocating | PendingApproval | Valid stocking summary submission |
| PendingApproval | Allocating | Correction request |
| PendingApproval | Completed | Stocking summary approval |

Dedicated operation UIs are implemented in subsequent FE steps.

Generic lot updates do not perform these transitions.

### 3.3 Desktop DTO Foundation

FarmingBatchRecord maps server workflow and lifecycle fields.

- rawWorkflowStatus
- registrationTargetQuantity
- registeredQuantity
- remainingQuantity
- stockedAt
- closedAt
- farmingAreaIds
- isPartialScope

An explicit unsupported workflow state resolves to Unknown.

Full-scope legacy responses can fall back to display status when
the canonical workflow field is unavailable.

Partial-scope display status is not authoritative workflow state.

Nullable registration progress is preserved. Legacy quantity-based
display calculations remain for compatibility and require later
registration-specific integration.

### 3.4 Lifecycle Semantics

StockedAt represents the actual stocking start timestamp.

ClosedAt represents the independent lifecycle closure timestamp.

Completed does not imply Closed.

Closed is a lifecycle display condition, not an additional persisted
workflow state.

Lifecycle timestamp parsing preserves time and instant information.
Import and harvest date-only fields retain their existing behavior.

Cancellation time must not be inferred from ImportDate.

When cancellation time is unavailable, the cancellation detail
displays an unavailable marker.

### 3.5 Desktop UI Foundation

Existing components and layout are reused:

- Crab lot status badges.
- Inbound list and status filters.
- CSV status labels.
- Detail page and detail panel.
- Workflow timeline.
- Existing management action visibility.

The status filter exposes canonical workflow states.
Closed lots remain available through the unfiltered list.

Unknown event timestamps are not invented.

Generic cancellation and direct placement entry points are disabled.

### 3.6 Desktop Management Eligibility

Manager management eligibility requires:

- Farm Manager role.
- A selected farming area.
- Full-scope lot response.
- Selected area membership in the lot.
- Manager access to every linked farming area.

Metadata editing and generic photo uploads require an open,
fully manageable lot.

Frontend closure eligibility requires a known workflow state,
StockedAt and an open, fully manageable lot.

Cancelled and PendingApproval are excluded from closure candidates.

Legacy closure compatibility is retained. Backend performs the
canonical assignment, summary and reservation validations.

Deletion eligibility requires known workflow state, full management
scope, an open lot and an authoritative zero registered count.

Zero registered count alone does not prove deletion authorization.
Backend validates inspection assignments and other references.

### 3.7 Generic Mutation Protection

The generic updateCrabLot API method rejects explicit status
parameters before sending an HTTP request.

The old parameter remains for source compatibility.

Generic cancellation cannot mutate lot state.

StockedAt and workflow transitions belong to dedicated WF-01
operations.

Backend remains responsible for protected metadata fields.

### 3.8 Mobile Registration Policy

The registration selector validates linked farming area, lifecycle,
workflow display state and available registration capacity.

Completed, Cancelled, PendingApproval and unknown full-scope
workflow states are excluded.

Authoritative remainingQuantity takes precedence over legacy counts.

Explicit null or malformed remaining quantity is not treated as
available capacity.

Partial-scope responses do not infer global remaining capacity
from redacted quantities.

Legacy quantity-based eligibility is retained only where the
authoritative progress fields are absent.

This selector is not a substitute for assigned-staff stocking
authorization. Dedicated registration integration belongs to FE-STEP 07.

## 4. Verification Evidence

### 4.1 Dependencies and Static Analysis

Locked dependency resolution succeeded for Desktop and Mobile.

| Platform | Errors | Warnings | Infos |
| --- | ---: | ---: | ---: |
| Desktop | 0 | 31 | 497 |
| Mobile | 0 | 75 | 5713 |

Noncritical lint cleanup was excluded from the implementation scope.

The recovered Mobile analysis report confirms zero errors.
Its original process exit code was not recovered.

### 4.2 Critical Functional Tests

| Test group | Result |
| --- | --- |
| Desktop canonical status normalization | PASS |
| Desktop quantity-independent workflow state | PASS |
| Desktop DTO and lifecycle mapping | PASS |
| Desktop eligibility and mutation protection | PASS |
| Mobile linked-lot and capacity policy | PASS |
| Mobile partial-scope policy | PASS |
| Mobile authoritative progress policy | PASS |

Total critical test evidence: 7/7 PASS.

Desktop test execution exit code: 0.

Mobile recovered test output: 3/3 PASS.
Original Mobile test exit code was not recovered.

Five new test cases were added in total:
four Desktop cases and one Mobile case.

Two existing Mobile test cases were extended.

Desktop tests used MockClient and test environment configuration.

No complete regression-suite result is claimed.

### 4.3 Platform Builds

Flutter SDK: 3.50.0.
Dart SDK: 3.14.0.

Windows debug build succeeded with exit code 0.
A fresh Windows executable was verified.

That build preceded the final single-line cancellation timestamp fix.
The correction subsequently passed isolated Dart syntax validation
and source integrity verification.

Desktop UI was subsequently observed and manually checked by the user.
A separate post-correction build log was not retained in this evidence.

Android debug build remains blocked by native toolchain compatibility.

| Component | Repository version | Flutter minimum in build log |
| --- | --- | --- |
| Gradle | 9.1.0 | 9.3.1 |
| Android Gradle Plugin | 9.0.1 | 9.1.1 |

Temporary Gradle 9.3.1 runtime verification succeeded.
Android build then failed at Android Gradle Plugin validation.

The original Gradle wrapper was restored byte-for-byte.
AGP and Kotlin configuration were not permanently changed.

The tracked Gradle diagnostic report was recovered.
No Android APK was produced.

Permanent Android toolchain alignment is deferred to a separate
infrastructure change.

### 4.4 Desktop Manual Happy Paths

The available runtime scenario was an existing Pending lot.

| ID | Scenario | Result |
| --- | --- | --- |
| HP-01 | Crab Lot List | PASS |
| HP-02 | Pending status independent of quantities | PARTIAL |
| HP-03 | Allocating status | DEFERRED |
| HP-04 | PendingApproval status | DEFERRED |
| HP-05 | Completed and Closed distinction | DEFERRED |
| HP-06 | Status Filter | PASS |
| HP-07 | Workflow Timeline | PASS |
| HP-08 | Lifecycle timestamp display | DEFERRED |
| HP-09 | Generic Cancellation | PASS |
| HP-10 | Action Eligibility | PASS |
| HP-11 | Existing UI preservation | PASS |
| HP-12 | Cancellation timestamp | SOURCE FIX PASS / UI DEFERRED |

Manual acceptance summary:

- PASS: 6.
- PARTIAL: 1.
- DEFERRED: 5.
- FAIL reported: 0.

Deferred scenarios are not counted as successful manual tests.

HP-02 quantity independence is covered by automated tests,
but the observed Pending lot did not exercise every quantity scenario.

HP-10 verifies preliminary action visibility, not successful mutation
or final server-side authorization.

Mobile Android UI has not been accepted at runtime.

## 5. Source Integrity

Final pre-documentation review verified:

- 12/12 accepted source and test fingerprints.
- 11/11 generated files match baseline normalized content.
- Exact authorized content change set: 12 files.
- No unauthorized source changes.
- No staged changes at the verification checkpoint.
- Dependency manifests and lock files preserved.
- Original Android toolchain configuration preserved.
- Local main branches preserved.
- Git diff and new test whitespace checks passed.

Local environment files are excluded from version control.

Generated registrants and diagnostic reports are excluded from the
intended feature commit.

## 6. Known Limitations and Deferred Work

1. Android native build is blocked by Gradle and AGP compatibility.
2. Mobile UI runtime verification is outstanding.
3. Five Desktop manual scenarios remain unverified.
4. One Desktop manual scenario is partially verified.
5. Full regression suites were not executed.
6. Frontend closure and deletion eligibility is preliminary only.
7. Dedicated inspection and stocking context is not yet integrated
   into generic metadata editing.
8. Two unused legacy placement helpers are retained for later review.
9. Desktop legacy quantity display calculations require FE-STEP 07
   integration with authoritative registration progress.
10. Mobile status normalization currently supports the expected
    English API values and aliases; Vietnamese legacy aliases are
    not covered by the Mobile policy.
11. Partial-scope Mobile display status cannot prove the complete
    canonical state of a lot.
12. Local Backend runtime database identity was not independently
    verified. Manual acceptance was limited to UI observation and
    action visibility.
13. Final cancellation timestamp correction has syntax and integrity
    evidence but no separately recorded post-correction full
    analyzer or critical-test run.

## 7. Acceptance Decision

FE-STEP 02 implementation is accepted conditionally for continuation
of the WF-01 Happy Path First development sequence.

This is not full cross-platform production acceptance.

The next feature step is FE-STEP 03 - Crab Lot Creation UI,
after the current feature branch is committed, reviewed and merged.

Remaining runtime cases must be verified when their dedicated
workflow operations become available.

No Backend migration, production deployment or shared database
mutation is part of this acceptance procedure.
