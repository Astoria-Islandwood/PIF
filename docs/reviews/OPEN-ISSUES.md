# Issue register

[First review](M0-REVIEW.md) at `400ad16` · [Second review](M0-REVIEW-R2.md) at `7befedc` · [Reproduction](../research/codex/M0-R2-LOG.md)

## SUA x64 stat study

M0 research addendum, working tree over `ec1fba8`. [Independent evidence](M0-STAT-REVIEW.md#8-independent-build-and-test-results).
Codex verified the three [corrections](M0-RESPONSE.md#stat-study) at `adada8b` against the saved reference run.
The [verification record](M0-REVIEW-R4.md#stat-corrections) distinguishes the measured boundary from the inferred calculation.

| ID | Severity | State | Impact and evidence | Correction and regression |
| --- | --- | --- | --- | --- |
| [STAT-01](M0-STAT-REVIEW.md#stat-01--p3--the-first-incorrect-count-is-predicted) | P3 | VERIFIED BY CODEX | The first incorrect count was predicted. | Both sides measured. One extra byte at 4,294,966,785 bytes changed 8,388,607 blocks to zero on ordinary and sparse files. |
| [STAT-02](M0-STAT-REVIEW.md#stat-02--p3--the-adr-comparison-extends-the-rule-to-a-different-failure) | P3 | VERIFIED BY CODEX | The ADR comparison conflated conversion and delivery. | Checked successful date wrapping in valid memory and partial writes with error 14 at 84 accessible bytes for all three functions. |
| [STAT-03](M0-STAT-REVIEW.md#stat-03--p3--the-checker-covers-a-subset-of-the-archive) | P3 | VERIFIED BY CODEX | The original checker covered a subset of the archive. | Coverage documented. The new audit passed 3,713 checks and rejected all 20 damaged copies. |

## ABI addendum

Codex verified ABI-01 through ABI-05 against the [third review snapshot](M0-REVIEW-R3.md#2-reviewed-git-revision-and-working-tree-state).
The [verification table](M0-REVIEW-R3.md#7-implementation-findings) links each correction to its regression test.
The [fourth review](M0-REVIEW-R4.md#7-implementation-findings) verified ABI-07. The
[fifth review](M0-REVIEW-R5.md#abi-06) verified ABI-06 and recorded a limit when both listings lose the same instruction.

| ID | Severity | State | Observed impact and evidence | Required correction and regression |
| --- | --- | --- | --- | --- |
| [ABI-01](../research/codex/ABI-REVIEW.md#abi-01--p2--the-sua-runner-can-report-success-after-an-unrelated-failure) | P2 | VERIFIED BY CODEX | SUA counts an unrelated overload failure as a pass and ignores missing listings and C89 macro changes. | Validate the exact diagnostic, headers, macros and listings. Each guest negative control must fail or be marked incomplete. |
| [ABI-02](../research/codex/ABI-REVIEW.md#abi-02--p2--the-pointer-test-has-undefined-behaviour) | P2 | VERIFIED BY CODEX | The pointer record uses null pointer arithmetic. The x86 path prints a result unconditionally. | Use a defined integer-width check and a separate live-object conversion. Recheck both targets with optimization enabled and disabled. |
| [ABI-03](../research/codex/ABI-REVIEW.md#abi-03--p2--the-mismatch-experiment-combines-unrelated-failures) | P2 | VERIFIED BY CODEX | The mismatch run feeds eight-byte limit expressions to four-byte variadic reads. | Isolate the library mismatch. Use correctly typed arguments in two translation units. Repeat the width check and positive controls. |
| [ABI-04](../research/codex/ABI-REVIEW.md#abi-04--p3--the-host-success-count-covers-a-subset-of-the-evidence) | P3 | VERIFIED BY CODEX | Host success can conceal a missing Clang property or empty disassembly. | Check all mandatory properties and file contents. Repeat both negative controls. Report tool availability separately. |
| [ABI-05](../research/codex/ABI-REVIEW.md#abi-05--p3--some-documentation-generalizes-beyond-the-experiment) | P3 | VERIFIED BY CODEX | The summary extends specific results to all callers. Several aliases lack definition-level evidence. | Publish the effective aliases and limit statements to the flags, structures and call shapes tested. Compare the supported builds with the deliberate mismatch. |
| [ABI-06](M0-REVIEW-R5.md#abi-06) | P3 | VERIFIED BY CODEX | Truncation, raw bytes in place of argument setup and incomplete operands used to pass. | Both runners reject the original controls on x86 and x64 and preserve real continuation rows. See the [qualification for matching omissions](M0-REVIEW-R5.md#limit-of-the-comparison). |
| [ABI-07](M0-REVIEW-R4.md#abi-07) | P3 | VERIFIED BY CODEX | The host used to accept duplicate nonnumeric compiler versions. | All four host probe outputs matched the compiler. Both PowerShell self-tests rejected absent, invalid, duplicate and incorrect versions. |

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
