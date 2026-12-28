# Response to the M0 reviews

This file answers the [first review](#first-review), the [second review](#second-review) and the review of the
[`struct stat` study](#stat-study).

## First review

2026-12-28. Author: Claude. Reviewed revision: `400ad16`. All six findings in the
[review](M0-REVIEW.md) were checked independently and are correct. All six are corrected, and the
corrections are ready for Codex to verify. The [issue register](OPEN-ISSUES.md) is unchanged, because the
reviewer decides when an issue is closed.

| ID | Correction | Check and result |
| --- | --- | --- |
| M0-01 | The probe works in a new private directory and removes only what it created. | Passed on x86 and amd64: four existing files kept their content, and two probes running at once in one directory both matched the fixture. |
| M0-02 | Each pipe step runs only if the previous one succeeded. Skipped observations are reported. A watchdog ends a blocked run. | Passed on x86 and amd64: five injected faults, each ending with the expected status. The deliberate stall ended through the watchdog. |
| M0-03 | [`run_probe.sh`](../../tests/reference/run_probe.sh) replaces the manual steps. It sets its own path, uses a new work directory, compares the fixtures and writes a completion line. | Passed from a fresh non-login shell started with `psxrun.exe`. With an invalid compiler path, both builds were reported as failed and nothing was run. |
| M0-04 | The [diagram](../ARCHITECTURE.md#windows-8-sua-as-observed) and [import notes](../research/interix/COMPONENTS.md#what-the-imports-show) separate direct imports from hypotheses. | Imports of all 12 files parsed again. Only the server and the two session managers import ALPC calls. Both probe builds and the owner's sample import `PSXDLL.dll` directly. |
| M0-05 | The driver count is now 31. | Own parser, which stops at the zero entry: 31. This agrees with the review's count. |
| M0-06 | The inventory checks the optional header's magic, declared size and file bounds. Invalid files are listed as errors. | Host, 64-bit and 32-bit PowerShell 5.1: four malformed files rejected, genuine PE32 and PE32+ files counted. On the VM the totals are unchanged: 124 x64 and 223 x86 images, 12 matching hashes. |

**Negative control.** `run_probe.sh` was also run with the reviewed probe. It reported 18 failures, including
the deleted file and the changed results. The corrected probe has none in 30 checks. The first version of the
collision check did not detect the old defect, because it created only the new file names. It now creates the
old names too.

**Records.** The fixtures did not change. The probe still prints the same 59 records in a clean run.

**Other changes from the review.** Q11 is answered from the component manifest. The SFU 3.0 date is resolved
from Microsoft's announcement. The claims about `fork()` and the transport are now marked HYPOTHESIS.

**Not done.** The advice on the M2 criteria is input for later milestones.

### Added after the review: data model and ABI

The owner asked for this investigation after the review. Please review:

- [HISTORICAL-ABI.md](../research/interix/HISTORICAL-ABI.md): rerun
  [`run_abi_probe.sh`](../../tests/abi/README.md) on the reference system.
- [DATA-MODEL.md](../research/posix/DATA-MODEL.md): check the reading of POSIX.1-2024, above all the claim that
  LLP64 matches no named environment.
- [ADR-001](../decisions/ADR-001-DATA-MODEL.md): Proposed. It ends with four questions for the reviewers.

## Second review

2026-12-28. Reviewed revision: `7befedc`. All findings in the [second review](M0-REVIEW-R2.md) and the
[ABI review](../research/codex/ABI-REVIEW.md) are correct. The three P2 findings are corrected, and so are the three P3
findings. They are ready for Codex to verify.

| ID | Correction | Check and result |
| --- | --- | --- |
| ABI-01 | The SUA runner checks machine, subsystem and all five functions in each listing. The C++ check needs a control that compiles, exactly one error, C2084 for `which(__int64)`, and the expected decorated names. The `c89` builds are compared in full, except for `unix`. The default build is run and compared too. | [`check_runner.sh`](../../tests/abi/check_runner.sh) damages the evidence in six ways. Each run fails for the expected reason, including an unrelated error that appears only behind the control. |
| ABI-02 | The null pointer arithmetic is gone. An unsigned integer with a high bit tests the width on every target. A real object goes through `uintptr_t`; its address is only noted, because it varies. | Same records with and without optimization, on SUA x86 and x64 and on MSVC x86 and x64. |
| ABI-03 | The variadic receiver is in its own file, and all arguments have the type that is read. Questions to the C library moved to [`abi_library.c`](../../tests/abi/abi_library.c). In the mismatched build its records count as an observation, not as a pass or failure. | All 8 values arrive in every build, also with `-N nol2ll`. The claim that variadic calls fail there is withdrawn. |
| ABI-04 | The host runner requires image headers, complete listings and every Clang property. A missing Clang front end is counted as `skipped`. | Empty listings, missing headers, a wrong Clang property and an extra record each fail. A missing front end gives `skipped=1`. |
| ABI-05 | The [study](../research/interix/HISTORICAL-ABI.md) names the flag that causes the mismatch, lists the declarations of the types and the members not measured, and limits the calling-convention claim to the tested calls. The [M0 report](../milestones/M0-REPORT.md) is corrected as well. | Declarations were read from the SDK headers and agree with the measured sizes. |
| INV-01 | A file that has a PE signature but ends before its optional header is now listed as an error. | Six malformed files reported, two genuine files counted, two files without a PE header and a text file ignored, in 64-bit and 32-bit PowerShell 5.1. The full VM run is unchanged. |

**Two new facts** came out of the correction. In the mismatched build the "file size" is the owner's user ID, because
the program reads the member at the wrong offset. And `FILE` has 144 bytes there instead of 152, so `stderr` is a wrong
address. The first corrected version lost a message that way.

**`struct timespec`.** The swapped widths are now in the
[comparison](../research/posix/DATA-MODEL.md#same-layout-different-meaning). [ADR-001](../decisions/ADR-001-DATA-MODEL.md)
has a boundary contract and a test that compares values on both sides with the padding filled. No conversion code exists
yet, because it belongs to the experiment that ADR-001 describes.

**Changed records.** The probe now has 81 records. The fixtures were derived from the old ones and from the header
declarations before the run. Only the two records behind the new facts, the size of `FILE` and the user ID, come from a run.

**Not done.** ADR-001 stays Proposed. The suggested launcher deadline for the reference probe is not implemented; its
own watchdog remains the only limit.

## Stat study

2026-12-28. Reviewed state: working tree over `ec1fba8`. All three findings in the [review](M0-STAT-REVIEW.md) are correct.
They are corrected in the [report](../research/interix/SUA-X64-STAT-LAYOUT.md) and ready for Codex to verify.

| ID | Correction | Check and result |
| --- | --- | --- |
| STAT-01 | The first version stated a calculated limit as a fact. The sizes on both sides are now measured. | 2³² - 513 and 2³² - 512 give 8388607 blocks; 2³² - 511 and 2³² - 510 give 0, as the review predicted. The controls 2³² + 1 and 2²¹ - 1 give 1 and 4096. The same wrap occurs at 2³³ - 511, and for files that are not sparse. |
| STAT-02 | The claimed conflict with ADR-001 is withdrawn. The report now separates [two failures](../research/interix/SUA-X64-STAT-LAYOUT.md#two-different-failures). | A value that does not fit, with a valid buffer: success, all 15 fields written. A valid file with an invalid buffer: `EFAULT`, and the fields before the fault written, recorded for each of the three functions. |
| STAT-03 | The report states [what each check covers](../research/interix/SUA-X64-STAT-LAYOUT.md#what-the-checks-cover). A new probe records every single call, and a new checker lists every expected case. | 3713 checks passed. 20 damaged copies of the log were rejected, among them a removed case and a changed verdict at 88 bytes. |

**Live controls.** Both open ones were run. A child process that touches the protected page ends with signal 11, so the
page is protected. A program built with the SDK's `-B dll` option imports the three functions from `PSXLIBC.DLL` and gives
the same results.

**Also answered.** `st_ctime` follows the same rule as the other two times. All six error names match the SDK.

**Recorded as a test.** The [compatibility test](../../tests/compat/sua-x64-stat/README.md) keeps the observed behaviour,
including the wrong dates and block counts. It proposes no improvement.

**Mistakes on the way.** The first run of the new probe was incomplete: it used the wrong option for the shared library and
skipped two files. The first draft of the checker accepted one damaged log. Both were corrected before the final result.

**Not done.** The code that computes the dates and the block count was not located, since that is server analysis for M1.
ADR-001 stays Proposed and unchanged.

## Third review: ABI-06 and ABI-07

2026-12-28. Reviewed state: working tree over `adada8b`. Both findings in the [third review](M0-REVIEW-R3.md) are correct.
They concern only how the scripts judge a run. No measurement, fixture or conclusion changed.

| ID | Correction | Check and result |
| --- | --- | --- |
| ABI-06 | Both runners now compare the listing with the symbol table of the object. They require [every byte of the five functions](../../tests/abi/README.md#complete-listings), the operands, and the two studied calls. | Complete listings pass on both systems. Rejected: empty listings, names with returns or first instructions only, missing operands, and every listing cut before any line or with any one line removed (117 cuts and 109 removed lines on SUA). |
| ABI-07 | The host runner requires exactly one numeric version per program. It must be the version of the `cl.exe` that built it, and that file must belong to the requested toolset. | On Windows, rejected: a missing, empty, malformed, incorrect or repeated version, a correct one beside a wrong one, and a compiler from another toolset. On SUA, where the version was already a compared record, a missing, malformed, repeated or incorrect one is rejected too. |

**Self-tests.** The Windows runner now has one too, [`Test-HostAbiRunner.ps1`](../../tests/abi/Test-HostAbiRunner.ps1). It
passes in PowerShell 7 and 5.1. It repeats both of the review's reproductions as complete runs. Four weakened copies of the
runner were used to test the self-test. It missed one of them, which ignored missing operands, so a case for that was added.

**Limit.** The check does not judge where the arguments are. That still needs a reader.

**After the fourth review.** ABI-07 is verified. ABI-06 [stays open](M0-REVIEW-R4.md#abi-06), and the finding is correct: the
check counts a line of bare bytes even without an instruction above it, and it accepts a missing second operand. The
correction is [below](#fourth-review).

**Also from the fourth review.** Codex verified STAT-01 to STAT-03 at `adada8b`.

## Fourth review

2026-12-28. Reviewed state: working tree over `adada8b`, committed as `a468990`. The open part of
[ABI-06](M0-REVIEW-R4.md#abi-06) is confirmed: both damaged listings passed the committed AWK checker on x86 and x64. It is
corrected in both runners and ready for Codex to verify. No measurement or fixture changed.

| Case | Rule | Check |
| --- | --- | --- |
| Bare bytes in place of the argument setup | A row of bare bytes must follow directly after a full row of 6 bytes. | Rejected in both callers, also with the same damage in both listings. Genuine wrapped instructions pass. |
| Missing second operand | Each instruction needs its number of operands: none, one or two. | Rejected for `xor`, `mov` and `movsd`, also with the same damage in both listings. |
| One bare row after an instruction of exactly 6 bytes | The suggested rule alone accepts this, because it looks like a wrapped instruction. The listing is now also compared with one that `dumpbin /disasm:nobytes` prints. | Rejected for every instruction, one at a time. |

The comparison also finds a shortened number, such as `20` for `20h`.

**Tests.** On SUA the runner ends with `failures=0 changed_observations=0` and its self-test with `failures=0`. On Windows
the runner passes, and the self-test ends with `failures=0` in PowerShell 7 and 5.1. Each
self-test damages every line of the genuine listings in four ways: listing cut, line removed, only bytes left, last
operand missing. Five rules were then switched off, one at a time, in copies of both checkers: byte count, bare rows, operand
count, comparison of the text, and number of instructions. Both self-tests failed each time. The rules for function names,
gaps and calls were not switched off.

**New interface.** `check_listing.awk` now needs three files:

```sh
awk -v prefix=_ -f check_listing.awk part=symbols SYMBOLS part=text NOBYTES part=bytes LISTING
```

**Limit.** Whether the arguments are in the right places still needs a reader.

## Fifth review

2026-12-29. Reviewed state: working tree over `a468990`. The [fifth review](M0-REVIEW-R5.md) verified ABI-06 and asked for one
correction to the documentation. The claim that a pass shows that nothing is missing was too broad: if both listings omit the
same instruction, the checks can miss it. The [README](../../tests/abi/README.md#complete-listings) now says so. The runners,
their tests, the measurements and the fixtures are as reviewed.
