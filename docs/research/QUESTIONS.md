# Research question register

| ID | Question | State | Next step |
| --- | --- | --- | --- |
| Q1 | Which SUA components, versions and architectures are on the VM? | ANSWERED: see [COMPONENTS.md](interix/COMPONENTS.md) | None |
| Q2 | What do `psxdllsvr.dll`, `psxdrv.sys`, `psxrun.exe` and `posixsscom.dll` do? | PARTLY: `psxdrv.sys` is [explained](interix/DEPENDENCIES.md#kernel-driver-psxdrvsys). `psxdllsvr.dll` looks like a [second build](interix/RUNTIME.md#psxdlldll-and-psxdllsvrdll) of `psxdll.dll` that leaves the locale to the C library (INFERRED). Programs of the optional SVR-5 utilities name it. `psxrun.exe` starts a program without a console and [does not wait for it](interix/PROCESS-MODEL.md#sessions-and-terminals) | M1: static analysis |
| Q3 | What is the role of the kernel driver, and which POSIX operations depend on it? | Role: ANSWERED for this build. It keeps times and flags of open files, so that `read` and `write` can bypass the server. Dependent operations: PARTLY. The [list](interix/DEPENDENCIES.md#who-uses-it) comes from static analysis and is not claimed to be complete | Older releases are UNKNOWN |
| Q4 | How is the subsystem registered on Windows 8? | ANSWERED: a `Posix` value under `Session Manager\SubSystems`; `smss.exe` starts it | None |
| Q5 | Which compilers work, and what does `cc` pass to them? | ANSWERED for VS 2012 x86 and x64. No GCC program is installed, only part of its directory tree. The installer on the VM contains GCC 3.3 and 4.2 for x86, which were not installed | None |
| Q6 | Do generated executables carry PE subsystem value 7? | ANSWERED: yes, x86 and x64 | None |
| Q7 | Does SUA behave as POSIX requires for the M0.4 calls? | PARTLY: the seven error cases agree with POSIX.1-2024 in the [review's comparison](codex/EVIDENCE-MATRIX.md#posix-comparison-for-q7) | Test `umask`, descriptor sharing, interruption and concurrency |
| Q8 | Are LPC and shared memory still the transport in SUA? | ANSWERED for this build: yes for programs, on top of ALPC in the kernel. The session managers call ALPC directly. See [PROCESS-MODEL.md](interix/PROCESS-MODEL.md) | Review |
| Q9 | Does Windows 11 keep any usable path for a third environment subsystem? | UNKNOWN; see below | M2 |
| Q10 | Should the PIF SDK offer LP64 on x64, and how, given that MSVC has no such mode? | PROPOSED in [ADR-001](../decisions/ADR-001-DATA-MODEL.md); reviewed, needs its tests and an owner decision | Before M8, and before any public type is fixed in M3 |
| Q11 | Is `Posix` in `Required` the installer's default or a later change? | ANSWERED for this build: the SUA component manifest appends it | None |
| Q12 | Is `fork()` built on `RtlCloneUserProcess`? | ANSWERED for this build: yes, between two requests to the server. See [PROCESS-MODEL.md](interix/PROCESS-MODEL.md#fork) | Review. M2: whether the call is usable on Windows 11 |

## Observations for Q9

OBSERVED on the Windows 11 host, build 26300:

- `Session Manager\SubSystems` still has an `Optional` value, which is empty. `Required` lists `Debug` and
  `Windows`. There is no `POSIX` value and no `psxss.exe`.
- `ntdll.dll` still exports `RtlCloneUserProcess`, `RtlCreateUserProcess`, `NtConnectPort`,
  `NtCreatePort`, `NtRequestWaitReplyPort`, `NtRegisterThreadTerminatePort`, `NtAlpcCreatePort` and
  `CsrClientCallServer`. All but `NtCreatePort` and `NtAlpcCreatePort`, which are server-side calls, are
  imported by SUA's client DLL.

Surviving configuration values and exports are not evidence that the subsystem mechanism still works. None
of these functions was called.
