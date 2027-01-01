# Research question register

| ID | Question | State | Next step |
| --- | --- | --- | --- |
| Q1 | Which SUA components, versions and architectures are on the VM? | ANSWERED: see [COMPONENTS.md](interix/COMPONENTS.md) | None |
| Q2 | What do `psxdllsvr.dll`, `psxdrv.sys`, `psxrun.exe` and `posixsscom.dll` do? | PARTLY: `psxdrv.sys` is [explained](interix/DEPENDENCIES.md#kernel-driver-psxdrvsys). `psxdllsvr.dll` looks like a [second build](interix/RUNTIME.md#psxdlldll-and-psxdllsvrdll) of `psxdll.dll` that leaves the locale to the C library (INFERRED). Programs of the optional SVR-5 utilities name it. `psxrun.exe` starts a program without a console and [does not wait for it](interix/PROCESS-MODEL.md#launch-from-windows). `posixsscom.dll` is the Windows end of the [server's port for debuggers](interix/COMPONENTS.md#what-the-imports-show) | Which debugger uses `posixsscom.dll` is UNKNOWN |
| Q3 | What is the role of the kernel driver, and which POSIX operations depend on it? | Role: ANSWERED for this build. It keeps times and flags of open files, so that `read` and `write` can bypass the server. Dependent operations: PARTLY. The [list](interix/DEPENDENCIES.md#who-uses-it) comes from static analysis and is not claimed to be complete | Older releases are UNKNOWN |
| Q4 | How is the subsystem registered on Windows 8? | ANSWERED: a `Posix` value under `Session Manager\SubSystems`; `smss.exe` starts it. The server then [registers](interix/DEPENDENCIES.md#registration-and-start-of-the-server) its port for image type 7 | None |
| Q5 | Which compilers work, and what does `cc` pass to them? | ANSWERED for VS 2012 x86 and x64. No GCC program is installed, only part of its directory tree. The installer on the VM contains GCC 3.3 and 4.2 for x86, which were not installed | None |
| Q6 | Do generated executables carry PE subsystem value 7? | ANSWERED: yes, x86 and x64 | None |
| Q7 | Does SUA behave as POSIX requires for the M0.4 calls? | PARTLY: the seven error cases agree with POSIX.1-2024 in the [review's comparison](codex/EVIDENCE-MATRIX.md#posix-comparison-for-q7) | Test `umask`, descriptor sharing, interruption and concurrency |
| Q8 | Are LPC and shared memory still the transport in SUA? | ANSWERED for this build: yes for programs, on top of ALPC in the kernel. The session managers call ALPC directly. See [PROCESS-MODEL.md](interix/PROCESS-MODEL.md) | Review |
| Q9 | Does Windows 11 keep any usable path for a third environment subsystem? | UNKNOWN. The original way is [closed in the code](interix/DEPENDENCIES.md#windows-11-compared-with-windows-8) of build 26300: the Session Manager drops the entry `Posix`, and `CreateProcess` has no case for subsystem 7. Another name is not dropped, but by the code its server [is not kept](windows11/SUBSYSTEM-ENTRY.md#registration) (not tested). A tiny program with subsystem 7 [runs](windows11/SUBSYSTEM-ENTRY.md#tested-start) if it is started below `CreateProcess`. The [M2 study](windows11/SUBSYSTEM-ENTRY.md) has the details. See below | M2: registration, and a way from `CreateProcess` to PIF |
| Q10 | Should the PIF SDK offer LP64 on x64, and how, given that MSVC has no such mode? | PROPOSED in [ADR-001](../decisions/ADR-001-DATA-MODEL.md); reviewed. Its first group of tests, T1, [passed](../decisions/ADR-001-DATA-MODEL.md#result-of-t1). Of T2, [stage 1](posix/CPP-EXCEPTIONS-TEST-PLAN.md#result-of-stage-1) is done: the tables for C++ exceptions are right, but need the linker of LLVM. No exception was run. It needs T2 to T4 and an owner decision | Before M8, and before any public type is fixed in M3 |
| Q11 | Is `Posix` in `Required` the installer's default or a later change? | ANSWERED for this build: the SUA component manifest appends it | None |
| Q12 | Is `fork()` built on `RtlCloneUserProcess`? | ANSWERED for this build: yes, between two requests to the server. See [PROCESS-MODEL.md](interix/PROCESS-MODEL.md#fork) | None. On Windows 11 build 26300, the call [still works](windows11/SUBSYSTEM-ENTRY.md#tested-fork) for a tiny program |

## Observations for Q9

OBSERVED on the Windows 11 host, build 26300:

- `Session Manager\SubSystems` still has an `Optional` value, which is empty. `Required` lists `Debug` and
  `Windows`. There is no `POSIX` value and no `psxss.exe`.
- `ntdll.dll` still exports `RtlCloneUserProcess`, `RtlCreateUserProcess`, `NtConnectPort`,
  `NtCreatePort`, `NtRequestWaitReplyPort`, `NtRegisterThreadTerminatePort`, `NtAlpcCreatePort` and
  `CsrClientCallServer`. All but `NtCreatePort` and `NtAlpcCreatePort`, which are server-side calls, are
  imported by SUA's client DLL.

Surviving configuration values and exports are not evidence that the subsystem mechanism still works. Of these functions, only
`RtlCreateUserProcess` and `RtlCloneUserProcess` were called, in the tests of M2.

Answered for build 26300 on 2026-12-31: the kernel still creates a process from an image with subsystem 7, and a tiny program
[runs](windows11/SUBSYSTEM-ENTRY.md#tested-start) if `CreateProcess` is not used.

Open parts of Q9 for M2, all UNKNOWN. The first two were read in the code but not tested. For the first, see [registration](windows11/SUBSYSTEM-ENTRY.md#registration):

- Whether an entry with another name is still started, and whether its server is then ended, as the code says. The [test plan](windows11/REGISTRATION-TEST-PLAN.md) is written.
- Whether an unchanged Windows program can start a POSIX program through PIF, as in Windows 8. A launcher of PIF does not answer this. The code of build 26300 was
  [read](windows11/SUBSYSTEM-ENTRY.md#where-createprocess-starts-something-else): nothing general was found in `CreateProcess`, only candidates by program name. None has started PIF in a test.
- Whether a server that the Session Manager did not start can do all the work without a registration. In Windows 8, the registered
  port did no work after the registration, so programs may not need it (HYPOTHESIS). A small
  [exchange of data](windows11/SUBSYSTEM-ENTRY.md#tested-handoff) worked without one. Several users, signals, and a server that keeps track of a `fork` are open.
  Of the parts of signals, only the interruption of a [wait](windows11/SUBSYSTEM-ENTRY.md#tested-interruption) and of a
  [thread that computes](windows11/SUBSYSTEM-ENTRY.md#tested-interruption-of-a-thread-that-computes) was tested.
- Whether a privileged service can take over the role of the server for programs with an ordinary image type.
