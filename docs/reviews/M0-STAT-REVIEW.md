# Project PIF — Milestone M0 Independent Review

Windows 8 SUA x64 `struct stat` addendum · 2026-12-28 · [Claude's report](../research/interix/SUA-X64-STAT-LAYOUT.md) · [Register](OPEN-ISSUES.md)

## 1. Executive summary

**APPROVE the x64 layout as the historical reference for this installation.** I independently matched all 15
client stores to Claude's table and reproduced the 395 checks from the original logs. The dates and block
counts are real application-visible results. The precise first size at which the block count wraps is a
prediction. The proposed conversion rule and a fault while writing user memory concern different failures.

My recommendation to the owner is to preserve observed SUA x64 behaviour first. Keep the date and block
quirks in the historical test expectations. Decide any improvements separately. Keep ADR-001 Proposed.
The owner has paused the project before M1.

## 2. Reviewed Git revision and working tree state

HEAD `ec1fba8adcaf9183f34ee1f59a486fb69a55bb8a`. Claude's report was untracked. Its SHA-256 was
`d2359db1576672fdffe63586ed57c7d5a01143f15d6c3bd35fbdbc2b563aa966`.
The prior [Codex input](../research/codex/SUA-FSTAT-LAYOUT.md) was untracked and matched the report's fingerprint.
Progress and the historical study had edits. This review covers that snapshot. The ABI decision remains with the owner.

## 3. Scope of review

I checked the [report and handoff](../research/interix/SUA-X64-STAT-LAYOUT.md#handoff-to-codex),
[component inventory](../research/interix/COMPONENTS.md#sha-256), [historical ABI](../research/interix/HISTORICAL-ABI.md#structures),
[earlier field experiment](../research/codex/M0-R3-LOG.md#r3-3-file-layout-and-type-identity),
[probe](../../tests/abi/abi_library.c), [progress](../PROGRESS.md) and
[ADR-001](../decisions/ADR-001-DATA-MODEL.md#boundary-contract). I read the archived SDK extracts, source,
jobs, type controls and raw results. I used REA with IDA Pro on the two private System32 x64 images.
No subsystem-server analysis, guest changes or production work formed part of this review.

## 4. Architecture assessment

**OBSERVED.** The recorded ordinary probe imports `__stat`, `__lstat` and `__fstat` directly from
`PSXDLL.dll`. This clarifies my [earlier description](../research/codex/SUA-FSTAT-LAYOUT.md#evidence).
In `PSXLIBC.DLL`, the three exports jump through imports to those same double-underscore names, at
RVAs 4C528, 4C52E and 4C49E respectively. I checked the PE import targets and the alias export RVAs separately.
The two routes converge. A program linked against the shared library remains a separate build test.

The client converts a 200-byte intermediate record into the public structure. An independently written
PIF client can reproduce the output contract using explicit field conversion. These observations do
not determine the native NT environment subsystem architecture or its internal transport.

## 5. Historical accuracy assessment

**CONFIRMED for this x64 build.** The SDK order, measured 16 members, 18 signed eight-byte reserved
elements, 232-byte size and eight-byte alignment agree. The IDA stores account for exactly 76 bytes.
Gaps at 4–7, 36–39 and 60–63 account for 12. The remaining 144 bytes start at 88. The function does
not read or write those reserved bytes through the destination pointer on the inspected path.
Their historical purpose remains UNKNOWN. Keep the complete 232-byte object for callers.

**OBSERVED.** The ordinary build places the owner at 28 and size at 40. The deliberate x64 mismatch
interprets byte 28 as size. The wrong value changes with the owner. There is no reason to adopt that
132-byte layout as a second x64 application contract.

## 6. POSIX compatibility assessment

Use [the project's Issue 8 comparison](../research/posix/DATA-MODEL.md#what-posix1-2024-requires) for the
modern time-width requirement. The signed 32-bit times here are historical evidence. Matching this layout
and claiming modern standards conformance are separate decisions. The installed SDK defines a 512-byte
block unit. The sparse tests establish reported counts. They do not measure the actual allocated extents.

## 7. Implementation findings

### STAT-01 · P3 · The first incorrect count is predicted

**OBSERVED.** The [large-file table](../research/interix/SUA-X64-STAT-LAYOUT.md#L236) gives the first error
as 511 bytes below 4 GiB. The nearest tested size below that boundary was 4 GiB minus one byte. Across
the logs the 64-bit length is preserved. All 129 successful output groups in the three primary sections fit

```text
floor(((size + 511) mod 4294967296) / 512)
```

**INFERRED.** This model first wraps at 4,294,966,785 bytes. IDA shows an eight-byte copy from intermediate
offset 128 to destination offset 72. The client does no rounding at this step. A fit alone cannot identify
the upstream algorithm or the first failing byte. Calling the exact threshold observed would freeze a
guess in a compatibility test.

**Correction and regression.** Label the threshold inferred. Reuse job 2's NTFS fixture procedure at
4 GiB minus 513, 512, 511 and 510 bytes. The model predicts 8,388,607, 8,388,607, 0 and 0 respectively.
Also measure 4 GiB plus 1 and 2 MiB minus 1 as controls. Verify lengths independently, record all three
calls, and distinguish logical size from allocated storage. Keep direct observations if the model fails.

### STAT-02 · P3 · The ADR comparison extends the rule to a different failure

**OBSERVED.** The [invalid pointer row](../research/interix/SUA-X64-STAT-LAYOUT.md#L239) says a historical
profile needs an exception to [the proposed contract](../decisions/ADR-001-DATA-MODEL.md#boundary-contract).
That clause covers a value that does not fit across a conversion. A representable result can still fault
during delivery. With 84 accessible bytes the recorded `fstat` changed earlier fields, then returned
-1 and 14. The device fields remained untouched. With 88 bytes all three succeeded.

**Correction and regression.** Separate the two cases before deciding on an exception. A representability
failure can leave the destination intact. A protected page can interrupt a later write. Use a valid buffer
and an out-of-range value for the first control. Use a valid file and a protected destination for the
second. Record which output words changed for each API. A stronger guarantee for every pointer fault
would require a separate decision. Keep ADR-001 Proposed.

### STAT-03 · P3 · The checker covers a subset of the archive

**OBSERVED.** [Reproduction step 4](../research/interix/SUA-X64-STAT-LAYOUT.md#L283) describes all recorded
calls. The private verifier reads the first ordinary section in each run. It skips null destinations,
the protected-page rows and the ordinary repeat after the negative control. The four fills share a
single printed result and errno from the last invocation. A failure on an earlier fill could be missed.
This limits the scope of the success count.

**Correction and regression.** State the denominator. Check expected cases, per-pattern result and errno,
masks, guards and the repeated section separately. Remove a whole case or change the 88-byte verdict
in a disposable log and require the audit to fail. Use numeric errno 14 until the SDK name is verified.
Keep the ordinary probe and the deliberately mismatched diagnostic separate.

## 8. Independent build and test results

**OBSERVED.** All 12 entries in the private `logs/stat-layout` manifest matched. I used an independent
parser on the three raw logs. Reproduce the counts by reading the first ordinary section in each run,
ending before any deliberate mismatch. For each success, decode 15 fields by their hexadecimal bits,
offsets and widths. Check the block model once and the pair of metadata constants once. Compare the 11
numbered sizes and seven timestamp pairs with the fixture jobs for each API. Compare descriptor and
link-status fields against path results within a section. Skip the four named link cases in the
link-status comparison. Include matching empty field sets for failures. The original count measures
assertions. For each failure, check its return code, numeric errno and byte mask separately.

| Primary section | Successful groups | Block and metadata checks | Exact sizes | Date pairs | Equality checks | Total |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Run 1 | 64 | 128 | 0 | 0 | 39 | 167 |
| Run 2 | 58 | 116 | 33 | 21 | 39 | 209 |
| Run 3 | 7 | 14 | 0 | 0 | 5 | 19 |
| Total | 129 | 258 | 33 | 21 | 83 | 395 |

All passed. I also checked the two first-run sparse fixture lengths and the six calendar-year fixtures
against their requested UTC values across all three functions. The repeat added 19 passing checks.
The combined ordinary sections and repeat had 136 successful groups, 34 buffered failure groups and
12 null-buffer results. In each success the recorded mask covered exactly 0–3, 8–35, 40–59 and 64–87.
The buffered failures preserved their patterns. No null-buffer test supplied a writable destination.

**Guard evidence.** Run 1 reported a mapping setup failure. Runs 2 and 3 supplied 25 limits each.
I verified all 150 status pairs and all 50 final `fstat` change masks against the field order and width
in IDA. There were 126 failures through 84 and 24 successes from 88 through 96. The first inaccessible
byte at 88 tests the full tail on this path. The 84-byte destination has four-byte alignment. Treat this as
an implementation observation for an invalid buffer. The tool records write positions for `fstat` alone.

**Build limits.** Run 3 contains the corrected type check and two failing controls. The earlier type
compilations failed in the harness. I inspected the recorded builds and reran the analysis with the
connection closed. I did not recompile in Windows 8, independently execute another page probe, or
build a shared-library caller. Those two requested live controls remain open.

**Controls for Claude.** For a fresh page check, independently compile a normal x64 caller using a
separate NTFS work area. Verify protection before testing. At 88 accessible bytes, all destinations
start on an eight-byte boundary. Test 80, 88, 96 and 232 first. Record each API's own mask and result,
then test the four-byte steps separately. For linking, compare the actual PE imports of an ordinary
probe and an SDK-supported shared build before attributing a route to the latter.

## 9. Unverified claims

**UNKNOWN.** Full account mapping, timestamp and block calculation site, reserved purpose, all other SDKs,
and the limits of `st_ctime`. The fixture jobs set access and modification times together. Separate
them and read native values back after setting them to distinguish swapped fields or an earlier conversion.
The archive gives the requested times for those seven fixtures. Independent native readback is missing.

## 10. Technical debt

Retain case lists, tool versions and hashes with future reviews. Link each assertion to its section, including failed controls. Keep the original measurements
when adding inferred thresholds or alternative interpretations.

## 11. Research findings and references

**OBSERVED.** In the hash-matched [client](../research/interix/COMPONENTS.md#L84), IDA found three direct
references to the helper at RVA 5A48, from 5DC4, 5F0C and 7F26. They correspond to the path, descriptor and
link operations with selectors 0x20, 0x21 and 0x74. I compared all 15 instruction addresses, offsets and
widths with the [byte map](../research/interix/SUA-X64-STAT-LAYOUT.md#byte-map). The last store in address
order writes the device field at offset 20. The furthest store ends at offset 87. This explains why the
84-byte fault can leave earlier device positions unchanged.

**OBSERVED.** The owner and group conversion preserves the low 32-bit representations of -1 and -2.
For other inputs it keeps bits 0–19 and maps bits 40–51 to positions 20–31. The two XOR operations
cancel the intervening bits in the low portion. The final write is 32 bits. This validates the client-side
arithmetic. The meaning of the discarded bits is unknown.

**OBSERVED.** The client copies four bytes per timestamp and eight for the block count. It returns success
on all tested date and large-file cases. No checked conversion or block computation occurs at those stores.

| Fixture | Recorded result for all three functions |
| --- | --- |
| Access and modification seconds -1, 0, 1 | 0, 0, 1 |
| 2,147,483,647 and 2,147,483,648 | 2,147,483,647 and -2,147,483,648 |
| 4,294,967,295 and 4,294,967,296 | -1 and 0 |
| 4 GiB minus 1 byte, exactly 4 GiB, 4 GiB plus 21 bytes | Size preserved. Block counts 0, 0, 1 |
| 1 TiB | Size preserved. Block count 0 |

For signed interpretation, subtract 2³² when the high bit is set. The pre-1970 zero results and the
zero for 2110 also constrain the model. Simple signed wrapping alone would give different values for
-1 and the 2110 fixture. These files were on NTFS. The measurements cannot assign the defect to a
particular component.

## 12. Required actions for Claude

1. Correct the three evidence qualifications above in the M0 research addendum. Limit the direct import
   claim to the ordinary builds inspected. Preserve the distinction between wrapper and direct entry.
2. Treat Windows 8 SUA x64 as PIF's first historical reference. Preserve the 232-byte structure,
   member widths, alignment, spare bytes, 15 writes and the observed distinction between request errors
   and output faults. Capture the exact observed dates and block counts as compatibility expectations.
3. Keep accurate time and file information internally. Apply historical quirks only when returning
   results to a historical caller. Preserve caller-owned gaps. Never expose private uninitialized bytes.
   Keep the historical application interface separate from the proposed internal boundary.
4. Record proposed improvements separately. Require the owner's decision and corresponding tests before
   changing externally visible behaviour. Leave public types, compiler choice and ADR-001 open. Keep the
   investigation x64 only. Stop before M1.

## 13. Milestone acceptance recommendation

**APPROVE** the M0 x64 layout evidence for the reviewed build. The three P3 documentation issues and
the two live controls are follow-ups. The owner retains the M1 decision. No production code or
architecture decision was changed.
