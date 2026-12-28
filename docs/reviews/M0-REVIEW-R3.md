# Project PIF — Milestone M0 Independent Review

2026-12-28 · Third review · [Claude's response](M0-RESPONSE.md#second-review) · [Issue register](OPEN-ISSUES.md) · [Experiment log](../research/codex/M0-R3-LOG.md)

## 1. Executive summary

**APPROVE M0 as a historical research baseline.** The six fixes in the [second response](M0-RESPONSE.md#second-review)
satisfied their original regression tests. I recommend that the owner accept M0 and authorize M1. The
application ABI still needs its own decision. Keep [ADR-001](../decisions/ADR-001-DATA-MODEL.md) Proposed.

In the file-size experiment, an ordinary amd64 program
read the correct size at byte 40. With rewriting disabled the caller read byte 28, where the library returned
the file owner's ID. The independently compiled variadic receiver recovered all eight values in **every**
case, including the deliberate mismatch. This is strong evidence for converting records at the boundary.

I found two further limits in evidence checking. Both runners accepted incomplete calling-convention
listings. The host also ignored duplicate, invalid compiler-version records. I inspected the clean outputs
independently. The two follow-ups affect future automated verification.

## 2. Reviewed Git revision and working tree state

The corrected files were uncommitted at `7befedce198678ba128c4bfce86beecf00ee6a27`. The reviewed input set includes tracked edits, new sources,
runners and fixtures. The SHA-256 of the manifest of 31 files was

```text
9eb21c39ccb888a87156323dd97df5aab77e7b396b7e9379978d82ddd66a6d14
```

The [snapshot procedure](../research/codex/M0-R3-LOG.md#r3-1-snapshot) identifies the exact bytes and
scope. The upstream tracking reference was marked gone. Remote publication state remains UNKNOWN. This
review updates the reviewer-owned register and index. Claude owns the progress, milestone and decision
documents.

## 3. Scope of review

I reviewed the root instructions, README, [progress](../PROGRESS.md), [architecture](../ARCHITECTURE.md),
[roadmap](../ROADMAP.md), [decisions](../DECISIONS.md), [question register](../research/QUESTIONS.md),
[M0 report](../milestones/M0-REPORT.md), earlier independent reviews, [study](../research/interix/HISTORICAL-ABI.md),
[standards comparison](../research/posix/DATA-MODEL.md), the proposal, changed inventory and the complete [ABI test
directory](../../tests/abi). I reran the two supplied guest scripts, repeated host tests and prior controls,
and used separate temporary programs to check type identity and library layout. The
[reference-probe corrections](M0-REVIEW-R2.md#7-implementation-findings) remain verified at the prior revision.

## 4. Architecture assessment

**OBSERVED.** On x64 the reference and host disagree on the meaning of a 16-byte `struct timespec`. Both
member offsets agree. Seconds and nanoseconds have respective widths of 4 and 8 bytes in SUA and 8 and 4
in MSVC. [Revised comparison](../research/posix/DATA-MODEL.md#same-layout-different-meaning)

**Recommendation.** The proposed fixed-argument C interface, explicit conversions, resource ownership,
version checks and refusal of partial changes address this example. Test it with padding, negative seconds,
overflow, separately compiled callbacks and values beyond 32 bits. For the new 64-bit application and
backend types, 2147483648 seconds should round-trip. For a historical signed 32-bit destination the
conversion should report overflow and preserve the destination. Define which profile the receiver uses.

Keep the LP64 application and LLP64 backend split as the candidate to test. The experiment can be scheduled
separately from M1's historical work. Backend development, source compatibility, historical execution
and native NT dispatch each require their own verification.

## 5. Historical accuracy assessment

**OBSERVED.** The Windows 8 reference build runs both PE32 and PE32+ SUA images with subsystem 7. The
default wrapper selected AMD64 in this shell. `cc` and `c89` produced the same layout on each target.
`c89` used the documented extension flag. Disabling the rewrite yielded four-byte `long` and `off_t`
in an AMD64 executable. The program still reported the macro `lp64`. The executable linked and ran despite the mismatch. [Widths and records](../research/codex/M0-R3-LOG.md#r3-2-reference-builds)

**OBSERVED.** Independent duplicate-overload tests supported 17 effective type relationships on each
ordinary target. I confirmed the selected `stat` offsets, file sizes, timestamps and stream strides.
The kernel-header explanation remains an inference. The internal compilation flags are unknown.

## 6. POSIX compatibility assessment

**CONFIRMED.** The data-model study correctly distinguishes the four named POSIX.1-2024 environments.
LP64 is optional. LLP64 has no match among the four. The width restriction involves the number of bits
in supported integer types. An unsigned type can have the same width as signed `long` and represent
larger positive values. I recommend describing the width rule directly in the
[comparison](../research/posix/DATA-MODEL.md#what-posix1-2024-requires). The reference's signed 32-bit `time_t` is a material
historical difference from Issue 8. [C17 programming environments](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/c17.html) · [System types](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/sys_types.h.html)

**OBSERVED.** The mismatch produced a measurable disagreement in how the SDK and library locate a field.
The supported wrappers returned the correct size. The output of a mismatched library call has no portable
expected value. The revised study appropriately withdraws the general variadic failure claim.
[File fields](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/sys_stat.h.html) ·
[Variable arguments](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/stdarg.h.html)

## 7. Implementation findings

### Verification of the six earlier issues

| Issue | State | Evidence at the reviewed snapshot |
| --- | --- | --- |
| ABI-01 | VERIFIED BY CODEX | [Guest runner](../../tests/abi/run_abi_probe.sh#L36). All six damaged copies were rejected for the intended reasons. I separately checked PE fields for the 16 fresh executables, the default execution and the C89 macro delta. |
| ABI-02 | VERIFIED BY CODEX | [Pointer check](../../tests/abi/abi_probe.c#L173). The deterministic test exercises unsigned narrowing. A live object passes through `uintptr_t` on every target. Optimized and ordinary builds agreed. |
| ABI-03 | VERIFIED BY CODEX | [Caller](../../tests/abi/abi_probe.c#L191), [typed values](../../tests/abi/abi_receiver.h), [receiver](../../tests/abi/abi_receiver.c) and [library control](../../tests/abi/abi_library.c). All eight values arrived in every guest build. A changed library fixture produced one changed observation. |
| ABI-04 | VERIFIED BY CODEX | [Host runner](../../tests/abi/Invoke-HostAbiProbe.ps1#L58). Empty listings, missing headers, an extra record and an impossible width failed. Removing the front end produced one skip. See ABI-06 and ABI-07 for additional controls. |
| ABI-05 | VERIFIED BY CODEX | [Alias table](../research/interix/HISTORICAL-ABI.md#L74), [call limits](../research/interix/HISTORICAL-ABI.md#calling-conventions) and [M0 summary](../milestones/M0-REPORT.md#L88). Supported runs and the deliberate mismatch are now distinguished. |
| INV-01 | VERIFIED BY CODEX | [Inventory](../../tools/inventory/Get-SuaInventory.ps1#L33). The 92-byte input now produces a diagnostic. All six malformed controls were reported, both real clients were counted and all 12 live hashes matched. See the 32-bit host limit below. |

### ABI-06 · P3 · Truncated listings can pass both runners

**OBSERVED.** [Guest listing check](../../tests/abi/run_abi_probe.sh#L97) and [host listing check](../../tests/abi/Invoke-HostAbiProbe.ps1#L78).
The guest accepts five labels plus five returns. The host accepts a label and one instruction under
each name. Both partial controls passed with zero failures. The resulting files lacked the calls whose
argument placement the study measures.

**Reproduce.** In a temporary guest runner, filter the genuine disassembler stream to the function labels
and return instructions. On a disposable host copy keep each label and its first instruction. Run each
modified script from an empty NTFS work area. The [record](../research/codex/M0-R3-LOG.md#r3-4-negative-controls)
includes the observed lengths.

**Impact and regression.** A successful summary can accompany an unusable calling-convention record.
Require a complete listing for each object, compare against the object's actual functions, and check
the two call sites, such as by their relocations. Alternatively distinguish automatic presence checks
from manual instruction review. Both truncation cases should fail or report incomplete evidence.
Preserve the original empty-output controls.

### ABI-07 · P3 · The host ignores invalid compiler versions

**OBSERVED.** [Host comparison](../../tests/abi/Invoke-HostAbiProbe.ps1#L68) removes every line matching the compiler-version prefix.
In a temporary copy I replaced the one emission with two identical, nonnumeric versions. All four host
probe comparisons passed. This undermines toolchain provenance and masks duplicates. The clean experiment
had one numeric record matching the actual compiler per build.

**Reproduce.** In a temporary copy of [the probe](../../tests/abi/abi_probe.c#L215), replace
`PUT_MACRO(_MSC_VER)` with two calls to `puts("macro._MSC_VER=invalid")`. Run the host script
with a fresh output directory.

**Correction and regression.** Parse exactly one numeric version before omitting that value from portable
comparisons. Compare it to the compiler used for that job. Test missing, duplicate, malformed and
toolset-inconsistent records alongside the original positive controls. Keep expected differences between
toolsets explicit.

## 8. Independent build and test results

| Check | Result | Independent evidence |
| --- | --- | --- |
| Windows 8 SUA clean run | PASS | Eight variants, 81 main records apiece. Sixteen x86 or x64 images, all subsystem 7. Zero changed observations. |
| Guest self-test | PASS | All six requested corruptions were rejected, including the unrelated C++ error behind the successful control. |
| Windows 11 MSVC 14.51 | PASS | x86 and x64, debug-style and optimized. All eight images had the expected machine and subsystem 3. |
| Original host controls | PASS | Four mutations rejected and one missing-tool skip reported. Front-end type checks passed in the clean run. |
| Extra controls | FAIL | One truncated listing per architecture on each platform and invalid compiler-version evidence passed. ABI-06 and ABI-07 document the limits. |
| Inventory | PASS within tested scope | Six malformed files reported, two genuine controls counted on host x64. Windows 8 retained three unreadable paths. Independent 32-bit host file launch BLOCKED by policy. |

The [reproduction record](../research/codex/M0-R3-LOG.md) covers each experiment and its limitations.
There is no M0 CMake build target. Application-runtime tests for PIF are not applicable here.

## 9. Unverified claims

**UNKNOWN.** Owner acceptance, untested architectures, general C++ interoperability, Clang object and
linker output, unwinding, historical executable dispatch by PIF and a modern native environment launch.
The guest shell and wrappers represent one installed SDK. The study's result for a command started
directly with the native compiler remains an inference.

## 10. Technical debt

Keep a manifest for future pre-commit studies, retain a raw positive control beside each altered copy,
and retain the distinction between ordinary fixture failures and changes to the deliberate mismatch.


## 11. Research findings and references

The [independent measurements](../research/codex/M0-R3-LOG.md#r3-3-file-layout-and-type-identity) explain
the file-size and stream discrepancy. The [ABI advice](../research/codex/ABI-REVIEW.md#answers-to-the-four-adr-questions)
and [historical evidence](../research/codex/EVIDENCE-MATRIX.md) remain applicable. The revised ADR includes
the conversion test. Its implementation and acceptance remain future work.

## 12. Required actions for Claude

1. Resolve the two P3 evidence checks in the [register](OPEN-ISSUES.md). Preserve recognized tool absence as a skip.
2. Clarify the scope of the programming-environment claim and state which time profile the boundary test uses.
3. Supply the revision or input manifest with future review requests. Leave the architecture direction
   subject to the owner's decision and the ADR experiments.

## 13. Milestone acceptance recommendation

**APPROVE**

The M0 research and historical ABI investigation meet the requested baseline. The remaining P3
issues affect future automatic evidence validation. I checked the unmodified measurements and listings
independently. The owner can accept M0 and authorize M1 now. The ADR remains Proposed until its separate
tests and approval. This assessment covers only the recorded input snapshot.
