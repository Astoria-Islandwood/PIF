# Project PIF — Milestone M0 Independent Review

## 1. Executive summary

**REQUEST CHANGES.** The historical baseline is reproducible. I rebuilt the owner's x86 sample and three probe
variants on Windows 8 SUA. Each probe matched all 59 records of its fixture. The twelve component hashes
matched the live machine and private copies. Two negative tests exposed defects that make the reference
program unsafe to run as documented. It deleted a pre-existing file in a disposable test directory and blocked
after a simulated pipe write failure.

The installed component manifest answers Q11 for this build. It directs servicing to append `Posix` to
`Required`. The startup observation has an independent package-level explanation. The evidence supports
continued study of native NT integration. The owner decides when M1 starts.

## 2. Reviewed Git revision and working tree state

Reviewed 2026-12-28 on `main` at `400ad16375047a5f3632975391a0319c2ff6932a`. This was the sole local commit,
titled *Establish M0 research baseline*. The working tree was clean before review. The local upstream tracking
reference was marked gone. Remote publication history remains UNKNOWN. The zero-commit description in the
[report](../milestones/M0-REPORT.md#repository-status) describes its drafting context.

No earlier Codex reports were present. Review and research files are new and uncommitted. The [review
index](REVIEW-INDEX.md) records this session under the owner's documentation boundaries.

## 3. Scope of review

I read the root instructions, README, [vision](../VISION.md), [roadmap](../ROADMAP.md),
[decisions](../DECISIONS.md), [progress](../PROGRESS.md), [environment](../ENVIRONMENT.md), [milestone
report](../milestones/M0-REPORT.md), [architecture](../ARCHITECTURE.md), [compatibility](../COMPATIBILITY.md),
[references](../REFERENCES.md), [questions](../research/QUESTIONS.md), [component
evidence](../research/interix/COMPONENTS.md), the inventory script, probe, instructions and both fixtures. I
examined archived discovery, build, wrapper, failure, inventory and startup records and the 12 private
reference images.

M0 supplies a research baseline. M1 is pending owner authorization. The repository has no production runtime,
public PIF ABI, CMake project or implementation milestone to evaluate. The tested behaviour belongs to the
reference installation.

## 4. Architecture assessment

**OBSERVED.** The installed package, live registration, process relationship, PE headers and successful x86
and x64 executions support the native environment-subsystem identification on this Windows 8 installation. A
boot-time start and a demand-start driver can coexist. The driver was running when inspected. Its start mode
leaves the first requesting operation UNKNOWN.
[T1–T3](../research/codex/RESEARCH-LOG.md#t1-inventory-and-startup)

**INFERRED.** A client/server split is plausible. The application builds and the dynamic C library each supply
a direct edge to the client. The process tree supplies the server parent. Several distinct launch and
communication paths remain possible. See M0-04. A loaded device is insufficient to assign a POSIX operation to
kernel mode.

**Recommendation.** Retain native NT environment integration as the primary objective. Keep a conventional
runtime independently testable. Evaluate a separate server when an operation needs coordination across
processes. Use the [same ten criteria](../research/codex/OPEN-QUESTIONS.md#candidates-for-m2) for all three.
Performance and memory costs remain unmeasured. Specify who owns, authorizes and releases each process record,
descriptor, handle and mapping before fixing an interface. Track host-build dependencies separately from C
contracts. Decide mandatory kernel work from demonstrated operations.

## 5. Historical accuracy assessment

**CONFIRMED.** Walli supports the 1997 roles, first-use default, optional boot configuration, shared NTFS
view, security mapping and compiler wrapper. The original Microsoft subsystem and OpenNT span different
implementations. The 1997 design provides a useful comparison for M1. The individual Windows 8 implementation
mechanisms require their own evidence. [Historical matrix and primary
sources](../research/codex/EVIDENCE-MATRIX.md#seven-historical-subjects)

**CONTRADICTED.** The 1999 date for SFU 3.0 conflates two events in the timeline. Microsoft announced the
acquisition in 1999 and release to manufacturing in May 2002. The attempted explanation for how the community
article acquired the error remains HYPOTHESIS. The first shipping NT release and the exact client removal
citation remain open.

**OBSERVED.** Registration matches the shipped AMD64 component on this system. The package declares the append
to `Required`, the live server's parent was `smss.exe` and its start time was about eight seconds after boot.
The installed session launcher manual also answers part of Q2. [Evidence and
limits](../research/codex/EVIDENCE-MATRIX.md#windows-8-reference-evidence)

## 6. POSIX compatibility assessment

**CONFIRMED for the specified cases.** The reviewer checked the seven deliberate failures against
POSIX.1-2024. The two missing-path operations returned ENOENT, exclusive creation returned EEXIST, three
invalid descriptor operations returned EBADF and the broken pipe returned EPIPE with SIGPIPE ignored. The x86
and amd64 observations agree under the given preconditions. [Per-call standards
matrix](../research/codex/EVIDENCE-MATRIX.md#posix-comparison-for-q7)

**OBSERVED.** The setup count and process exit code describe experiment setup. A successful run can contain
unexpected behaviour. Compare the output independently. Raw descriptor numbers, identity properties, CPU
strings, node-name length and error text depend on execution context. The creation-mode case leaves the mask
effect untested. The child test verifies identity and waiting. Mapping inheritance, descriptor sharing,
restart semantics and conformance remain UNKNOWN.

## 7. Implementation findings

### M0-01 · P1 · The probe deletes an existing file

[Probe lines 27–28 and 137–160](../../tests/reference/posix_probe.c#L137) and [usage
instructions](../../tests/reference/README.md#L29). **OBSERVED.** A caller following the writable-directory
instruction can lose a file. A second pre-existing fixture alters descriptor allocation because the first
unexpected open succeeds and its descriptor is overwritten. In
[T4](../research/codex/RESEARCH-LOG.md#t4-fixture-collision) I seeded both names with disposable content. The
probe removed the first sentinel, returned success for the missing path and exited zero.

**Expected and correction.** Preserve every pre-existing entry. Create a unique private directory, fail safely
on collision and remove only entries created by this run. Close unexpected successful opens after recording
the observation. Regression-test intact sentinel contents and two simultaneous probes in the same parent. Both
isolated runs should still match their baseline.

### M0-02 · P2 · A failed pipe write can stall the test

[Probe lines 225–245](../../tests/reference/posix_probe.c#L225). **OBSERVED under injection.** The code enters
a blocking read even if no bytes were transferred and retains its own writer. The same problem can follow a
failed writer close before the EOF check. A failed reader close invalidates the EPIPE case. The [fault
experiment](../research/codex/RESEARCH-LOG.md#t5-failed-pipe-write) reached the three-second watchdog. A
future regression could leave the launcher waiting indefinitely.

**Expected and correction.** Preserve the error result and stop dependent work on a failed prerequisite.
Release owned descriptors on every exit including failure to install the signal disposition. Give the launcher
a deadline. Repeat the zero-byte and failed-write cases, failed close and normal EOF. Require bounded
completion and a clear indication of which observation could not be made.

### M0-03 · P2 · A fresh launch cannot find the compiler wrapper

[Build instructions lines 17–30](../../tests/reference/README.md#L17). **OBSERVED.** From a fresh non-login
shell launched as described, the example adds the Microsoft directories to its inherited path. Both `cc`
commands returned 127. The two builds passed after explicitly adding the SUA utility directories. The working
reference logs alone cannot reproduce the shell's initial environment.
[T3](../research/codex/RESEARCH-LOG.md#t3-fresh-builds-and-positive-controls)

**Expected and correction.** Give a complete non-login invocation including shell path, wrapper lookup,
compiler path, variable setup, private NTFS work directory and a completion marker. Verify it from a fresh
launch and compare each fixture. A failed build must stop before any old executable is run.

### M0-04 · P2 · The diagram overstates the client and transport evidence

[Architecture lines 44–64](../ARCHITECTURE.md#L44) and [components lines
38–50](../research/interix/COMPONENTS.md#L38). **CONTRADICTED** for a universal intermediate library edge.
Both freshly built wrapper programs import the client directly. The dynamic C library also imports it.
**OBSERVED** for direct imports of the client itself. Its loader and symbol-resolution imports leave dynamic
dependencies UNKNOWN. The server and session launchers import ALPC calls. The inspected ordinary clients have
classic port imports. The current table can lead M1 to model application traffic on the wrong channel.
[T2](../research/codex/RESEARCH-LOG.md#t2-binary-and-evidence-checks) ·
[T3](../research/codex/RESEARCH-LOG.md#t3-fresh-builds-and-positive-controls)

**Expected and correction.** Label library linkage separately for each build. Limit dependency claims to
direct imports. Mark the precise endpoint pair, mapped data, cloning and signal paths HYPOTHESIS. Recheck x86
and x64 imports and require an observed operation, peer and call path to promote each claim.

### M0-05 · P3 · Driver import count is off by one

[Components line 43](../research/interix/COMPONENTS.md#L43). **CONTRADICTED.** The 32-function count includes
one extra slot. The AMD64 image has 31 named imports from the kernel. An incorrect baseline can create an
apparent change when M1 repeats the inventory.

**Expected and correction.** Compare the nonzero thunks with the named rows inside the import block. Exclude
section summaries and the terminating slot. Update the count and repeat by file hash on the reviewed image.
[Independent counts](../research/codex/RESEARCH-LOG.md#t2-binary-and-evidence-checks)

### M0-06 · P3 · Invalid headers inflate the inventory

[Inventory lines 23–41 and 94–98](../../tools/inventory/Get-SuaInventory.ps1#L23). **OBSERVED.** The scanner
accepts an MZ signature, PE signature and available bytes at a fixed offset. A zero or undersized declared
optional header and an invalid magic can still be counted as an x64 POSIX image. Three synthetic files
reproduced this on the host. This affects confidence in future totals. The verified 12 components passed
independent checks.

**Expected and correction.** Validate the COFF optional-header size, file bounds and supported magic before
reading the subsystem field. Describe any header-only census explicitly. Repeat
[T8](../research/codex/RESEARCH-LOG.md#t8-inventory-boundaries) with genuine positive controls and malformed
inputs in both PowerShell bitnesses where permitted.

## 8. Independent build and test results

| Check | Result | Evidence |
| --- | --- | --- |
| Live inventory, archived JSON, private reference copies | PASSED with three reported unreadable paths. All 12 hashes agreed. | [T1–T2](../research/codex/RESEARCH-LOG.md#t1-inventory-and-startup) |
| Owner sample and probe v2 | PASSED. Sample rebuilt in a copy. Three clean runs matched 177 of 177 records. All three images used subsystem 7. | [T3](../research/codex/RESEARCH-LOG.md#t3-fresh-builds-and-positive-controls) |
| Fixture isolation, failed pipe write and fresh shell instructions | FAILED. Reproduced with disposable inputs. | [T3–T5](../research/codex/RESEARCH-LOG.md#t4-fixture-collision) |
| Guest and host data models, host linker | PASSED within the measured cases. Both host linkers emitted value 7. | [T6–T7](../research/codex/RESEARCH-LOG.md#t6-data-model) |
| Malformed images on host | FAILED in x64 PowerShell. Independent 32-bit invocation BLOCKED by local policy. | [T8](../research/codex/RESEARCH-LOG.md#t8-inventory-boundaries) |
| Host CMake project | NOT APPLICABLE under [decision 0003](../DECISIONS.md). | [T9](../research/codex/RESEARCH-LOG.md#t9-independent-checks-and-limits) |

## 9. Unverified claims

**UNKNOWN.** Exact startup internals, client/server traffic, debugger integration, kernel requirements, fork
internals, Windows 11 native dispatch and general ABI compatibility. The independent check covered installed
tools and REA connectivity. The original decompiler comparison, an unrelated failed sample and the historical
absence of all possible GCC installations were not independently reproduced. [Limits and open
experiments](../research/codex/OPEN-QUESTIONS.md)

## 10. Technical debt

The original compiler environment predates the planned SDK. Keep the generated x64 model explicit and add a
public ABI contract before M3. Record alignments, offsets and ownership across modules. For tests, record
compiler identity, launch environment, case prerequisites and fixture comparison alongside exit status.
Preserve numeric results for historical comparison and use symbolic errors for standards checks.

## 11. Research findings and references

The [evidence matrix](../research/codex/EVIDENCE-MATRIX.md) covers the seven subjects and POSIX cases with
direct references. The [research log](../research/codex/RESEARCH-LOG.md) records the build, negative controls
and guest procedure. The [research questions](../research/codex/OPEN-QUESTIONS.md) answer the six reviewer
questions and identify the evidence needed for architecture decisions.

## 12. Required actions for Claude

1. Resolve M0-01 and M0-02 before distributing or automating the probe. Retain the historical fixtures and
   compare clean runs on both targets. Add a collision case and a bounded injected-failure case.
2. Verify the M0-03 instructions from a fresh shell. Correct the dependency diagram, transport evidence and
   driver count in M0-04 and M0-05. Record Q11's component-specific evidence and the dated SFU primary source.
3. Record M0-06 as a header-counting limitation until corrected. Return revision IDs and repeatable results
   against the [issue register](OPEN-ISSUES.md) for independent verification.
4. After owner approval, begin M1 by establishing the driver's clients and the operations that actually depend
   on it. Keep the architecture choice open.

## 13. Milestone acceptance recommendation

**REQUEST CHANGES**

The current baseline is usable for historical analysis. The reproducible deletion, hang and launch failure
prevent accepting it as a safe repeatable reference procedure. Re-review M0-01 through M0-05 after correction.
M0-06 may carry forward with a documented limitation and owner agreement. This recommendation applies only to
the recorded revision and Windows 8 baseline. The project owner retains final acceptance authority.
