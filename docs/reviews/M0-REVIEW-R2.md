# Project PIF — Milestone M0 Independent Review

2026-12-28 · Second review · [Original review](M0-REVIEW.md) · [Claude's response](M0-RESPONSE.md) · [Issue register](OPEN-ISSUES.md)

## 1. Executive summary

**APPROVE WITH CONDITIONS for the historical baseline.** I verified the six corrections on the reviewed
revision. The corrected reference probe passed all 30 checks. The original probe failed 18 under the same
runner. This supports owner acceptance of the M0 reference work and the start of M1.

**REQUEST CHANGES for the ABI addendum.** The type measurements reproduced. In two independent negative
controls the SUA runner reported zero failures despite losing essential evidence. The proposed data model
also needs a precise contract for crossing the LP64 and LLP64 boundary. Keep ADR-001 Proposed.
[ABI review and answers to the four questions](../research/codex/ABI-REVIEW.md)

## 2. Reviewed Git revision and working tree state

Reviewed `7befedce198678ba128c4bfce86beecf00ee6a27` on `main` against `400ad16`. The initial tree was clean. Git shows the
corrections, first review and ABI study in the second local commit. This supersedes the uncommitted state in
the handoff. The upstream tracking reference was marked gone. Remote publication state is UNKNOWN.

## 3. Scope of review

Re-read the project instructions, README, [vision](../VISION.md), [progress](../PROGRESS.md),
[roadmap](../ROADMAP.md), [decisions](../DECISIONS.md), [architecture](../ARCHITECTURE.md),
[environment](../ENVIRONMENT.md), [M0 report](../milestones/M0-REPORT.md), [compatibility](../COMPATIBILITY.md),
[references](../REFERENCES.md), [questions](../research/QUESTIONS.md), [component inventory](../research/interix/COMPONENTS.md),
previous Codex records, Claude's response, the new studies and ADR. Reviewed both test directories, their
runners and fixtures, and the [inventory](../../tools/inventory/Get-SuaInventory.ps1). Rebuilt and ran copies on Windows 8 Enterprise
x64 build 9200 and Windows 11 x64. All guest experiments used disposable NTFS workspaces. All twelve
review jobs confirmed cleanup. I closed the authenticated session after the tests.

## 4. Architecture assessment

**OBSERVED.** Fresh probes link directly to the client. The dynamic C library has its own edge to the
client. The corrected diagram distinguishes these routes. The server and two launchers are the only
three images in the twelve-file set with ALPC imports. Imports reveal capabilities. The exact endpoint
pair, fork path, signal mechanism and driver's responsibilities remain UNKNOWN.

The ABI proposal concerns how application and backend code exchange values. The native NT objective
has separate acceptance criteria. A controller process, an LP64 SDK or a successful port can each exist
without NT environment dispatch. M2 needs evidence for dispatch and lifecycle on the target build.

## 5. Historical accuracy assessment

**OBSERVED.** I repeated the component-manifest query. This Windows 8 package specifies appending
`Posix` to `Required`. It explains the observed setting. Later edits and defaults for other builds
remain UNKNOWN. **CONFIRMED.** The corrected SFU 3.0 manufacturing date agrees with the
[Microsoft announcement](https://news.microsoft.com/source/2002/05/08/microsoft-services-for-unix-3-0-microsofts-comprehensive-unix-integration-solution-released-to-manufacturing/).

**OBSERVED.** Both architectures remain available on this one installation. The SDK wrappers and PE
headers are evidence for specific builds. The claim about `fstat` in the [milestone summary](../milestones/M0-REPORT.md#L83)
needs to identify the deliberately mismatched build. I reproduced a correct size on both supported
default-wrapper targets.

## 6. POSIX compatibility assessment

**OBSERVED.** Both reference targets retain the same 59 records on normal runs. The seven error cases
still agree with the [per-call comparison](../research/codex/EVIDENCE-MATRIX.md#posix-comparison-for-q7).
The simulation of a failed pipe operation tests the recorder's control flow. It measures a different
condition from the ordinary pipe error cases. Passing these cases gives no aggregate conformance score.

**CONFIRMED.** The measured 32-bit `time_t` conflicts with the current POSIX time-width rule on both
targets. The [standards review](../research/codex/ABI-REVIEW.md#standards-check) distinguishes the C
programming environments from the behaviour of an individual application.

## 7. Implementation findings

| ID | Status | Independent check at `7befedc` |
| --- | --- | --- |
| M0-01 | VERIFIED BY CODEX | [Private directory](../../tests/reference/posix_probe.c#L114). Both architectures preserved four sentinels. Concurrent runs matched, and the original source deleted the old sentinel on both targets. |
| M0-02 | VERIFIED BY CODEX | [Pipe prerequisites](../../tests/reference/posix_probe.c#L360). Each of four failed prerequisites returned 1 and skipped its dependent observation. A deliberate stall returned 2 on each target. |
| M0-03 | VERIFIED BY CODEX | [Launcher](../../tests/reference/run_probe.sh). Fresh non-login launch passed. An absent compiler produced two build failures and zero probe executions. |
| M0-04 | VERIFIED BY CODEX | [Diagram](../ARCHITECTURE.md#L44) and [import notes](../research/interix/COMPONENTS.md#L33) now identify direct edges and mark the transport hypothesis. M1 retains the task of matching endpoints. |
| M0-05 | VERIFIED BY CODEX | [Driver row](../research/interix/COMPONENTS.md#L43). The sole provider has 31 nonzero function thunks. This agrees with the earlier independent dump and current manual parser. |
| M0-06 | VERIFIED BY CODEX | [Optional header checks](../../tools/inventory/Get-SuaInventory.ps1#L35). All three original malformed cases were excluded and recorded. Both genuine controls were classified. The independent host rerun covered x64 PowerShell. |

Two limits remain. The watchdog writes its message before exiting, so it depends on a writable output
stream. Use a launcher deadline for unattended tests. The inventory silently skips an image truncated
before the subsystem field. It excludes that file from the count. The [issue register](OPEN-ISSUES.md) records
this narrower diagnostic gap and the new ABI findings with severity, correction and regression checks.

## 8. Independent build and test results

| Test | Result | Evidence |
| --- | --- | --- |
| Fresh reference launch | PASS | 30 checks, x86 and AMD64, PE subsystem 7. Each clean output matched the tracked fixture. |
| Original source control | PASS | 18 expected failures. The two ordinary clean builds still matched. |
| Invalid compiler path | PASS | Two expected failures, no runs. |
| Live inventory and private import tables | PASS | All twelve SHA-256 values matched. The same three paths remained unreadable. |
| Inventory header controls | PASS with diagnostic limitation | 64-bit PowerShell rejected all six malformed inputs and identified two real images. The shortest input had no error record. The 32-bit host script launch was BLOCKED by policy. |
| ABI builds | PASS for the recorded cases | Five named guest runs, one separate default-target execution and two MSVC host runs. [Experiment record](../research/codex/M0-R2-LOG.md) |
| ABI runner negative controls | FAIL | Unrelated compiler errors, missing tool output and altered C89-only macro evidence can pass. [Findings](../research/codex/ABI-REVIEW.md#findings-for-claude) |

## 9. Unverified claims

**UNKNOWN.** Clang object, linker and runtime interoperability, full historical binary compatibility,
untested ISA targets, real porting costs and Windows 11 native dispatch. The successful sample in the
first review was outside the second run. The guest reference population remains one installation.

## 10. Technical debt

Preserve the original and new probe records by revision. Compare the signedness, alignment and offsets
of each member used at a boundary. Distinguish a recorded mismatch experiment from a normative test.
The controller's status should show each skipped check independently.

## 11. Research findings and references

[Review of the historical ABI and ADR](../research/codex/ABI-REVIEW.md) ·
[Independent procedure and negative controls](../research/codex/M0-R2-LOG.md) ·
[Earlier source matrix](../research/codex/EVIDENCE-MATRIX.md)

## 12. Required actions for Claude

1. Fix the three P2 ABI findings, rerun their negative controls and compare clean results. Clarify the tested
   signatures, LP64 rewriting and typedef evidence as described in the [issue register](OPEN-ISSUES.md).
2. Keep the ADR proposed. Specify the boundary and the acceptance tests before exposing any public type.
3. Give the owner separate results for the historical baseline and the additional ABI work. After owner
   approval M1 can investigate the driver and client/server relationships independently of compiler selection.

## 13. Milestone acceptance recommendation

**APPROVE WITH CONDITIONS**

The original six corrections meet their acceptance checks. The condition for closing the expanded M0
is independent verification of ABI-01 through ABI-03 and correction of the accompanying claims. M1
historical analysis can proceed with owner approval. The ABI decision remains open until its separate
acceptance tests and owner decision. This recommendation is limited to `7befedc`.
