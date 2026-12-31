# M1 report: architecture reconstruction

**Status: complete. The owner accepted M1 on 2026-12-31.** Date: 2026-12-31. Steps 1 to 4 were reviewed and accepted. The last step,
which includes this report, was reviewed and corrected. The [re-check](../reviews/M1-RESPONSE.md#last-step-re-check) found no open
points and recommended accepting M1. M2 has not started.

M1 asked where the boundaries inside SUA lie, which part does what, and what it needs from Windows. The answers come from one
build: SUA on Windows 8 Enterprise x64, 6.2.9200.16384. OpenNT, Interix and SFU were not examined.

**The three main results**

1. **The server is the center.** `psxss.exe` keeps processes, signals, sessions, open files and users. NT provides memory, threads,
   files and exit codes.
2. **SUA depends on Windows at two points inside Windows itself:** the Session Manager starts and registers the server, and
   `CreateProcess` recognizes POSIX programs.
3. **Both points have changed in Windows 11.** In build 26300, the code of the Session Manager drops a subsystem named `Posix`, and
   `CreateProcess` has no case for POSIX programs. This was read in the 64-bit files, not tested.

| Task of M1 | State | Where |
| --- | --- | --- |
| Boundaries between the six layers | Done | [ARCHITECTURE.md](../ARCHITECTURE.md#where-the-boundaries-are) |
| Responsibilities and interface contracts | Done for the main paths. Not every request was described | [PROCESS-MODEL.md](../research/interix/PROCESS-MODEL.md), [COMPONENTS.md](../research/interix/COMPONENTS.md) |
| Local operations, server operations, additional needs | Done for all 467 exported functions | [RUNTIME.md](../research/interix/RUNTIME.md#which-functions-go-where) |
| Architecture and sequence diagrams | Done | The four documents above and below |
| Dependencies without a supported modern interface | Done, from documentation. Tests belong to M2 | [DEPENDENCIES.md](../research/interix/DEPENDENCIES.md#dependencies-without-a-supported-interface) |

Evidence classes are the same as in the [M0 report](M0-REPORT.md). "Static" means OBSERVED in the code of one build. "Tested" means that
a program or an outside view showed it on the reference VM.

## The layers and their responsibilities

| Layer | In SUA | Responsibility | Class |
| --- | --- | --- | --- |
| POSIX application | PE image with subsystem 7 | Its own code. A pure POSIX program needs no Win32 for ordinary calls | CONFIRMED, second part static |
| Runtime libraries | `PSXLIBC.DLL` or static C library, `psxdll.dll` | C functions, then either local work or a request. `psxdll.dll` alone talks to the server | Static, routes of 48 cases tested |
| Subsystem server | `psxss.exe` | Everything that more than one process must agree on | Static, main effects tested |
| Session managers | `posix.exe`, `psxrun.exe` | Connect a session to a Windows console, or start it without one | Static, exit codes tested |
| Session Manager of Windows | `smss.exe` | Starts the server and accepts its registration for image type 7 | Start CONFIRMED, registration static |
| NT services | `ntdll.dll`, accounts, Winsock | Used by the server with SYSTEM rights, and by the program for memory, time and open files | Static |
| Kernel driver | `psxdrv.sys` | Stores times and flags that all users of one open file share | Static, effects tested |

## Findings

| Question | Answer | Class |
| --- | --- | --- |
| Q8, transport | Classic LPC ports and one shared section of 128 KiB for each process. The session managers use ALPC | Static and tested |
| Q12, `fork` | `RtlCloneUserProcess` between two requests to the server | Static, effects tested |
| Q3, driver | It makes direct `read` and `write` possible without losing shared state. **No need for a driver in PIF was found** | Static, effects tested |
| Q2, components | Roles found. `psxdllsvr.dll` looks like a second build for another C library | Static, last part INFERRED |
| Where calls run | 190 functions need the server, 65 need it and NT, 212 work in the program | Static |
| Signals | The server holds all state. A waiting program gets a signal with the reply. For others the server interrupts the thread | Static, main effects tested |
| `exec` | A new NT process with the old POSIX process ID | Static and tested |
| Exit | NT gets the exit status or the signal number, so both look the same to Windows | Static and tested |
| [Launch from Windows](../research/interix/PROCESS-MODEL.md#launch-from-windows) | The caller gets `posix.exe`. Its exit code is the status of the program, but **0 after death by a signal** | Tested |
| [Start of the server](../research/interix/DEPENDENCIES.md#session-manager-and-start) | Registration at the Session Manager. Its port for the Session Manager then does no work | Static |
| [Windows 11](../research/interix/DEPENDENCIES.md#windows-11-compared-with-windows-8) | The original way of starting the subsystem and its programs is no longer in the code | Static, consequence INFERRED |

## Dependencies without a supported interface

The [full list](../research/interix/DEPENDENCIES.md#dependencies-without-a-supported-interface) has nine entries. These four shape the design:

| Need | Why it matters |
| --- | --- |
| Being an environment subsystem, and starting its programs from Windows | Without both, PIF is a runtime with its own launcher |
| `fork` by cloning the address space | No documented function does this. Whether the undocumented one works outside a subsystem is open |
| Delivering the faults of a program to a server | Only a debugger has a documented way. A handler inside the process is not the same |
| A token for another user without a password | Needed for set-id programs and `setuid` |

Most other needs have a documented counterpart. For files, Windows 10 and 11 offer more than Windows 8 did, such as removal of open
files and case-sensitive directories. For interrupting a thread, documented parts exist, with limits. None of the counterparts was tested.

## What M1 means for the candidates

No candidate is selected. This is input for M2.

| Candidate | What supports it | What stands against it |
| --- | --- | --- |
| A. Original subsystem integration | The Session Manager of Windows 11 still has code for registration and for other names (static) | `Posix` is dropped, `CreateProcess` has no case for subsystem 7, no public interface, and tests need changes to the Session Manager's configuration |
| B. Runtime without a server | Memory, time, locks and direct file access already work this way in SUA | Process relationships, signals to waiting programs and shared state of open files have no natural owner |
| C. Runtime with a server | It matches the split inside SUA. A server can be an ordinary Windows service | It still needs `fork`, thread interruption and a launcher, and it is not a native subsystem |

INFERRED: the server design of SUA can be studied and rebuilt separately from the question whether Windows accepts it as a
subsystem. **This does not replace the aim of a native subsystem.** If M2 shows that candidate A is blocked, the evidence goes to
the owner, who decides.

## Assumptions checked

| Assumption | Result |
| --- | --- |
| The transport of 1997 is still in use | Correct for programs |
| `psxdrv.sys` may hold essential semantics | Only shared times and flags in this build |
| `getpid` and similar calls are local | Incorrect: they ask the server every time |
| The Session Manager controls the running server through its port | Incorrect in this build: the server does nothing with these messages |
| Windows starts a POSIX program directly | Incorrect: it starts `posix.exe` |
| Windows 11 would accept the old registry entry | Incorrect according to the code. Not tested |

## Unknowns

- Whether Windows 11 can run any third subsystem, under another name or by another way (Q9).
- Whether the undocumented calls behind `fork`, faults and signals work for ordinary processes on Windows 11.
- Why and since when Windows drops `Posix`.
- Which debugger uses `posixsscom.dll`.
- How the older releases differ. All statements are about one build.

## Limits of the method

- Behaviour was read with a decompiler, which can mislead. Central points were checked in the assembly code or by a test. The rest
  rests on reading alone, and each document marks which is which.
- Not tested: mixed-mode programs, set-id programs, several users, network drives, `psxrun.exe` as a service, the debugger port.
- PIF does not claim clean-room development. The descriptions are original, and no decompiled code is in the repository.

## Tests added in M1

| Test | Subject | Result |
| --- | --- | --- |
| [`sua-open-file-state`](../../tests/compat/sua-open-file-state/README.md) | Shared state of open files | Passed on x64 and x86 |
| [`sua-fork`](../../tests/compat/sua-fork/README.md) | Messages and `fork` | Passed on x64 and x86 |
| [`sua-call-route`](../../tests/compat/sua-call-route/README.md) | Which calls need the server | Passed on x64 and x86 |
| [`sua-process-life`](../../tests/compat/sua-process-life/README.md) | Signals, `exec`, exit, sessions | Passed on x64 and x86 |
| [`sua-launch`](../../tests/compat/sua-launch/README.md) | Launch from Windows | Passed on x64 and x86 |

They record what SUA does. They do not test PIF, and they do not show POSIX conformance.

## Technical risks

1. **Candidate A may be blocked by design.** A test needs changes to the Session Manager's configuration, which the project forbids on the host
   and on the reference VM. It would need a separate, disposable Windows 11 machine and the owner's approval.
2. **`fork` may be impossible without an undocumented call.** Then PIF must choose between that call and a slower or limited `fork`.
3. **Interrupting threads** can conflict with modern protections such as control-flow protection.
4. **A server that runs as SYSTEM** is a target for attacks. SUA drops one identity check in its fallback path, and PIF should not copy that.
5. **One reference machine.** The same risk as in M0.

## Recommended next milestone

M2, with probes that change nothing on the host, in this order:

1. Read the Windows 11 code for subsystem registration further, still without any change.
2. Small programs that test one call each. First passing handles, then the more complex ones: clone a process, interrupt a waiting thread,
   receive a fault. They touch only processes that they started, with time limits and cleanup.
3. Only then ask the owner whether a disposable Windows 11 machine may be used for tests of candidate A.

## Questions for independent ChatGPT review

1. Is the reading of the Windows 11 Session Manager and of `CreateProcess` correct, and does the conclusion stay within the evidence?
2. Is any entry in the list of unsupported dependencies wrong because a documented interface was missed?
3. Does the test `sua-launch` prove what the launch section claims?
4. Is the table of candidates fair to candidate A?
5. Are the proposed M2 probes in a sensible order, and are they non-destructive?
