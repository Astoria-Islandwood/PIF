# Progress

## Current state

**The owner accepted M0 on 2026-12-29, including the `struct stat` study. M1 is paused until the owner starts it.** The
[third review](reviews/M0-REVIEW-R3.md) verified ABI-01 to ABI-05 and INV-01.

The owner asked for one more M0 study after that review: the [x64 `struct stat` of SUA](research/interix/SUA-X64-STAT-LAYOUT.md).
[Codex approved the layout](reviews/M0-STAT-REVIEW.md) as the historical reference, and verified the
[corrections](reviews/M0-RESPONSE.md#stat-study) to STAT-01 to STAT-03 at `adada8b`. The original SUA x64 behaviour,
including its date and block-count quirks, is the compatibility baseline. ADR-001 stays Proposed.

The [fifth review](reviews/M0-REVIEW-R5.md) verified ABI-06, the last open ABI issue, and recommended accepting M0. The listing
checks have one [known limit](../tests/abi/README.md#complete-listings): they can miss an instruction that is absent from both
listings. The recorded measurements are not affected.

## Next tasks

1. Owner: say when M1 may start. Nothing in M1 begins before that.
2. M1: analyse `psxdrv.sys` first, since it decides how much a user-mode design can reproduce (Q3).
3. M1: confirm the transport and the `fork()` mechanism in `psxdll.dll` and `psxss.exe` (Q8, Q12).
4. M1: find out what separates `psxdllsvr.dll` from `psxdll.dll` (Q2).
5. Owner: decide whether Clang may be installed for the tests that [ADR-001](decisions/ADR-001-DATA-MODEL.md)
   requires. The data model (Q10) must be settled before M3 fixes any public type. M1 does not depend on it.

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
