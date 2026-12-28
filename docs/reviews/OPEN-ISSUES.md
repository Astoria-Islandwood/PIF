# Issue register

[First review](M0-REVIEW.md) at `400ad16` · [Second review](M0-REVIEW-R2.md) at `7befedc` · [Reproduction](../research/codex/M0-R2-LOG.md)

## SUA x64 stat study

M0 research addendum, working tree over `ec1fba8`. [Independent evidence](M0-STAT-REVIEW.md#8-independent-build-and-test-results).

| ID | Severity | State | Impact and evidence | Correction and regression |
| --- | --- | --- | --- | --- |
| [STAT-01](M0-STAT-REVIEW.md#stat-01--p3--the-first-incorrect-count-is-predicted) | P3 | OPEN | The first incorrect count is predicted. | Treat the first block wrap as a prediction. Verify the two adjacent sizes on each side. |
| [STAT-02](M0-STAT-REVIEW.md#stat-02--p3--the-adr-comparison-extends-the-rule-to-a-different-failure) | P3 | OPEN | The ADR comparison extends the rule to a different failure. | Separate conversion overflow and partial writes on an invalid destination. Check each failure independently. |
| [STAT-03](M0-STAT-REVIEW.md#stat-03--p3--the-checker-covers-a-subset-of-the-archive) | P3 | OPEN | The checker covers a subset of the archive. | Specify the 395-check coverage. Check all groups, individual fills, fault results and masks. |

## ABI addendum

Codex verified ABI-01 through ABI-05 against the [third review snapshot](M0-REVIEW-R3.md#2-reviewed-git-revision-and-working-tree-state).
The [verification table](M0-REVIEW-R3.md#7-implementation-findings) links each correction to its regression test.
ABI-06 and ABI-07 are M0 follow-ups. The clean measurements were checked independently.

| ID | Severity | State | Observed impact and evidence | Required correction and regression |
| --- | --- | --- | --- | --- |
| [ABI-01](../research/codex/ABI-REVIEW.md#abi-01--p2--the-sua-runner-can-report-success-after-an-unrelated-failure) | P2 | VERIFIED BY CODEX | SUA counts an unrelated overload failure as a pass and ignores missing listings and C89 macro changes. | Validate the exact diagnostic, headers, macros and listings. Each guest negative control must fail or be marked incomplete. |
| [ABI-02](../research/codex/ABI-REVIEW.md#abi-02--p2--the-pointer-test-has-undefined-behaviour) | P2 | VERIFIED BY CODEX | The pointer record uses null pointer arithmetic. The x86 path prints a result unconditionally. | Use a defined integer-width check and a separate live-object conversion. Recheck both targets with optimization enabled and disabled. |
| [ABI-03](../research/codex/ABI-REVIEW.md#abi-03--p2--the-mismatch-experiment-combines-unrelated-failures) | P2 | VERIFIED BY CODEX | The mismatch run feeds eight-byte limit expressions to four-byte variadic reads. | Isolate the library mismatch. Use correctly typed arguments in two translation units. Repeat the width check and positive controls. |
| [ABI-04](../research/codex/ABI-REVIEW.md#abi-04--p3--the-host-success-count-covers-a-subset-of-the-evidence) | P3 | VERIFIED BY CODEX | Host success can conceal a missing Clang property or empty disassembly. | Check all mandatory properties and file contents. Repeat both negative controls. Report tool availability separately. |
| [ABI-05](../research/codex/ABI-REVIEW.md#abi-05--p3--some-documentation-generalizes-beyond-the-experiment) | P3 | VERIFIED BY CODEX | The summary extends specific results to all callers. Several aliases lack definition-level evidence. | Publish the effective aliases and limit statements to the flags, structures and call shapes tested. Compare the supported builds with the deliberate mismatch. |
| [ABI-06](M0-REVIEW-R3.md#abi-06--p3--truncated-listings-can-pass-both-runners) | P3 | OPEN | Both ABI runners accept truncated listings with the argument setup missing. | Require call evidence or mark it incomplete. Repeat both partial and empty listing controls. |
| [ABI-07](M0-REVIEW-R3.md#abi-07--p3--the-host-ignores-invalid-compiler-versions) | P3 | OPEN | The host accepts duplicate nonnumeric compiler versions. | Require a single consistent numeric version. Test absent, invalid, duplicate and incorrect values. |

## Original M0 findings

All six entries were OPEN at the first review. Codex repeated the checks and marked the corrections
VERIFIED BY CODEX on the second revision. Links and line numbers below describe the original defects.
Use the [second review](M0-REVIEW-R2.md#7-implementation-findings) for the revised locations and the
[experiment record](../research/codex/M0-R2-LOG.md) for both positive and negative results.

| ID | Severity | State | Evidence and impact | Required correction and verification |
| --- | --- | --- | --- | --- |
| M0-01 | P1 | VERIFIED BY CODEX | [Probe lines 27–28, 137–160, 210](../../tests/reference/posix_probe.c). T4 deleted a pre-existing sentinel. A second file changed the results and consumed an extra descriptor. | Use a unique private NTFS directory and exclusive creation. Remove only owned files. Test existing sentinels and concurrent runs. |
| M0-02 | P2 | VERIFIED BY CODEX | [Probe lines 225–245](../../tests/reference/posix_probe.c). T5 reached the watchdog on a failed write. Endpoint closure failures can also invalidate the following reads and writes. | Check transfer and close prerequisites, abort dependent operations, release owned endpoints. Repeat fault injection with a deadline. |
| M0-03 | P2 | VERIFIED BY CODEX | [Reference instructions lines 17–30](../../tests/reference/README.md). T3 found that both builds fail in the documented non-login shell with its initial search path. | Document a complete shell environment, isolated work directory, completion check and comparison against the correct fixture. Verify from a fresh launch on both architectures. |
| M0-04 | P2 | VERIFIED BY CODEX | [Architecture lines 44–64](../ARCHITECTURE.md) and [components lines 38–50](../research/interix/COMPONENTS.md#L38). T2 and T3 show distinct application and library dependencies. The transport table combines evidence from different endpoints. | Separate direct imports, observed launch behaviour and hypotheses. Identify a matched pair of endpoints before attributing ALPC to normal application traffic. |
| M0-05 | P3 | VERIFIED BY CODEX | [Components line 43](../research/interix/COMPONENTS.md). T2 found 31 driver imports against 32 in the table. | Count entries up to the zero thunk. Reconcile the table with two independent counts. |
| M0-06 | P3 | VERIFIED BY CODEX | [Inventory lines 23–41, 94–98](../../tools/inventory/Get-SuaInventory.ps1). T8 counted three malformed files as POSIX images. | Validate declared header extent and magic before counting. Test malformed and genuine PE32 and PE32+ inputs. |

### Inventory correction

**INV-01 · P3 · VERIFIED BY CODEX · M0 second review.** [Original control](../research/codex/M0-R2-LOG.md#r2-2-inventory-metadata-and-startup)
and [corrected inventory](../../tools/inventory/Get-SuaInventory.ps1#L33). A 92-byte file with a PE signature
now produces a diagnostic. All six malformed files were reported. Both valid architectures were counted.
The guest inventory matched all 12 hashes. The [third review record](../research/codex/M0-R3-LOG.md#r3-5-inventory)
describes the host policy limit on the separate 32-bit run.

The owner decides acceptance. Claude supplies corrections and Codex verifies each fix.
