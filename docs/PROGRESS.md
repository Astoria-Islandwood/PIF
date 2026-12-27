# Progress

## Current state

**Milestone M0 is complete and awaiting review.** The owner decides whether M1 starts. See the
[M0 report](milestones/M0-REPORT.md).

## Next tasks

1. Owner: review the M0 report, pass it to ChatGPT, and approve the start of M1.
2. M1: analyse `psxdrv.sys` first, since it decides how much a user-mode design can reproduce (Q3).
3. M1: confirm the transport and the `fork()` mechanism in `psxdll.dll` and `psxss.exe` (Q8, Q12).
4. M1: find out what separates `psxdllsvr.dll` from `psxdll.dll` (Q2).
5. Owner decision needed before M3 fixes any public type: the x64 data model (Q10).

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
