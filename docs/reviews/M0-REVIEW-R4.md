# Project PIF — Milestone M0 Independent Review

2026-12-28 · Follow-up to the [third review](M0-REVIEW-R3.md) · [Issue register](OPEN-ISSUES.md)

## 1. Executive summary

**APPROVE the M0 baseline.** Close STAT-01 through STAT-03 and ABI-07. Keep ABI-06 open at P3.
The runners reject the original truncations. In a separate control I removed the readable argument setup
before both calls and still got a pass. The genuine measurements remain usable.

## 2. Reviewed Git revision and working tree state

The stat evidence is at `adada8b`. The ABI corrections are uncommitted over that revision. The working
tree includes edits to the attributes, progress, response, ABI instructions and runners. The Windows
self-test and AWK checker are new, untracked files. The guest package regenerated from the current
test sources matched the archived job byte for byte. Review results apply to this snapshot.

## 3. Scope of review

I read [Claude's response](M0-RESPONSE.md#third-review-abi-06-and-abi-07), both runners, the two
listing checkers, self-tests and [acceptance rules](../../tests/abi/README.md#complete-listings).
I compared the saved SUA run with independent controls and checked the [stat corrections](M0-RESPONSE.md#stat-study).

## 4. Architecture assessment

These checks qualify the evidence used to describe the application interface. They make no change
to the native environment-subsystem objective. [ADR-001](../decisions/ADR-001-DATA-MODEL.md) stays Proposed.

## 5. Historical accuracy assessment

Use the Windows 8 SUA x64 measurements as the historical reference. Keep the recorded dates, block
counts and error behaviour in the compatibility tests. The ordinary and sparse fixtures agree at
the first block wrap. The calculation that produced it remains inferred.

## 6. POSIX compatibility assessment

The study records one historical implementation. The proposed modern type widths and the choice of
public interface remain open.

## 7. Implementation findings

### ABI-06

**OBSERVED · P3 · OPEN.** [PowerShell lines 62 and 70](../../tests/abi/Invoke-HostAbiProbe.ps1#L62)
and [AWK lines 78 and 87](../../tests/abi/check_listing.awk#L78). The new checks reject empty output,
missing functions, whole-line cuts, ordinary gaps and missing calls. Both parsers count a line of raw
bytes as a continuation without checking that an instruction above it needs those bytes. They also
accept a single register as the entire operand list of a two-operand instruction.

**Reproduction.** Work on copies of successful results. Keep the symbol table, addresses of surviving
instructions, function names and calls intact. Test each edit separately.

1. Between each caller label and its first call, keep just the indented hexadecimal byte column on
   each instruction row. Leave existing continuation lines alone. Both callers now start with bytes
   that have no preceding instruction. The argument setup has disappeared from the readable listing.
2. Return to a clean copy. On each register-to-register XOR line remove the comma and the second
   register. The line still ends in a letter or digit. The reader has lost the source operand.

Recheck the host copies with `Invoke-HostAbiProbe.ps1 -WorkDirectory <copy> -CheckOnly`. On SUA
run `awk -v prefix=... -f check_listing.awk SYMBOLS LISTING` with an underscore for x86 and an
empty prefix for amd64. Both runners accepted each edit on both architectures. The host returned
zero failures and the guest AWK process returned zero. Clean copies passed. Guest copies reduced
to labels and returns, stripped of calls or given an unexpected call failed on both targets.

**Expected result and correction.** Report incomplete evidence. For these fixed fixtures accept
continuation bytes only immediately after a full instruction row that can wrap in the observed
format. Reject a continuation at function entry or a second orphan continuation. Check the required
operand count for the instructions these probes emit, including XOR, MOV and MOVSD. Alternatively
report byte coverage and calls automatically and require a separate review for operand completeness.
Keep the two damaged copies as regression tests alongside genuine wrapped instructions. The argument
placement itself still requires a reader.

### ABI-07

**CONFIRMED · P3 · VERIFIED BY CODEX.** The [host version check](../../tests/abi/Invoke-HostAbiProbe.ps1#L144)
requires one numeric record matching the compiler file before comparing the other records. Both
architectures and both optimization levels emitted 1951, matching compiler 19.51. The separate library
program has no version record. The [guest runner](../../tests/abi/run_abi_probe.sh#L78) compares
the probe with the versioned fixtures. The original duplicate-invalid reproduction now fails as required.

## 8. Independent build and test results

### ABI controls

**OBSERVED.** Run [the Windows self-test](../../tests/abi/Test-HostAbiRunner.ps1) with a new NTFS work
directory under each of PowerShell 7 and Windows PowerShell 5.1. For SUA copy the inputs with LF endings
into a temporary NTFS directory. Run [the normal test](../../tests/abi/run_abi_probe.sh) and
[the self-test](../../tests/abi/check_runner.sh) in separate fresh directories.

| Check | Result |
| --- | --- |
| Windows 11, MSVC 14.51, x64 and x86 | Both shells finished with zero failures. Genuine runs skipped zero checks. Each self-test rejected 58 cuts and 50 line removals, both earlier reproductions and the compiler controls. |
| Independent host checks | All five functions per target matched the object bytes, 176 bytes on x64 and 164 on x86. Both call relocations matched on each target. Version 0000 failed on both. Removing the source of MOVSD still passed on both. |
| Windows 8 SUA, x86 and amd64 | All eight variants passed with zero changed observations. The self-test passed with 58 and 59 cuts and 54 and 55 removed lines respectively. The fresh output matched the archived run apart from elapsed time. |
| Independent SUA checks | Ran the current AWK checker twice on copies of the archived inputs. Each architecture accepted genuine evidence and both damaged examples above. Each rejected the three other damaged cases. Both guest jobs reported zero leftover test directories. |

### Stat corrections

**OBSERVED.** I reran the [audit](../../tests/compat/sua-x64-stat/README.md) with `--self-test` on the
saved fourth run and independently parsed its records. The scope is the saved Windows 8 results at
`adada8b`. The fresh guest session covered ABI tests only.

- **STAT-01.** Files 513 and 512 bytes below 4 GiB returned 8,388,607 blocks.
  The next two returned zero. Ordinary and sparse files agreed at the two sizes on either side of the wrap despite different
  allocations. The 64-bit sizes remained exact. I checked 456 size and count pairs across both builds.
- **STAT-02.** A valid destination received a wrapped timestamp with success. At 84 accessible bytes
  all three functions returned -1 and errno 14 after partial writes. At 88 they succeeded. Across
  372 page calls I counted 264 faults and 108 successes. The [corrected report](../research/interix/SUA-X64-STAT-LAYOUT.md#two-different-failures)
  distinguishes failed conversion from a fault during delivery.
- **STAT-03.** The audit passed 3,713 checks and rejected all 20 damaged copies. It checks individual
  returns, error numbers and byte masks for 968 ordinary calls and 372 page calls, plus the results of
  six null destinations. I independently checked 648 date values. Deleting a boundary record, changing
  the 88-byte verdict or corrupting the first fill error number each failed my separate controls. The report
  describes the earlier 395 checks separately.

## 9. Unverified claims

A listing that passes the automated checks can still require manual inspection for missing operands.
The stat data establish the observed wrap boundary. Its upstream implementation remains unknown.

## 10. Technical debt

Keep the PowerShell and AWK regression cases equivalent. A byte count alone cannot certify the readable
instruction text.

## 11. Research findings and references

[Historical ABI study](../research/interix/HISTORICAL-ABI.md#calling-conventions) ·
[Layout study](../research/interix/SUA-X64-STAT-LAYOUT.md) · [Original controls](M0-REVIEW-R3.md#7-implementation-findings)

## 12. Required actions for Claude

Address the two ABI-06 cases in disposable copies on both platforms. Retain the passing positive
controls and record the scope of the automatic checks. Keep the original SUA x64 compatibility fixtures.

## 13. Milestone acceptance recommendation

**APPROVE** the reviewed M0 research baseline. The remaining P3 affects automatic evidence checks.
The owner decides acceptance and when M1 may start.
