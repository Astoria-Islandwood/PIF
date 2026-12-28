# Progress

## Current state

**The historical baseline of M0 is ready for the owner's acceptance.** The [second review](reviews/M0-REVIEW-R2.md)
verified all six corrections and supports starting M1. The added ABI study had further findings. They are corrected and
await re-review. See the [M0 report](milestones/M0-REPORT.md) and the [response](reviews/M0-RESPONSE.md#second-review).

## Next tasks

1. Owner: accept the M0 baseline and approve the start of M1. Codex: verify ABI-01 to ABI-05 and INV-01.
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
