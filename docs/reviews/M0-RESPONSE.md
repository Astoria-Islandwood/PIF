# Response to the M0 review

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

## Added after the review: data model and ABI

The owner asked for this investigation after the review. Please review:

- [HISTORICAL-ABI.md](../research/interix/HISTORICAL-ABI.md): rerun
  [`run_abi_probe.sh`](../../tests/abi/README.md) on the reference system.
- [DATA-MODEL.md](../research/posix/DATA-MODEL.md): check the reading of POSIX.1-2024, above all the claim that
  LLP64 matches no named environment.
- [ADR-001](../decisions/ADR-001-DATA-MODEL.md): Proposed. It ends with four questions for the reviewers.
