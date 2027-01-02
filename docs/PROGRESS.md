# Progress

## Current state

**The owner accepted M1 on 2026-12-31. The owner started M2 the same day.** M0 was accepted on 2026-12-29,
including the `struct stat` study. The [third review](reviews/M0-REVIEW-R3.md) verified ABI-01 to ABI-05 and INV-01.

The owner asked for one more M0 study after that review: the [x64 `struct stat` of SUA](research/interix/SUA-X64-STAT-LAYOUT.md).
[Codex approved the layout](reviews/M0-STAT-REVIEW.md) as the historical reference, and verified the
[corrections](reviews/M0-RESPONSE.md#stat-study) to STAT-01 to STAT-03 at `adada8b`. The original SUA x64 behaviour,
including its date and block-count quirks, is the compatibility baseline. ADR-001 stays Proposed.

The [fifth review](reviews/M0-REVIEW-R5.md) verified ABI-06, the last open ABI issue, and recommended accepting M0. The listing
checks have one [known limit](../tests/abi/README.md#complete-listings): they can miss an instruction that is absent from both
listings. The recorded measurements are not affected.

M1, step 1 is done: [`psxdrv.sys`](research/interix/DEPENDENCIES.md#kernel-driver-psxdrvsys) keeps state that processes share
through open files. The study found no requirement for a driver in PIF, and the decision is deferred (Q3). Codex confirmed the
explanation of the driver and of the `O_APPEND` error, and reported M1-DRV-01 to M1-DRV-05. All five are corrected.

M1, step 2: [PROCESS-MODEL.md](research/interix/PROCESS-MODEL.md) answers how programs talk to the server (Q8) and how `fork()`
works (Q12). Codex confirmed both answers for this build. Its second review found the first seven findings addressed, and
reported three more, which are corrected. Its third review found no open points except the low M1-FORK-07, now
[corrected](reviews/M1-RESPONSE.md#step-2-acceptance). **The owner accepted step 2 on 2026-12-29 and started step 3.**

M1, step 3 is written: [RUNTIME.md](research/interix/RUNTIME.md) shows for each of the 467 exported functions whether it runs in the
program, asks the server, or both. Programs of the optional SVR-5 utilities name `psxdllsvr.dll` (Q2). Codex reviewed it twice,
and all eight findings are [corrected](reviews/M1-RESPONSE.md#step-3-first-review). Its re-check found no open points and recommended
accepting step 3. The owner approved the commit, and started step 4 on 2026-12-30.

M1, step 4 is written: [PROCESS-MODEL.md](research/interix/PROCESS-MODEL.md#signals) now covers signals, `exec`, exit and sessions.
The server keeps all of their state. A program that waits in the server gets a signal with the reply. For any other thread, the
server uses the hidden signal thread, except for `SIGKILL`. All six findings of the Codex reviews are
[corrected](reviews/M1-RESPONSE.md#step-4-first-review). Its re-check found no open points and recommended accepting step 4.
The owner approved the commit on 2026-12-31 and started the last step the same day.

M1, last step is written. Codex confirmed the main finding and reported five points, which are
[corrected](reviews/M1-RESPONSE.md#last-step-first-review). Its [re-check](reviews/M1-RESPONSE.md#last-step-re-check) closed all five and
recommended accepting M1. The step covers the [M1 report](milestones/M1-REPORT.md), the rest of
[DEPENDENCIES.md](research/interix/DEPENDENCIES.md), and the [launch from Windows](research/interix/PROCESS-MODEL.md#launch-from-windows)
with the test [`sua-launch`](../tests/compat/sua-launch/README.md). **The code of Windows 11 build 26300 drops a subsystem named `Posix`,
and its `CreateProcess` has no case for POSIX programs.** The first part was only read. The second was tested later, in M2. Both matter for
candidate A.

M2, step 1 is accepted by the owner on 2026-12-31: [registration and program start on Windows 11](research/windows11/SUBSYSTEM-ENTRY.md),
read in the code. A server under a name other than `Posix` could get past the name check, but its registration is unproven.

M2, step 2 is accepted by the owner on 2026-12-31. The test [`subsystem7-launch`](../tests/native/subsystem7-launch/README.md) passed on the host.
**A tiny program with subsystem 7 runs on Windows 11 build 26300 if a native call starts it. `CreateProcess` refuses it with error 129.**
How Windows can pass such a program to PIF is still open. The first review asked for a sharper line between tested and inferred on the
security cookie, and for four more programs. The second found that the test could pass with a program of the wrong version (M2-LAUNCH-01).
All of this is corrected, and the review recommended acceptance.

M2, step 3 is accepted by the owner on 2026-12-31. The test [`subsystem7-handoff`](../tests/native/subsystem7-handoff/README.md) passed on the host.
**A Windows launcher, a test server and a program with subsystem 7 exchanged data and an exit code, without a registration.** The start by an
unchanged Windows program is still open. The first review found two gaps in the test (M2-HANDOFF-01 and -02). Both are corrected, and the
re-check closed them and recommended acceptance.

M2, step 4 is accepted by the owner on 2026-12-31. The test [`subsystem7-fork`](../tests/native/subsystem7-fork/README.md) passed on the host. **A tiny program with
subsystem 7 can `fork` on Windows 11 build 26300 with the call that SUA used.** Parent and child have separate memory and share inherited pipes. Several
threads, a C library, files and signals are open. The first review found that one case proved too little (M2-FORK-01). It is corrected, and the
re-check closed it and recommended acceptance.

M2, step 5 is accepted by the owner on 2026-12-31. The test [`subsystem7-interrupt`](../tests/native/subsystem7-interrupt/README.md) passed on the host. **A waiting thread in a
program with subsystem 7 can be interrupted, and the handler runs on it, with the steps of SUA and with a direct APC.** With the steps of SUA, the wait returns a
meaningless value, and an alert can be left over. The direct way has neither problem. A thread that computes is open. The first review found that a delayed
handler was not checked (M2-INT-01). It is corrected, and the re-check closed it and recommended
acceptance.

M2, step 6 is accepted by the owner on 2027-01-01. The test [`subsystem7-compute`](../tests/native/subsystem7-compute/README.md) passed on the host.
**A computing thread in a program with subsystem 7 can be interrupted, with the steps of SUA and with a special APC.** With the steps of SUA, each system call that is interrupted inside
returns its own number in place of its result, the upper halves of the vector registers can be lost, and an alert is left over. The special APC has none of these problems, but a thread cannot block it. Three reviews found wrong programs that the test
accepted (M2-COMP-01 to -06). All are corrected, and the last re-check closed them and recommended acceptance. A late end of the program, seen only by the reviewer, is not explained.

M2, step 7 is accepted by the owner on 2027-01-01. The test [`subsystem7-fault`](../tests/native/subsystem7-fault/README.md) passed on the host. **A test server can receive a fault of a program with subsystem 7, let a handler run on
the thread that failed, and let the program go on.** SUA's way, the exception port, needs a privilege that the tested account does not have and LocalSystem normally has, so only its refusal was tested. A handler in the program works, but with a broken stack pointer
the server is not asked. A debugger works there too, but has other costs. No way is selected. The reviews found five points (M2-FAULT-01 to -05). All are corrected, and the last re-check closed them and recommended acceptance.

M2, step 8 is accepted by the owner on 2027-01-01. The first review confirmed the main finding and reported three points (M2-ENTRY-01 to -03). All are corrected, and the re-check closed them and recommended acceptance. The step only read code: how an unchanged Windows program could reach PIF. **No general way was found in `CreateProcess` of build 26300 to start PIF for a program with subsystem 7.** It refuses the program at the
first point where it looks at the subsystem. The places before it [go by the name or the kind of file](research/windows11/SUBSYSTEM-ENTRY.md#where-createprocess-starts-something-else). For an unchanged `CreateProcess` and a real POSIX image, the code shows only
candidates for single names: the registry value `Debugger`, and an app execution alias, which needs an installed package. Neither has started PIF. The shell has two places that do not depend on the name, but they serve only some starts through the shell. Nothing was tested.

M2, step 9 is accepted by the owner on 2027-01-01 as a research plan: the [plan for the registration test](research/windows11/REGISTRATION-TEST-PLAN.md). **Running it is not approved.** **The check for the plan corrected step 1. By the code of build 26300, the Session Manager ends a server from `Optional`
right after the wait for its registration has succeeded, and asks for a protected process for a server from `Required`.** So PIF is not expected to stay registered on this build (INFERRED). Whether it can is open until the test. The first review confirmed the reading.
All seven findings, M2-REG-01 to -07, are closed. Nothing was run. The final goal is unchanged.

Data model, group T1 of [ADR-001](decisions/ADR-001-DATA-MODEL.md#result-of-t1), is accepted by the owner on 2027-01-01. The reviews found gaps in the test (T1-01 to -08). The first seven are closed by Codex. T1-08, low, is corrected and was not checked again. The test [`lp64-boundary`](../tests/abi/lp64-boundary/README.md) passed on the host on 2027-01-01. **Code from the installed Clang 20.1.8 with a `long` of 8 bytes and code from MSVC
with a `long` of 4 exchange data correctly through an interface with fixed widths.** The target needs unwind tables to be turned on, and a stack helper that MSVC does not have. ADR-001 stays Proposed: C++, real programs and cost (T2 to T4) are open. The test does not use subsystem 7.

For group T2, C++ exceptions, there is a [plan](research/posix/CPP-EXCEPTIONS-TEST-PLAN.md) in four stages. It was reviewed, and T2-PLAN-01 to -05 are corrected. **Stage 1 is accepted by the owner on 2027-01-02. All seven findings about the reader, T2-S1-01 to -07, are closed: the [test](../tests/abi/lp64-exceptions/README.md) passed on the host on 2027-01-01.** It compiles, links with stubs and reads. Nothing that it builds is started, so no exception was run yet.
The tables are right, but only with the option `-fseh-exceptions` and the linker `lld-link -lldmingw`. The linker of MSVC refuses C++ objects with inline functions that need a table. `thread_local` is refused.

To ask how SUA x64 handled C++ exceptions, the test [`sua-cpp-exceptions`](../tests/compat/sua-cpp-exceptions/README.md) was written on 2027-01-02. The reviews found seven problems in its checks, T2-SUA-01 to -07. All are closed. The review of the full run found three in the wording, T2-SUA-08 to -10, and the review of the explanation three more, T2-SUA-11 to -13. They are corrected. **The run is accepted by the owner on 2027-01-02.** **The five controls ran twice on the VM and gave the predicted lines. The [second run](../tests/compat/sua-cpp-exceptions/README.md#second-run-the-controls) passed.** In the first one, six self-tests of the script did not fit SUA's `cc` and `sed`. `cc` adds `/EHsc` to every C++ source, so an ordinary SUA program has this model. The script is corrected and now uses only this model. **All cases then ran once, without and with `-O`, and both gave the same [answers](../tests/compat/sua-cpp-exceptions/README.md#full-run-the-answers).** After an exception that nobody catches, the program's terminate handler runs on the first thread. On a second thread, the worker's handler recorded nothing, and the parent saw signal 7. Without an own handler, on the first thread, the parent saw exit status 3. The [code of SUA](../tests/compat/sua-cpp-exceptions/README.md#why-the-two-threads-differ) gives a likely explanation of both (INFERRED). `catch(...)` does not catch a bad memory access. Three predictions were wrong.

## Next tasks

1. M2: the work is paused after step 9. The owner decides about the [registration test](research/windows11/REGISTRATION-TEST-PLAN.md), its machine and the downloads. M2 asks how
   Windows 11 can register PIF and start POSIX programs. The [direction](ROADMAP.md#direction-for-m2) keeps
   the native subsystem as the goal. The [M1 report](milestones/M1-REPORT.md#recommended-next-milestone) proposes the first probes.
2. Data model: T1 is accepted. Next in the order is T2, C++ exceptions. Stage 1 of the [plan](research/posix/CPP-EXCEPTIONS-TEST-PLAN.md) is accepted, and the work is paused before stage 2. Before stage 2 starts a program, the reader needs [two additions](research/posix/CPP-EXCEPTIONS-TEST-PLAN.md#result-of-stage-1). Stages 2 and 3 each need the approval of the owner. The [program for SUA](../tests/compat/sua-cpp-exceptions/README.md) ran completely on the VM. Its answers are in the plan. What PIF does in these cases is not decided. Separate and optional, for later: the models `none` and `EHa`. The data model (Q10) must be settled before M3
   fixes any public type.

## Check again after all milestones

The owner decided on 2027-01-01 to check these two limits again when all milestones are done. Neither blocks the present work.

| Limit | What is known | What to check |
| --- | --- | --- |
| **Late end of a test program** | In reviews of steps 5 to 7, a program sometimes did not end within 5 seconds. The cause is UNKNOWN. In step 7, the exit code was already right, and the program ended later. There the server had ended it, which is [asynchronous](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-terminateprocess) (documented). That allows a delay, but does not explain this one. Details: [step 5](../tests/native/subsystem7-interrupt/README.md#limits), [step 6](../tests/native/subsystem7-compute/README.md#limits), [step 7](../tests/native/subsystem7-fault/README.md#limits) | Run all tests with subsystem 7 again, also several at the same time and just after a build. Read the threads and times that the tests now print |
| **Exception port with system rights** | The server of SUA hears of faults through this port. An ordinary account may not set it (`0xC0000061`, tested). Whether it works for a server that runs as LocalSystem is UNKNOWN. See [tested faults](research/windows11/SUBSYSTEM-ENTRY.md#tested-faults) | Set the port from a server with the privilege, and repeat the faults of step 7. This needs the owner's approval. The study advises to do it earlier, before a way for faults is chosen |

## Blockers

None. Each new VM session needs the owner to type the password.

## Session log

### 2026-12-28

**Completed**

- M0.1: host, toolchains, repository, REA, IDA and the decompiler verified.
- M0.2: Windows 8, SUA, SDK, compilers and shells verified.
- M0.3: inventory run; 12 components copied to private storage and hash-checked.
- M0.4: the owner's sample and the POSIX probe built and run; x86 and x64 output recorded.
- M0.5: documentation and report written.

**Tests run**

- Inventory script: on the host in 64-bit and 32-bit PowerShell 5.1, then on the VM in PowerShell 3.0.
  It reported three unreadable files on the VM. The default name pattern was extended to include
  `suares.dll` after that run, which had used an equivalent pattern passed as a parameter.
- Probe version 2: x86 with VS 2012 and with `cc`, identical output; x64 with `cc`. No setup failures.
- Owner's `SuaPosixTest`: rebuilt from a copy for x86; passes.
- `sizeof(long)` on x64 with VS 2012, MSVC 14.44 and 14.51: 4 bytes, with and without `/Dlp64`.

**Failed experiments, and what they showed**

- Two SSH links that sent commands through standard input stalled. The host sent the data, but the VM
  never delivered it. Separate commands work.
- Probe version 1 reported `errno=0` for several failures. That was a probe bug, not SUA behaviour.
- Linking x64 by hand with `usr/lib/crt0.o` failed, because that file is x86. `cc -m amd64` works.
- `gcc` is not available: only part of its directory tree is installed.

**Not done**

- The C shell was not run. The owner's `SuaProbe` project, whose logged build failed, was not investigated.
- The component binaries have not been opened in IDA. That is M1 work.

### 2026-12-28, second session: M0 review corrections

**Completed.** All six findings confirmed and corrected. Files changed: the probe, its README, the inventory
script, and the architecture, component, question, reference and report documents. New: `run_probe.sh` and
`M0-RESPONSE.md`.

**Tests run**

- `run_probe.sh` on the VM: 30 checks pass. With an invalid compiler path it reports two failed builds and
  runs nothing. With the old probe it reports 18 failures, as it should.
- Inventory script: malformed and genuine images on the host in 64-bit and 32-bit PowerShell 5.1; full run on
  the VM with the default pattern, 12 components and unchanged totals.

**What went wrong**

- The first collision check passed with the old, defective probe. It had created only the new file names. Run
  a new regression test against the defect it is meant to catch.
- `diff` does not exist in this SUA installation. The script uses `cmp`.

### 2026-12-28, third session: data model and ABI

**Completed.** The ABI investigation requested by the owner. New: `tests/abi/`, `HISTORICAL-ABI.md`,
`DATA-MODEL.md` and `ADR-001-DATA-MODEL.md` (Proposed).

**Tests run**

- `run_abi_probe.sh` on the VM: five builds of the probe match their records, on x86 and x64.
- `Invoke-HostAbiProbe.ps1` on Windows 11: MSVC 14.51 for x64 and x86 match their records.
- Clang 20.1.8 front end: data model of four targets. No code was generated.

**What went wrong**

- The first library check expected SUA to write past a structure that is too small. It does not. The fields are
  misread instead, which the check with a file of known size shows.
- Toolset 14.44 has no x64 or x86 run-time libraries on the host, so the probe cannot be linked with it.

### 2026-12-28, fourth session: second review

**Completed.** ABI-01 to ABI-05 and INV-01 confirmed and corrected. New in `tests/abi/`: `abi_receiver.c`,
`abi_library.c` and `check_runner.sh`. The studies, ADR-001 and the M0 report now limit their claims to what was tested.

**Tests run**

- `run_abi_probe.sh` on the VM: eight builds, two listings and two C++ checks pass, `failures=0`.
- `check_runner.sh` on the VM: the runner rejects all six kinds of damaged evidence.
- `Invoke-HostAbiProbe.ps1`: complete pass. With damaged evidence it failed in four cases and reported one skip.
- Inventory: six malformed files reported and two genuine files counted, in 64-bit and 32-bit PowerShell 5.1. The
  full run on the VM gave the same result as before.

**What went wrong**

- In the first corrected version, the mismatched build silently lost a message written to `stderr`. The cause is a
  second mismatch: `FILE` has another size there. The probe no longer uses `FILE` objects.
- A runner that only looks for an expected failure also accepts unrelated failures. Check the exact reason, and add a
  control that must succeed.

### 2026-12-28, fifth session: `struct stat` addendum

**Completed.** [SUA-X64-STAT-LAYOUT.md](research/interix/SUA-X64-STAT-LAYOUT.md): a map of all 232 bytes, checked against the
SDK, a compiled program, the original library and live calls. No code, public header or decision was changed.

**Main findings**

- `stat`, `lstat` and `fstat` write 15 fields one by one. They never touch the gaps or the reserved array.
- Values that do not fit give no error: dates wrap from 2038, and block counts are wrong from
  4 GiB - 511 bytes.
- Ordinary programs call `PSXDLL.dll` directly, not through `PSXLIBC.DLL`.

**Tests run**

- Three jobs on the VM: 16 build variants, more than 30 objects, and a test with an inaccessible page. A script compared
  all recorded calls with the rules in the report: 395 checks, no mismatch.
- `psxdll.dll` read in REA with IDA and in `dumpbin`. The live files match the private copies.

**What went wrong**

- The C++ type check failed twice, because the function `stat` hides the structure of the same name. References to the
  members solved it.
- The first protected-page test could not map `/dev/zero`. Mapping an ordinary file works.

### 2026-12-28, sixth session: corrections to the `struct stat` addendum

**Completed.** STAT-01 to STAT-03 answered in the [response](reviews/M0-RESPONSE.md#stat-study). The observed behaviour is now
a [compatibility test](../tests/compat/sua-x64-stat/README.md). No runtime code, public header or decision was changed.

**Main findings**

- The block count first wraps at 4 GiB - 511 bytes, now measured. It also does so for files that are not sparse.
- `st_ctime` wraps like the other two times.
- Shared C library builds, made with `cc -B dll`, call through `PSXLIBC.DLL` and give the same results.
- SUA's `EFAULT` behaviour does not conflict with ADR-001, which has no rule for invalid memory.

**Tests run.** One complete run on the VM: 968 single calls and 372 protected-page calls in two builds. 3713 checks passed.
The checker rejected 20 damaged logs.

**Lessons**

- Mark a calculated limit as calculated until both sides of it have been measured.
- Test a checker with damaged input. The first draft accepted a damaged log, because it tolerated a few missing bytes.

### 2026-12-28, seventh session: ABI-06 and ABI-07

**Completed.** Both ABI runners now check listings byte by byte, and the Windows runner checks the compiler version. New:
`check_listing.awk` and `Test-HostAbiRunner.ps1`. No measurement, fixture or decision was changed.

**Tests run**

- Windows, PowerShell 7 and 5.1: the runner passes, and its self-test ends with `failures=0`. The self-test covers 58 cut
  listings and 50 listings with one line removed, for x64 and x86.
- SUA on the VM: the runner passes with `failures=0 changed_observations=0`, and its self-test with `failures=0`. The
  self-test covers eight damaged runs, 117 cut listings and 109 listings with one line removed.

**Lesson.** Weaken the checker on purpose to test its self-test. One of four weakened runners passed at first, because
every case for that rule also broke another rule. The fourth review then found two more damaged listings that pass.

### 2026-12-28, eighth session: rest of ABI-06

**Completed.** Both ABI runners now reject bare bytes in place of instructions and missing operands. They also compare the
listing with a second one that has no bytes. No measurement, fixture or decision was changed.

**Tests run**

- Windows, PowerShell 7 and 5.1: the runner passes, and its self-test ends with `failures=0` in about a minute.
- SUA on the VM: the runner passes with `failures=0 changed_observations=0`, and its self-test with `failures=0`. It
  damaged the two listings in 368 ways, one line at a time.
- Five rules switched off, one at a time, in copies of both checkers: both self-tests noticed every one.

**Lesson.** Switch off the rules of a checker one at a time. That showed one rule without a test of its own. A damaged
test case can also fail for the wrong reason: one edit removed the function names along with the instructions.

### 2026-12-29: fifth review and acceptance of M0

**Completed.** Codex verified ABI-06, and the owner accepted M0. The README of the ABI tests now states what
the listing checks can miss. Only documentation was changed, so no tests were run again.

**Lesson.** Two outputs of the same tool check each other only as long as they are not damaged in the same way.

### 2026-12-29, second session: M1 step 1, the kernel driver

**Completed.** All of `psxdrv.sys` read, and its use in the server and the client DLL. New: `DEPENDENCIES.md` and
`tests/compat/sua-open-file-state/`. No runtime code, public header or decision was changed.

**Tests run**

- `sua-open-file-state` on the VM: `failures=0` on x64 and x86. A copy with one wrong expected line gave `failures=2`.
- Opening `\Device\PsxDrv` from an administrator's program: access denied. `\Device\Null` as a control: opened.

**What went wrong**

- The first timing runs lasted only one or two ticks of the VM's 16 ms clock and were useless. Runs must last many ticks.

**Lesson.** Predict results from the code before running a test. The `F_SETFL` error was first seen in the code, then
confirmed with two controls.

### 2026-12-29, third session: review of step 1, and M1 step 2

**Completed.** M1-DRV-01 to M1-DRV-05 corrected. The shared test code moved to `tests/compat/lib/`. The message protocol and
`fork()` read at both ends. New: `PROCESS-MODEL.md`, `tests/compat/sua-fork/`. No runtime code, public header or decision was
changed.

**Tests run**

- `sua-open-file-state` with the new runner: `failures=0`, 43 observations each. Four broken copies of the job: exit code 1.
- `sua-fork`: passed, 14 observations inside and 13 outside, on x64 and x86. Two controls failed as they should.

**What went wrong**

- One prediction was wrong. An invalid buffer below 2048 bytes was expected to kill the program, but gives `EFAULT`. The
  client copies inside an exception handler, which the decompiler does not show.
- In SUA's `ksh`, `stop` is a predefined alias. `diff` is not installed. `psxrun.exe` starts a shell without a path.

**Lesson.** Decompiler output hides exception handlers. Check the handler tables of a function before predicting a crash.

### 2026-12-29, fourth session: review of M1 step 2

**Completed.** The seven findings of Codex's review corrected. Changed: `tests/compat/sua-fork/`, `PROCESS-MODEL.md`,
`DEPENDENCIES.md`, `M1-RESPONSE.md`. No runtime code, public header or decision was changed.

**Tests run**

- `sua-fork`: passed, 14 observations inside and 15 outside, on x64 and x86. Five broken copies of the job: exit code 1.
- Its observer on the host, with made-up data: 2 good and 12 wrong views, 1 good and 3 wrong port lists, all judged correctly.
- `sua-open-file-state`: passed again, 43 observations each.

**What went wrong**

- The old `sua-fork` ignored how its 40 children ended, and looked at the handles of only one of them.
- The published time ratio came from two selected runs. Later runs had outliers, and the table was not updated.

**Lessons.** A test must check every process it starts. A published range needs a rule for which runs count, and that rule must be
applied again after each new run.

### 2026-12-29, fifth session: second review of M1 step 2

**Completed.** M1-FORK-05, M1-FORK-06 and M1-DRV-07 corrected. Changed: `tests/compat/sua-fork/`, `PROCESS-MODEL.md`,
`DEPENDENCIES.md`, `M1-RESPONSE.md`. No runtime code, public header or decision was changed.

**Tests run**

- `sua-fork`: passed twice, 14 observations inside and 17 outside, on x64 and x86. Seven broken copies of the job: exit code 1.
- Its observer on the host, with made-up data, in PowerShell 5.1 and 7: all good and wrong cases judged correctly.
- `sua-open-file-state` was not changed and not run again.

**What went wrong**

- The observer compared totals, so two wrong processes could cancel out. It also accepted a sample without a server.

**Lesson.** Check each process against its own expected value. A missing measurement must fail, not count as zero.

### 2026-12-29, sixth session: acceptance of M1 step 2

**Completed.** Codex recommended accepting step 2, and the owner accepted it. M1-FORK-07 corrected in `tests/compat/sua-fork/`.

**Tests run.** The observer on the host, with made-up data, in PowerShell 5.1 and 7: 3 good and 22 wrong views, all judged correctly.
The job with this last change ran on the VM in the next session.

### 2026-12-29, seventh session: M1 step 3

**Completed.** Both client DLLs compared, all exported functions classified, the server's request table matched with the client.
New: `RUNTIME.md`, `tests/compat/sua-call-route/`. No runtime code, public header or decision was changed.

**Tests run**

- `sua-call-route`: passed twice, 48 cases on x64 and x86. Three broken copies of the job: exit code 1.
- `sua-fork` with the correction of M1-FORK-07: passed. Three broken copies: exit code 1.
- The SUA installer on the VM was read in memory, without unpacking or installing it.

**What went wrong**

- The script that classified the functions did not follow calls through pointers, so `access` was placed wrongly. The test found it.
- It also hid the request that `sem_wait` and three other waiting functions always send. Reading the code found that.
- `access("/dev/null")` was predicted without reading the code for that case, and the prediction was wrong.

**Lesson.** A call graph is incomplete until its indirect calls are listed. Check a classification with a test that can disagree.

### 2026-12-30, eighth session: reviews of M1 step 3

**Completed.** Eight findings from two Codex reviews corrected: three in the observer of `sua-call-route`, five in the text. See
[M1-RESPONSE.md](reviews/M1-RESPONSE.md#step-3-first-review). No runtime code, public header or decision was changed.

**Tests run**

- `sua-call-route`: the present form passed twice on the VM. Nine broken copies: exit code 1.
- The observer on the host, with made-up data, in PowerShell 5.1 and 7: 47 checks passed.

**Lesson.** A test must not accept its own error value as an expected result. A published limit must name the runs it comes from.

### 2026-12-31, ninth session: M1 step 4

**Completed.** Signals, `exec`, exit, sessions and terminals read at both ends in the code and tested. New:
`tests/compat/sua-process-life/`, four sections in `PROCESS-MODEL.md`, one in `DEPENDENCIES.md`. No runtime code, public header or
decision was changed.

**Tests run**

- `sua-process-life`: the form of that session passed twice on the VM, with 61 observations inside programs and 16 lines from outside,
  on x64 and x86. Four broken copies: exit code 1. The next session replaced this form.
- The comparison functions of the observer, with damaged lists, on the host.

**What went wrong**

- Four predictions from the code were wrong. The test's [page](../tests/compat/sua-process-life/README.md#predictions-that-were-wrong)
  lists them with the reasons.
- The observer told two threads apart by their start time, which can be equal. The program now reports its thread ID.
- `ping.exe` was not found, because SUA is case-sensitive and the file is `PING.EXE`. That job left one test file on the VM, which was removed.

**Lesson.** If a measurement changes between two runs, check the measurement before changing the expected value.

### 2026-12-31, tenth session: first review of M1 step 4

**Completed.** Five findings from Codex corrected in `sua-process-life`, `PROCESS-MODEL.md` and `DEPENDENCIES.md`. See
[M1-RESPONSE.md](reviews/M1-RESPONSE.md#step-4-first-review). No runtime code, public header or decision was changed.

**Tests run**

- `sua-process-life`: the present form passed twice on the VM, with 66 observations inside programs and 22 lines from outside, on x64
  and x86. Eight broken copies: exit code 1.
- The identity checks and the comparison on the host, in PowerShell 5.1 and 7, also with each identity check removed.

**What went wrong**

- The observer could have ended a strange process with the same file name as the test process.
- The number of handled signals was printed but not compared.
- Some results were called tested although the test covered only a part of the statement.

**Lesson.** Before a test ends a process, it must prove that the process is its own. A printed number is not a check.

### 2026-12-31, eleventh session: second review of M1 step 4

**Completed.** The shared test runner cleans up after failed jobs, and `callroute` no longer waits without a limit. See
[M1-RESPONSE.md](reviews/M1-RESPONSE.md#step-4-second-review). No runtime code, public header or decision was changed.

**Tests run on the VM**

- `sua-process-life`, `sua-call-route`, `sua-fork` and `sua-open-file-state` with the new runner: all passed.
- Three jobs that fail on purpose: exit code 1, and each removed its own directory.

**Lesson.** Cleanup has to be tested with a job that fails, not only with one that passes. Hand over a text for review only when it is finished.

### 2026-12-31, twelfth session: last step of M1

**Completed.** `M1-REPORT.md`, new sections in `DEPENDENCIES.md`, the launch from Windows in `PROCESS-MODEL.md`, boundaries and call paths in
`ARCHITECTURE.md`, and the new test `sua-launch`. `smss.exe`, `kernel32.dll` and `KernelBase.dll` of Windows 8 were copied to private storage and
hash-checked. Two files of the Windows 11 host were read from private copies. No setting was changed on either machine. No runtime code, public header or
decision was changed.

**Tests run on the VM**

- `sua-launch`: the present form passed twice, with 38 lines from outside for each of x64 and x86. Five broken copies of an earlier form: exit
  code 1.

**What went wrong**

- The first run called `psxrun.exe` without `-u`. It took the POSIX path for a Windows path and started nothing. That job could not remove its
  empty directory, which was removed afterwards.
- "Made by a process that has ended" was true but said too little. The observer now recognizes the process that the caller got.

**Lesson.** Check early whether today's Windows still contains the other half of an interface. The export of a function says nothing about it.

### 2026-12-31, thirteenth session: first review of the last step of M1

**Completed.** Five findings from Codex corrected in `sua-launch`, `PROCESS-MODEL.md`, `DEPENDENCIES.md`, `ARCHITECTURE.md` and the M1 report. See
[M1-RESPONSE.md](reviews/M1-RESPONSE.md#last-step-first-review). No runtime code, public header or decision was changed.

**Tests run on the VM**

- `sua-launch`: the present form passed twice on x64 and x86. Six broken copies: exit code 1. Two copies with the old wait code show the defect
  that the review found.

**Lesson.** Name what was measured, not what it seems to mean: a recorded parent is not a creator, and a wait that did not succeed is not a
running process.

### 2026-12-31, fourteenth session: acceptance of M1

**Completed.** Codex closed the five findings of the last step and recommended accepting M1. Its note on the version number of `smss.exe` is
[corrected](reviews/M1-RESPONSE.md#last-step-re-check). The owner accepted M1. Only documents changed, so no VM test was run again.

### 2026-12-31, fifteenth session: M2, step 1

**Completed.** The study [SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md). Private copies of `ntdll.dll` and `ntoskrnl.exe` of the host were read,
with names from Microsoft's symbol server. The ROADMAP now has a direction for M2. Nothing was started and no setting was changed. No runtime code, public
header or decision was changed.

**What went wrong.** The first draft called `psxss.exe` a native program. Its header says subsystem 2. The draft also said that the kernel never compares the
subsystem number. It does so once, for standard handles. The review found that the text stated the registration as a fact, although only code was read.

**Lesson.** Check each statement about the original against its file, also when it seems obvious.

### 2026-12-31, sixteenth session: M2, step 2

**Completed.** New: `tests/native/subsystem7-launch/`. It starts tiny programs with `CreateProcess` and with a native call. The results are in
[SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#tested-start). No setting, runtime code, public header or decision was changed.

**Tests.** Each form that is described as passed did so in every complete run. The present form passed three times, once in
Windows PowerShell 5.1. The new `Test-LaunchRunner.ps1` runs seven broken copies, and each failed for the right reason. No process was left.

**What went wrong.** The first run failed: the programs with subsystem 7 ended with `0xC000007B`. The reading of step 1 had missed a rule in `ntdll.dll` about
security cookies. The first guess at the cause, the required Windows version, was wrong too. Changing one header field at a time found the real one.

**Lesson.** "No obstacle found" in code is not a test. When a new program type fails, first check whether an ordinary one with the same header fails too.
Results of one-time copies belong in the test before the text relies on them. A test has to check its own inputs: the headers were printed, not compared.

### 2026-12-31, seventeenth session: M2, step 3

**Completed.** The owner accepted step 2. New: `tests/native/subsystem7-handoff/`, with the results in [SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#tested-handoff).
The script `Test-LaunchRunner.ps1` of step 2 now ends with exit code 0 when it passes. No setting, runtime code, public header or decision was changed.

**Tests.** The first complete run passed with values that were written down before it. The present form passed in PowerShell 7 and in Windows PowerShell 5.1. Twelve
broken copies failed for the right reason. No process was left.

**What went wrong.** Windows Terminal showed the owner an error, `0x800700e8`. One broken copy was a console program, started without a word about its console.
Windows opened a terminal for each start, but the program had already ended. The test of step 2 did this once in each run. Both are corrected: during a run of
both suites, no console or terminal was started by the tests.

**Review.** Two findings, both corrected. M2-HANDOFF-01: the handles were first counted after the first launch, so a handle left open there was not noticed. They are
now counted before it. M2-HANDOFF-02: the server took every failed read for a closed pipe. It now accepts only that one error, within a time limit.

**Lessons.** Take a starting value before the first action, not after it, and measure what Windows itself adds. An error is a good end only if it is the expected one.
A line about a failure needs enough detail to tell it from another one: "wrote nothing" was also true for a crash. A test on the owner's computer also
has to be checked for what it shows on the screen.

### 2026-12-31, eighteenth session: M2, step 4

**Completed.** The owner accepted step 3, and it was pushed. New: `tests/native/subsystem7-fork/`, with the results in
[SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#tested-fork). No setting, runtime code, public header or decision was changed.

**Tests.** The first complete run passed with values that were written down before it, in PowerShell 7 and later in Windows PowerShell 5.1. Ten more runs gave the same lines.
Thirteen broken copies failed for the right reason. No process was left, and no window opened.

**What went wrong.** Two broken copies failed at first for another reason than expected, because their result depended on which process was faster. They now fail in the
same way each time. One of them showed why SUA starts the child suspended.

**Review.** M2-FORK-01, corrected: the test said that the parent ended first, but it only saw that both ended. Now the child gets a new number after the test has seen
the end of the parent.

**Lessons.** A test of "separate" needs an opposite case. The block that is shared on purpose shows that the method would notice shared memory. A statement about an order
needs a step that is only possible in that order. Two end states do not show it.

### 2026-12-31, nineteenth session: M2, step 5

**Completed.** The owner accepted step 4, and it was pushed. New: `tests/native/subsystem7-interrupt/`, with the results in
[SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#tested-interruption). No setting, runtime code, public header or decision was changed.

**Tests.** The present form passed in PowerShell 7 and in Windows PowerShell 5.1, and 89 overlapping runs gave the same lines. Thirteen broken copies failed for the right
reason. No process was left, and no terminal window opened.

**What went wrong.** Two predictions. In the first form, one case disturbed the next one: an alert was left over. The test now checks after every case what the next wait
does. When the event and the interruption arrive together, the interruption wins, not the event.

**Review.** M2-INT-01, corrected and closed by the re-check: a handler that ran only at the next wait was counted but not checked, and two wrong programs passed. Open: two overlapping runs of the
earlier form failed at the end of the program for the reviewer. This could not be repeated. The test now prints more if it happens.
The re-check also corrected a statement about the registers: the test compares 18 of them, but not the stack pointer.

**Lessons.** A report that is read has to be checked, wherever it arrives. Check not only the result of a case but also the state that it leaves. The disturbance between two cases was the most useful finding of this step.

### 2027-01-01, twentieth session: M2, step 6

**Completed.** The owner accepted step 5, and it was pushed (`1f700cc`). New: `tests/native/subsystem7-compute/`, with the results in
[SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#tested-interruption-of-a-thread-that-computes). No setting, runtime code, public header or decision was changed.

**Tests.** The first run of each of the four forms passed, and all values had been written down before it. The present form also passed in Windows PowerShell 5.1, and in 36 runs, three at a time, each with a
new build. 31 changed copies failed for the right reason. No process was left.

**What went wrong.** In the first run of the changed copies, two were reported as wrong. The test had rejected them, but it had stopped itself, and the list named the other kind of failure.
The list is corrected. The test itself was not changed for it.

**Review.** Six findings in three reviews. All are corrected, but the cause of M2-COMP-02 is unknown. M2-COMP-01: a program that made one system call and then only counted passed. Each call now releases a semaphore that the test reads. M2-COMP-02: for the reviewer, three
programs did not end within 5 seconds. This is the second time, and it could not be repeated. Their exit codes show that they had asked Windows to end them (INFERRED). The test now prints more. M2-COMP-03: `RCX` is not checked,
so "all registers" was too much. M2-COMP-04: the link between an interruption and a wrong result was inferred. The first
correction only counted, and a wrong result of the next call still passed. Now each wrong result has to belong to the call that was interrupted. M2-COMP-05, from the second review: reports of a special APC handler about wrong results
were read but not checked. They are now checked each time. M2-COMP-06, from the third review: a thread that stopped after the last interruption passed, because the test trusted an old step number from the
handler. A search for the same gap found it in the case of the computing thread too. Now the test takes its own sample after each handler and waits for new work after it.

**Lessons.** The program under test should report what it finds, and the test should decide. A judgement made in the program, or a check made for only one of two ways, was the gap in every finding about the system calls.
To show that something goes on after an event, take the sample after the event. And when a review finds a gap, look for the same gap in the other cases at once.
A counter of the program under test proves nothing about what it counts. Use something that the test can see from outside. The same step also answered a question that was only inferred: the effect of a call stays.
The strange result `0x4` of step 5 was a hint about all system calls, not only waits. An odd value in one test is worth a prediction in the next.

### 2027-01-01, twenty-first session: M2, step 7

**Completed.** The owner accepted step 6, and it was pushed (`47bfdab`). New: `tests/native/subsystem7-fault/`, with the results in
[SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#tested-faults). No setting, runtime code, public header or decision was changed.

**Tests.** The present form passed in PowerShell 7 and in Windows PowerShell 5.1, and in 30 runs, three at a time, each with a new build. 38 changed copies failed for the right reason, and two without a defect passed with their own
expected output. No process was left.

**What went wrong.** The first run failed. Between its two reports of a fault, Windows reported a breakpoint of `ntdll.dll`, which the test took for the fault. The code of `ntdll.dll` that I had read before shows it, but I had not
drawn the conclusion. My first text also said that the kernel stops the whole program for an exception port. The code says otherwise, and the text is corrected. In the first run of the changed copies, three ended in another way than expected. Two were errors in the list and in a message of the test. The third was a result: a program that gives a fault back to Windows itself damages
three registers that the debugger reads.

**First review.** Three findings, all corrected. M2-FAULT-01: a copy without a defect, with its own last handler, was checked only in some lines, so a defect in it passed. It now has its own complete expected output. A search for the same gap found
it in the copy `handler-without-vectors` of step 6, which is corrected too, and in the copy for `NtRaiseException`. M2-FAULT-02: as debugger, the test checked the stack pointer only for one broken value. It now compares it, and `RCX`, with the
value at the fault, and names each wrong register. M2-FAULT-03: two sentences said more than was known, about who has the privilege and whether a handler ran. The late end of a program was seen again by the reviewer. The two copies that ran
at the same time were slow too, so the delay is probably not in the program (INFERRED). The cause is UNKNOWN.

**Second review.** One finding, corrected. M2-FAULT-04: the copy for `NtRaiseException` expects wrong registers, and the test printed only one `WRONG` for everything after the fault. So one more wrong register was accepted. The test now names each
wrong register, compares it also with what the server read at the fault, and prints the count of the handler and the memory separately. Five new copies check this. The same gap was in the accepted test of step 6, in its normal output: `OTHER` stood for 16 upper halves of vector
registers, so a program that kept one of them was accepted. It now counts them. The result of step 6 stays: all 16 are lost. Two predictions for changed copies were wrong. One was an error in the list. The other is an observation without a known cause, in the README.

**Third review.** It closed M2-FAULT-04 and recommended acceptance. One minor finding, corrected. M2-FAULT-05: the pattern for the copy `vectors-not-saved` had a `*`, so another wrong register beside the expected ones was not seen. The pattern now names each register that is
allowed, and every fault of this copy has to match it. A new copy with one wrong `R9` checks this. Its first run also showed that `xmm0` to `xmm5` are sometimes wrong there. I had written too early that they are always right.

**Accepted.** The last re-check closed M2-FAULT-05, and the owner accepted step 7.

**Lessons.** An expected error must be as exact as an expected success. One word for several facts hides the second error. A copy that has to work needs a complete expected output, like the test itself. Check each sentence about code against the code again after writing it. This also led to the last handler, a better place for a handler in the program. When something unexpected arrives, print what it is before changing the test. A wrong prediction about a changed copy can be a finding, so explain it before correcting the list.

### 2027-01-01, twenty-second session: M2, step 8

**Completed.** The owner accepted step 7, and it was pushed (`44c9aaf`). Step 8 read the code of Windows 11 behind `CreateProcess`, the shell and the command prompt, and compared `CreateProcess` with Windows 8. The results are in
[SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#ways-to-start-a-posix-program), with four new ways in the table. No program was started, and no setting, test, runtime code, public header or decision was changed.

**Tests.** None. This step is static. The refusal, the order around it, the skipped registry entry and the command that the `Debugger` value passes were checked in the assembly code.

**Predictions.** Six were written before reading. Four held. One held in part: 16-bit programs go through a list that compares product data, not fixed names. One was wrong: the compatibility database is asked after the check of the subsystem, not before, so it never sees such a program. Two findings were not predicted: the error handlers of the shell, and that Windows 8
reads the path of its starter from the registry.

**Review.** Codex confirmed the main finding and the hashes, and reported three points. All were checked against the listings and are right. M2-ENTRY-01: ways 3 and 7 are now called candidates in every place, and way 7 names its package, the enabled alias and the folder of the user. M2-ENTRY-02: "every caller" is gone, and the batch file is a way of its own, number 10.
M2-ENTRY-03: the text on hooks now names the policy, the flag and the hook that ends the search. Found while correcting: the text on error handlers was too general in the same way, and the batch file needs its extension in the request. The next step now puts the registration first, as Codex advised. The two limits of step 7 are [noted](#check-again-after-all-milestones) for the end.

**Re-check.** Codex closed all three points and recommended accepting step 8. It found one sentence on batch files too broad: which file a name without an extension means depends on whether the caller supplies `lpApplicationName`. It is corrected.

**Accepted.** The owner accepted step 8. The registration test is not started. It needs a separate approval.

**Lesson.** "Present in the code" is not "works". Write *candidate* until a program has shown it, and use the same word in the table, the summary and the open points.

**Open.** Whether a server registers, and whether the `Debugger` value works for subsystem 7. Both need a disposable Windows 11 machine and the owner's approval.

### 2027-01-01, twenty-third session: M2, step 9

**Completed.** Step 8 was pushed (`ff7e366`). The owner asked for the registration test, its plan and the choices for the data model tests. The plan is in [REGISTRATION-TEST-PLAN.md](research/windows11/REGISTRATION-TEST-PLAN.md), and the order of the
data model tests in [ADR-001](decisions/ADR-001-DATA-MODEL.md#proposed-order-of-the-tests), which stays Proposed.

**Main finding (static).** While the predictions were written, the code after a successful registration was read for the first time. In `Optional`, it ends the server and removes the record. Windows 8 keeps the server at this place. In `Required`, the
server is started as a protected process. Both were checked in the assembly code, and the jump and the called function also directly in the bytes of the file. [SUBSYSTEM-ENTRY.md](research/windows11/SUBSYSTEM-ENTRY.md#registration) is corrected.

**Tests.** None. No setting was changed, no machine was made, and nothing was downloaded. Clang was only asked for its version and its built-in macros.

**Lesson.** Read a path to its end, also the part after the success. "The steps to register are there" hid what follows them. Writing exact predictions for a test found this before the test did.

**Open.** Everything in the plan, above all whether the machine will have the same `smss.exe`.

### 2027-01-01, twenty-fourth session: M2, step 9, first review

**Result of the review.** The reading of the code is confirmed. The plan went back with five findings. All five were checked against the code and accepted:

| Finding | Correction |
| --- | --- |
| M2-REG-01, high: the observer could miss a server that ends at once | It now records the kernel's own start and end events. Two controls of 20 trials each have to pass before the main case. A trial with a gap is inconclusive |
| M2-REG-02, high: the signs did not prove a registration | Five points are scored separately. "Registered and kept" needs a later handoff. New case R11: a callback that fails |
| M2-REG-03, high: runs on the host, hidden setup, no stop rule | Programs are only built on the host. The scheduled task is in the approval list. Rules say when to stop |
| M2-REG-04, medium: C3 cannot stand for `Required` | Said clearly. Error 577 is only a prediction |
| M2-REG-05, medium: cases R5, R7, R9 and R10, starting states | Each case names its requester and session, each variant its own name, each repetition its starting state |

**Found while checking (static, assembly code).** After a failed callback, the Session Manager goes on exactly as after a good one. And the handle that it closes twice can have been given to something else in between (INFERRED), so each main trial needs a new start of Windows. The plan had called this harmless.

**Matching Windows.** The host's build 26300.10253 is the latest public build of version 26H2 on Microsoft's pages. Nothing was downloaded.

**ADR-001.** A single failure in T1 is a result about one Clang target. It does not reject LP64 by itself.

**Tests.** None. No setting was changed.

**Lesson.** Before a sign is used in a test, ask which wrong case would give the same sign, and add that case as a control.

**Second review.** M2-REG-01 to -05 are closed, and the five scored points and the approval list are confirmed. Two findings were checked and accepted:

- **M2-REG-06, high.** The plan called a server that still exists at the reply unexpected. But the Session Manager replies after it has asked for the end (static), and such a request returns before the process is gone (documented). The plan now records the order of events and allows 5 seconds. A handoff
  that reaches the server proves only that moment. Its later end is reported separately.
- **M2-REG-07, medium.** A refused start and a missing event are now two results. R3 now says that it can miss a server that started and ended while Windows started.

Nothing was run.

**Third review.** M2-REG-06 and -07 are closed. One wording correction is worked in: the results table now has the same exception as the stop rule for a caller that Windows does not record.

**Lesson.** A result table needs a row for each order in which the events can come, not only for each final state.

### 2027-01-01, twenty-fifth session: data model, group T1

**Completed.** Step 9 was pushed (`9d95500`). The owner approved T1 with the installed Clang. It works as it is, so nothing was installed or removed. New: the test [`lp64-boundary`](../tests/abi/lp64-boundary/README.md) and its
[result in ADR-001](decisions/ADR-001-DATA-MODEL.md#result-of-t1), which stays Proposed.

**Tests run**

- `Invoke-BoundaryTest.ps1`: passed in PowerShell 7 and in Windows PowerShell 5.1. Four runs each: without and with optimization, the application linked in and in a DLL.
- `Test-BoundaryRunner.ps1`: passed. 21 broken copies were rejected for the right reason.
- By hand in `cdb`: a stop in the LP64 code, its source lines, its values with 8 bytes, and the stack through both sides.
- The older host tests again: `Invoke-HostAbiProbe.ps1` and all six tests with subsystem 7 passed. The programs with subsystem 7 all ended in time.

**What went wrong**

- The first complete run passed, but two cases proved too little. With optimization, Clang had combined the values before the call, so only 3 of 18 registers were in use, and it had removed the large stack frame. Both are stronger now, and the runner checks that the compiler has built what they need.
- My build script went on after a failed command. It now stops, and a copy that does not compile checks this.

**Lesson.** A test of a compiler has to be read in its output. Correct lines do not show that the optimized code still does what the source says.

**Open.** T2 to T4. A C library, start code and subsystem 7 on the LP64 side.

**First review.** Codex reproduced the result and found five wrong programs that passed, and undefined behaviour in the test. All were reproduced before the correction, and all are right:

| Finding | Correction |
| --- | --- |
| T1-01, high: a change before the refusal was not seen, because the value was already there | Every refused value differs from what the receiver has. The test stops if it does not |
| T1-02, medium: a side could reuse the result of the other | Both results get wrong values before each call |
| T1-03, medium: the length of a name in the application was not checked | It is compared, and names of 0 and 64 bytes were added |
| T1-04, medium: only the application got a size that is too large | One list of bad data goes to both receivers. A size of 0 has to be accepted |
| T1-05, medium: repeated arguments had the same values | Each argument has its own value |
| T1-06, medium: signed overflow, and calls through wrong function types | Unsigned arithmetic. Assembler code fills the upper bits |

**Found while correcting.** A side that called itself, a callback that was not called, and shared code built by the wrong compiler would also have passed. 256 generated programs with one small change each then showed one more gap, a name with one byte too many. All are closed and have broken copies, now 36. The checker takes about 35 seconds
in place of four minutes: `Start-Process` needed more than a second for each start.

**Tests run.** The test passed in PowerShell 7 and 5.1, in all four forms. The checker passed with all 36 broken copies. The older host tests passed again: the ABI probe and all six tests with subsystem 7. A build of the Clang side that stops at undefined behaviour passed.

**Lesson.** Changing one line at a time by a script finds gaps that a list made by hand does not. Do this before a review when a test runs in seconds. Input data of a test need different values in every place.

**Second review.** T1-01 to -06 are closed. Codex found one more gap and two statements in the README that said too much. All were reproduced with the old test:

| Finding | Correction |
| --- | --- |
| T1-07, medium: the highest bit of `mode`, lost in the backend when sending or in the application when receiving, was not seen | 1000 sets of random values in each direction, and two bit patterns in the fixed cases |
| A zero byte written after a short name was not seen | The rest of the room has to stay as it was. The first name fills it. Each length from 0 to 64 is tried |
| The runner looked for the 18 registers in the whole listing | It looks only at `hold`, which saves all 18. An old broken copy had "used" 6, but 5 of them in other functions |
| ADR-001 said more about errors than was tested | It names the tested inputs and the comparison with the copies |

**Found while correcting.** `mode` was one case of a wider gap: many bits were the same in all good data. A build in which one bit can be forced to 0 or 1 showed 713 of 3392 such faults that the test missed, also in the nanoseconds, the versions, the reserved members and the length of a name. Now 202 are left,
all in senders and in bits that are the same in every valid message. Ten broken copies are new, now 46. The old test had accepted all ten.

**Tests run.** The test passed in PowerShell 7 and 5.1, the checker with all 46 broken copies, and the build that stops at undefined behaviour. The ABI probe and all six tests with subsystem 7 passed again.

**Lesson.** Changing the code is not enough to look for gaps. The data need the same: every bit that can be used has to be 0 once and 1 once.

**Third review.** T1-07 is closed. Codex recommends accepting T1 and keeping ADR-001 Proposed. One finding is new, and was reproduced:

| Finding | Correction |
| --- | --- |
| T1-08, low: the backend with 32-bit seconds got only the two limits as good data, so a wrong lowest bit in the first time was not seen | 42 s with 43 s, the limits in both places and 1000 random pairs. Both stored values are compared |

**Found while correcting.** My fault build had left this receiver out. With it, the old test missed 190 of 384 more faults, also in the check of the range: a check of only the lower 40 bits passed. Now each wrong bit from 31 to 63 is tried, and none of the 384 is missed. In all, 202 of 3776 are left, the same as before.
Four broken copies are new, now 50. The old test had accepted three of them.

**Tests run.** The test passed in PowerShell 7 and 5.1, the checker with all 50 broken copies, and the build that stops at undefined behaviour. The ABI probe and all six tests with subsystem 7 passed again.

**Lesson.** A search for gaps has to cover every receiver of the test. List them first.

**Accepted.** The owner accepted T1 on 2027-01-01 and asked for a study of T2 without tests. ADR-001 stays Proposed.

### 2027-01-01, twenty-sixth session: plan for group T2

**Completed.** T1 was pushed (`de73d8b`). On the owner's request, C++ exceptions were studied by reading, and a [plan for T2](research/posix/CPP-EXCEPTIONS-TEST-PLAN.md) was written. Nothing was compiled, run, downloaded or installed.

**Found in the public source of LLVM 20.1.8 and in Microsoft's documents**

- By default, this target names a personality function that does not fit the tables of Windows. The option `-fseh-exceptions` should correct it.
- An exception that nobody catches needs a last handler at the start of each thread. Without it, Windows ends the program before `std::terminate` is called.
- A C++ exception is also a Windows exception. A handler or a debugger that receives faults for PIF has to let it pass.
- The libraries of LLVM cannot be built for the LP64 side now. So the plan uses a small run-time library, written for the test.

**Open.** The plan has three stages for approval now: compile and read, exceptions on the LP64 side, and the boundary. A fourth one, with subsystem 7, needs its own approval. A short C++ program on SUA could show the original behaviour.

### 2027-01-01, twenty-seventh session: corrected plan and stage 1 of T2

**Completed.** Codex reviewed the plan and recommended stage 1 only; the owner agreed and asked to go slowly. All five findings were correct. The plan now has a clear stop after stage 1, a proof for each call of `terminate`, two cases for types in DLLs, results on both sides of the boundary, and claims only about the library that was read.
What C++ requires and what SUA did are in separate columns. Then stage 1 was done with the new test `lp64-exceptions`.

**Found**

- The linker of MSVC refuses objects with inline functions that need a table. The linker of LLVM accepts them, but drops their tables without a warning, unless `-lldmingw` is given.
- LLVM 20 has a defect in the names of these sections for this target. It can leave an entry for a removed function in the table. With a function above 4096 bytes, this entry covers real code.
- Two private classes with the same spelling in two DLLs have the same type name. A library that compares only names would mix them up.
- `-femulated-tls` is already the default for this target and does not help `thread_local`.

**First review of stage 1 (T2-S1-01 to -04).** All four findings were reproduced before anything was changed: the reader passed three damaged files and ran forever on a fourth. The cause was one weakness: it hardly compared the tables with the code. Now the instructions decide what has to be there. The handler is checked for each call, the whole range of each entry, the unwind codes, the landing pads, and both DLLs.
Each finding has a permanent broken copy. One older copy did not do what its name said and is corrected.

**Second review of stage 1 (T2-S1-05 and -06).** Codex closed the first four for their original cases, and found three kinds of damaged files that still passed: an address correction for a zero or a second one for a type, the entry at address 0 behind another one, and this entry with the data of another function. All were reproduced at both levels before the change.
Two more gaps of the same kind were found while checking: nobody read the records that describe the types, and the operators of PowerShell 7 ignore control characters, so two different lines could count as equal. Now the whole table of address corrections is checked in both directions, the order includes the entries at address 0, a removed entry has to say the same as the copy that was kept, and the type records are in the expected lines. These lines were written before the first run, and were right.

**Third review of stage 1 (T2-S1-07).** Codex closed T2-S1-05 and -06, and found that a `throw` with the wrong type still passed, because the reader checked the addresses that the linker fills in only for calls and jumps. This was reproduced at both levels, also with a wrong destructor.
Now every such address in the code is checked, and all data of the objects are compared with the finished file in the same way, including the list of constructors. The entry point and the exports of the DLLs are in the expected lines. To look for more, each byte of four whole files was changed once.

**Checked.** The test passes in PowerShell 7 and 5.1, and 72 broken copies are rejected for the right reason. The handlers of 191 calls were predicted from the source and the list of calls, and they agree with the file and with the assembly text of the compiler. Of 14880 inverted bits in the tables of functions, 740 are not noticed, and of 6624 in the areas of the second review, 124. These change nothing. Of 19456 changed bytes in whole files, 11835 are not noticed. They are in the headers, in fill bytes, in the stubs and in tables that nothing uses; see the [list](../tests/abi/lp64-exceptions/README.md#check-of-the-test-itself).

**Lesson.** A bit test shows only gaps in the area that it covers. The first one left out the address corrections, the entry at address 0 and the type records, and the gaps were there. After the next one, the gap was in the code, so the last test covers whole files.

That two files can be linked proves little. The finished file has to be read, and compared with something that does not come from the same tables. A list of what is missed is a list of work, not only a limit to write down.

**Fourth review of stage 1, 2027-01-02.** Codex closed T2-S1-07 and recommended accepting stage 1, then a pause. It added one point: not all of the bytes that are not noticed are harmless. With another machine type in the file header, the file still passes. This is outside the acceptance of stage 1. Before stage 2 starts a program, the reader has to check for x64, and has to compare the code and the data of the test library.

**Not done.** No exception was run, nothing was downloaded, the VM was not used. ADR-001 stays Proposed.

**Accepted.** The owner accepted stage 1 on 2027-01-02. Stages 2 to 4, the program for SUA and every download still need their own approval.

### 2027-01-02, twenty-eighth session: program for SUA, for review only

**Completed.** Stage 1 was pushed (`3c7d5da`). The owner chose to ask SUA first, and asked for the program without a run. The new test `sua-cpp-exceptions` has 13 cases in a process each: five controls, and eight questions for B6a to B6c and C5. The predictions were written before the program.

**Found while writing it**

- For C5 there is not one answer. Microsoft's `/EH` option decides whether `catch(...)` catches a bad memory access (documented; the host compiler marks its tables accordingly). So the program is built without the option, with `/EHsc` and with `/EHa`.
- `throw()` is not a replacement for `noexcept` here. Microsoft leaves it undefined when an exception leaves such a function, and the host compiler gives the function no table.
- In the code of the SUA server, an exception code without a rule of its own becomes signal 7. So the prediction for an exception that nobody catches is signal 7 without `std::terminate` (INFERRED). The startup code in SUA's `libstdc++.a` was not read and could change this.
- For such an exception, the server also writes into the Windows event log (static). A run would leave entries on the VM.

**Checked on the host.** The program compiles in all three models, and its tables are as predicted. This found one error: a function had the name of a type in `<exception>`. The script was tried with a stand-in for the compiler and rejects eleven damaged cases. The shared `runner.sh` has one new setting. Four older tests give the compiler the same commands as before, up to the first build; they were not run again.

**Not done.** No program was started, the VM was not used, nothing is committed.

### 2027-01-02, twenty-ninth session: first review of the program for SUA

**Completed.** All four findings were reproduced and corrected.

- **T2-SUA-01:** A failed `pthread_create` and a time limit were reported as findings about SUA. Now each case has to be there exactly once, and such cases are `NOT VALID` with their name. This includes `signal:14`, the alarm of the case itself.
- **T2-SUA-02:** A build with `/EHa` in place of `/EHsc` passed. Now the listing of the compiler and the command of `cc` have to show the model, for all six builds.
- **T2-SUA-03:** An error in another file counted as "does not know `noexcept`". Now there is a short program with a counterpart that has to compile, and the file, the line and the word are checked.
- **T2-SUA-04:** The handler for `SIGSEGV` now only uses `write` and `_exit`.
- **Wording:** signal 7 does not prove that `std::terminate` was never called. `throw()` does not answer the question about `noexcept`.
- **Job:** it stops the test at its next step, and removes the directory only after its processes have ended. `psxrun.exe` ends before the shell that it starts (M1), so waiting for it would prove nothing.

**Lesson.** The own self-tests damaged only what the script already looked at. Two sources for the model, and damage at the level of the build, showed more: a build in which `cc` itself adds `/EHsc` was called invalid, but still printed findings. That is corrected too.

**Checked on the host.** 21 damaged builds are rejected for the right reason, in a script with a stand-in for `cc` and real listings of the host compiler. For the five older tests, `job.py` makes the same jobs as before. **Not done:** the C++ program was not started, the VM was not used, nothing is committed.

### 2027-01-02, thirtieth session: second review of the program for SUA

**Completed.** The review closed T2-SUA-03 and -04. The other findings were reproduced and corrected.

- **T2-SUA-01:** A case that ended before it reached its throw still counted as a finding. Now each case has to record that it reached what it is about, and has to have the right kind, control or question.
- **T2-SUA-02:** A quoted or tab-separated `/EHa` passed, and so did doubled tables in place of missing ones. Both are rejected now. Two more were found while correcting this: an option file (`@file`), and a quote inside an option.
- **T2-SUA-05:** The job asked for the removal of its directory although it had never seen the shell. Now the directory stays in that case.
- **T2-SUA-06:** Without its setting, the program ran all cases. Now the five controls are the default, and all cases need an explicit word.

**Lesson.** A setting that gets lost must lead to less, not to more. An end that was not seen is not an end. Running the script in a second shell found an error that no review had found: `echo` can change Windows paths.

**Checked on the host.** 26 damaged builds and five situations of the job. For the five older tests, `job.py` makes the same jobs as before. **Not done:** the C++ program was not started. On the VM, no test ran. The link was only checked, with short read-only commands, one of them not from this session. Nothing is committed.

### 2027-01-02, thirty-first session: third review of the program for SUA

**Completed.** The review closed T2-SUA-01 and -06. The rest was reproduced and corrected.

- **T2-SUA-05:** The job found the shell once. Then the list of processes gave the same ID without a time of creation, and the job took the shell for ended. The same happened when the list left it out. Now the job opens each process when it finds it, and Windows says whether it has ended.
- **T2-SUA-02:** A second command `CL.EXE /c /EHa`, or one without `/c`, was overlooked. Now the log may name the compiler only once, in any spelling.
- **T2-SUA-01, small rest:** A line such as `thrown signal:bogus` counted as a finding. Now only words that the program can print are accepted, and `exit:handler-ran` needs the event `handler-ran`.

**Lesson.** That something is missing in a list is not a fact about it. Ask the system about the thing itself.

**Checked on the host.** 29 damaged builds and eleven situations of the job. The previous version fails the two new situations in which the shell disappears from the list. For the five older tests, `job.py` makes the same jobs as before. **Not done:** the C++ program was not started, the VM was not used, nothing is committed.

### 2027-01-02, thirty-second session: fourth review of the program for SUA

**Completed.** The review closed T2-SUA-02, and T2-SUA-05 for the shell. It recommends one run with the five controls. One rest of T2-SUA-05 was reproduced and corrected.

- **T2-SUA-05:** The shell had ended, and a child that the job could not open was missing in one list of processes. The job took the child for ended and asked for the removal while it was running. Now the list only helps to find processes. An end is confirmed by an open handle, or by error 87 from Windows: no process has this ID.

**Checked on the host.** Seventeen situations of the job. In a first parallel run, four failed because their programs had really ended before the job looked. With longer programs and a check of the job's own process IDs they pass. `run.sh` did not change, so the 29 damaged builds were not repeated. For the five older tests, `job.py` makes the same jobs as before. **Not done:** the C++ program was not started, no test ran on the VM, nothing is committed.

### 2027-01-02, thirty-third session: the five controls on the VM

**Completed.** A review closed T2-SUA-05. The owner approved one build and the five controls. All five gave the predicted lines, and the model `EHsc` was confirmed. The job removed its directory, and the VM was the same as before.

**The job failed, because of six self-tests of the script.** Both causes were reproduced on the host. `cc` adds `/EHsc` itself, and SUA's `sed` keeps the carriage return. The [page of the test](../tests/compat/sua-cpp-exceptions/README.md#first-run-the-controls) has the details.

**Found.** An ordinary C++ program built with SUA's `cc` has the model `EHsc`, not `none` as expected. The builds `none` and `EHa` of the full run cannot get their model through `CL`.

**Lesson.** The stand-in for `cc` on the host was written from a command for a C source. Read the real tool, or look at a real command of the same kind, before a stand-in replaces it.

**Not done:** the script is not corrected yet, the eight questions were not run, and nothing is committed.

### 2027-01-02, thirty-fourth session: the script corrected after the first run

**Decided by the owner.** What SUA's `cc` gives by default, `/EHsc`, is the baseline. `none` and `EHa` are optional, and outside the normal run.

**Completed on the host.**

- The model is confirmed before a program is started, without and with `-O`. Before, the program ran first.
- The script no longer sets a model. It requires the `/EHsc` that `cc` adds.
- A listing that cannot be read is reported first. A listing of `EHa` with `/EHsc` in the command is reported as a conflict.
- The damaged copies are made without carriage returns.

**Checked.** With the command saved from the VM, and a `sed` that keeps carriage returns, the earlier script gives the same six failures as on the VM. The corrected one passes, and rejects 30 damaged builds. Nine copies with a weakened check fail their self-tests; one of them passed at first, and a self-test was corrected for it. In the jobs, only `run.sh` changed. **Not done:** the corrected script was not run on the VM, and nothing is committed.

### 2027-01-02, thirty-fifth session: one more gap in the check of the model

**Completed on the host.** A review found T2-SUA-07: the script looked for `/EHsc` in the whole log. So `echo /EHsc` or a `link.exe` line confirmed the model, although the command of the compiler had no such option. It was reproduced, with two more variants: `/EHsc` after a `;` in the same line, and before the name of the compiler. Now the option has to follow the name of the compiler in the same command. The log of the run on the VM has it there, so its five observations do not change.

**Checked.** All four variants end with `MODEL NOT CONFIRMED`, and the program is not started. 34 damaged builds are rejected, and twelve copies with a weakened check fail their self-tests. Only `run.sh` changed in the job. **Not done:** the corrected script was not run on the VM, and nothing is committed.

### 2027-01-02, thirty-sixth session: the controls pass on the VM

**Completed.** A review closed T2-SUA-07, and the owner approved one repeat of the controls. **The job passed:** the five predicted lines, the model confirmed before the start, and all 36 self-tests with SUA's own tools. The directory was removed, and the VM was the same as before.

**Checked before on the host.** 34 damaged builds are rejected, and twelve copies with a weakened check fail their self-tests.

**Open.** The review found one small gap: an `echo` of a whole compiler command would count as the command. It is not in the logs of the VM, and has to be corrected before the full run. **Not done:** the eight questions were not run, and nothing is committed.

### 2027-01-02, thirty-seventh session: the questions to SUA are answered

**Completed.** One gap in the check of the model was closed: `echo` or `printf` with a whole compiler command was taken for the command. Now a line has to start with the exact path of the compiler. 40 damaged builds are rejected, thirteen copies with a weakened check fail their self-tests, and the unchanged logs of both earlier runs pass. Then the full job ran once, approved by the owner.

**Result** (OBSERVED, two builds with the same lines): see the [table](../tests/compat/sua-cpp-exceptions/README.md#full-run-the-answers). Five of eight predictions were right. The three wrong ones are about `std::terminate`: on the first thread the program's own handler ran, and without one the parent saw exit status 3, not a signal. Which function SUA's library calls was not known then. The thirty-ninth session has a likely answer.

**The job ended with `JOB FAILED` only because of these three predictions.** All controls and all 44 self-tests passed. The VM was the same as before, except for three new entries in its event log.

**Open.** The worker's handler recorded nothing. Whether it was called is UNKNOWN. Why the two threads differ was not known then. The thirty-ninth session has a likely reason. B6b has no answer from SUA. What PIF should do is not decided, and ADR-001 stays Proposed. **Not done:** nothing is committed.

### 2027-01-02, thirty-eighth session: the run on SUA is accepted

**Completed.** The review compared the saved output with the predictions and found no reason to repeat the job. It closed the gap with `echo` and `printf`. Three corrections in the documents:

- **T2-SUA-08:** "Its handler does not run" said more than the test shows. The worker recorded `thrown`, and the parent saw signal 7. So now: the worker's handler recorded nothing. The cause is a HYPOTHESIS, no longer INFERRED.
- **T2-SUA-09:** Exit status 3 is what the parent saw. That SUA's library calls an `abort` like that of Microsoft is UNKNOWN.
- **T2-SUA-10:** The plan still listed the run under later approvals. It now records the controls and the full job as done.

**Checked.** The sentences were compared with the raw output. `expected.txt` keeps the original predictions. No code changed and nothing ran on the VM. The owner approved a local commit. **Not done:** nothing is pushed, and stage 2 is not started.

### 2027-01-02, thirty-ninth session: why the two threads of SUA differ

**Completed.** The owner approved the push of `9a93c27`, without `CLAUDE.md`, and reading the startup code without a test. The private copies of `psxdll.dll`, `psxss.exe` and `libstdc++.a` were read. The [result](../tests/compat/sua-cpp-exceptions/README.md#why-the-two-threads-differ) is a likely explanation of both threads:

- **First thread:** the startup code in `libstdc++.a` calls `main` inside an exception filter. For a C++ exception, the filter of the library calls `std::terminate`.
- **Second thread:** the thread start in `psxdll.dll` has no filter for a program with subsystem 7. It has one only for Win32 programs that use SUA. The server has no rule for the code of a C++ exception. If such an exception reaches it, the default is signal 7 and a report with the number 1016.
- **Exit status 3:** `abort` in `libstdc++.a` has no call that raises a signal. It calls `exit(3)`.

These parts are CONFIRMED in the code. That together they caused the observed lines is INFERRED. Whether the worker's handler ran, and whether an exception of the first thread reached the server, is UNKNOWN. The finished test program, `libcsafe.a` and the text of the three entries in the event log were not read.

**Predictions.** Six were written before reading. Three held: the entry point and the filter are in `libstdc++.a`, and the handler is stored for each thread. One fits but is not proven: the worker's exception goes to the server. Two held in part. The thread start has a filter, but only for Win32 programs that use SUA. `abort` has no call that raises a signal, but it calls `exit`, not `_exit`.

**Meaning for PIF.** On a second thread, SUA differs from the C++ behaviour in the middle column of the [plan](research/posix/CPP-EXCEPTIONS-TEST-PLAN.md#the-same-questions-to-sua-before-b6-and-c5-are-fixed): the parent saw signal 7, and the own handler recorded nothing. On the first thread, `std::terminate` without an own handler gave exit status 3, not signal 6. Both are observed differences, not verdicts about a standard. Whether PIF keeps or changes them is for the owner to decide.

**Review.** Three findings, all corrected and closed by the re-check:

- **T2-SUA-11:** The explanation of the worker was too certain. That its handler likely never ran is INFERRED. Whether it ran is UNKNOWN.
- **T2-SUA-12:** The three entries in the event log fit the three worker cases. The job saved only their number, so nothing shows which case made them.
- **T2-SUA-13:** This page declared that SUA broke the C++ standard. The test uses `pthread_create`, and the rules for SUA's compiler and threads were not checked. The same kind of sentence about `abort` and POSIX is gone too.

Found while correcting: one reason went in a circle. It excluded a filter in an unread `pthread_create`, because the exception had reached the server, which is not proven. And the log holds the line of the worker for two of the three programs only. The re-check corrected one more sentence: the full status `0xC00003F8` is used once in the server code, but the number 1016 alone also occurs there with another meaning.

**A mistake on the way.** `libstdc++.a` (9.4 MB) and `libpsxdll.a` were requested from the VM as one large answer, without asking for the size first. The link was blocked for 12 minutes, and then the answer arrived complete. Both hashes are right, and no file is left on the VM. **Lesson:** ask for the size before a transfer, and split it.

**Not done.** No test ran on the VM. The owner approved committing and pushing the three documents. Stage 2 of T2 is not started.
