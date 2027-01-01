# Registration and program start on Windows 11

M2, steps 1 to 9. Date: 2027-01-01. Question Q9: by which way can Windows 11 register PIF as a subsystem and start POSIX programs
through it? SUA on Windows 8 is the reference.

"Static" means OBSERVED in the code of one build. "Tested" means that a program showed it on this build. Step 1 only read code. Step 2
tested the [start of a program](#tested-start), step 3 a [handoff through a server](#tested-handoff), step 4 [`fork`](#tested-fork),
step 5 the [interruption of a wait](#tested-interruption), step 6 the [interruption of a thread that computes](#tested-interruption-of-a-thread-that-computes), and step 7
[faults](#tested-faults). Step 8 read [how an unchanged Windows program could reach PIF](#where-createprocess-starts-something-else). Step 9 read the registration again for a
[test plan](REGISTRATION-TEST-PLAN.md) and **corrected step 1**. **No setting of Windows was changed.**

## Result

1. **Registration: open. On this build, the server is not expected to stay (INFERRED).** The check that drops `Posix` does not match other names, so a server named `PIF`, for example, could get
   past it (INFERRED). But the code behind it does not keep such a server (static). From `Optional`, the Session Manager **asks for the end of the server right after the wait for its registration has succeeded**. From `Required`, it asks for a protected process, which by the documentation needs a
   signature that only Microsoft gives. **No server was registered in a test.**
2. **Program start: closed in `CreateProcess`, open below it (tested).** A tiny program with subsystem 7 runs if it is started with a
   native call. `CreateProcess` refuses the same program, after the kernel has created its process.
3. **Registration does not repair the start.** In Windows 11, `CreateProcess` does not ask the Session Manager. These are two
   separate problems.

Three things need separate proof for candidate A:

- that a server under another name really registers and stays: **open, and not expected on this build**,
- that a program with subsystem 7 really runs: **shown for a tiny program**, also with data passed through a [test server](#tested-handoff) and with [`fork`](#tested-fork),
- **that Windows passes such a program to the server.** No general way was found in `CreateProcess`, only [candidates by name](#ways-to-start-a-posix-program). None has started PIF in a test. A registration alone does not give it.

## Files

Host: Windows 11, build 26300, x64. Unless the table says otherwise, the fixed version is 10.0.26100.10248. Only 64-bit files were read, and only the
functions on the paths below.

| File | SHA-256 |
| --- | --- |
| `smss.exe` | `5c1ef0d648e7c8dba05c261f3e45727938712b23afa2b830a3ed51be36ca6e36` |
| `KernelBase.dll` | `fdc5194a65b53456e86d50a1d287f2f3687ba3ccda787bd6d4344cf5c479a1e5` |
| `ntdll.dll` | `7506e16aad8457c41b51983d98eb7fedf58b3f9a0cf006bc4702d83637adf0e6` |
| `ntoskrnl.exe` | `179155e59720732fe7f6fe7ca7e2d2d96c5c0eee57dc545218b6de2401e65f25` |
| `kernel32.dll` | `4851a2b1b4feda8c7ed37d2fae1452bc16cfee8b302268898793f162bb39466f` |
| `windows.storage.dll` | `548ea605a0321f4500e1266eced4b9de115f475b14449530f967e7aea640f3d4` |
| `cmd.exe`, 10.0.26100.9818 | `ccd79a7568ea9240ccd6fe124807b9d3e4dbc3a4cf92954299ac3029f4a91d02` |
| `ntvdm64.dll`, 10.0.26100.9974 | `a38940e4752d0db8403ed93d5e3fab4fb07c34742e19aa94d309daa66ebf4694` |
| `apisethost.appexecutionalias.dll` | `dbdbb2e7d8a6adc500f892457d79e6b17d5ce118bfe7ddc2eb30136df3ffc89f` |

## Registration

This is the path as the code describes it. It was not run.

```mermaid
flowchart TD
    R["Entry under Session Manager\SubSystems"] --> N{"Name is exactly Posix?"}
    N -- yes --> X["Dropped"]
    N -- no --> L{"In which list?"}
    L -- Required --> Q["Started in every session as a protected process,<br/>before the session's first command"]
    L -- Optional --> O["Waits for message 4<br/>from an administrator or SYSTEM"]
    O --> S["Started for the session of the caller"]
    Q --> C["Server connects and names<br/>its port and its image type"]
    S --> C
    C --> T{"Type already present<br/>in this session?"}
    T -- yes --> F["Refused"]
    T -- no --> G["Session Manager connects back<br/>and marks the server as ready"]
    G --> K{"From which list?"}
    K -- Required --> Z["Stays"]
    K -- Optional --> E["Ended by the Session Manager"]
```

| Property | Windows 11 | Compared with Windows 8 |
| --- | --- | --- |
| Name | Only `Posix`, in this exact spelling, is dropped | Windows 8 has special rules for `Posix` and `Os2`. Both rules are gone |
| `Required` | The Session Manager starts one server **for each session** and waits until it registers or ends | For `Posix`, Windows 8 asked the first Session Manager to start it, and `PosixSingleInstance` could limit it to one |
| `Required`, signature | The server is started as a **protected process**. [Documented](https://learn.microsoft.com/windows/win32/procthread/process-creation-flags): this needs a special signature that is not available for programs of others. So a server of PIF would be refused (INFERRED) | The code has no such step |
| `Required`, session 0 | The Session Manager marks the server as a **critical process**. Windows stops if such a process ends | The Session Manager does not mark subsystem servers |
| `Required`, failed start | The start of the session fails. If an initial session fails before its core processes run, **the Session Manager stops Windows** | Not compared |
| `Optional` | Started by message 4. The server is noted under the session of the caller, but nothing in the code moves it there. It probably runs in session 0, so that only a caller in session 0 can get it registered (INFERRED). **Not marked as critical** | Present |
| `Optional`, after the registration | **The Session Manager ends the server and removes its record**, as it does after an error. This looks like an error in Windows (INFERRED) | The server stays |
| Failed callback, both lists | The Session Manager connects back to the port of the server. If this fails, it notes the error, but **still marks the server as ready**. So a successful wait does not prove a completed callback | Not compared |
| Who can send message 4 | The port of the Session Manager admits only Administrators and SYSTEM | The same. So a program of an ordinary user could not start the server on demand (INFERRED) |
| Who can register | A process that the Session Manager started itself. It is recognized by its process number | The same rule |
| Image type | Any number except 0. **7 is not treated differently** | Also no rule for 7 |
| Second server of the same type | Refused in the same session | The same on the ordinary path |
| Kind of image | A server with subsystem 1 (native) starts directly. One with subsystem 2, like `psxss.exe`, first has to be admitted by the Windows subsystem of the session. So the entry `Windows` must start before it | The same two cases |

All rows are static. The name filter, the flags, the failed callback, message 4, the recognition by process number, the type, the end of a server from `Optional` and the request for a
protected process were checked in the assembly code.

**Correction of 2027-01-01.** Step 1 read how a server starts and registers, but not what follows in `Optional`, and it missed the protected process in `Required`. Both are now in the table.

**`Optional` is the safer list for any test.** An error in `Required` could leave a machine that does not start. The [test plan](REGISTRATION-TEST-PLAN.md) uses only `Optional`.

What registration gives: the Session Manager knows the server and its port. In the top level of `System32`, only `ntdll.dll`,
`smss.exe`, `csrsrv.dll`, `lsm.dll` and `container.dll` contain the names of the calls to the Session Manager. **`KernelBase.dll` and
`kernel32.dll` do not.**

## Start of a program

Marking a program as POSIX needs no private SDK. The public Windows SDK defines `IMAGE_SUBSYSTEM_POSIX_CUI` as 7, and the linker of
Visual Studio 2026 on the host accepts `/SUBSYSTEM:POSIX` (tested). The mark does not decide what Windows does with the program.

```mermaid
sequenceDiagram
    participant P as Caller
    participant B as KernelBase.dll
    participant K as Kernel
    P->>B: CreateProcess("program", subsystem 7)
    B->>K: create process and thread, suspended
    K->>K: read the header, copy subsystem 7
    K-->>B: success, with "subsystem 7"
    Note over B: Windows 8 starts posix.exe here
    B->>K: end the new process
    B-->>P: failure, error 129
```

| Part | Finding | Evidence |
| --- | --- | --- |
| Check of the program header | Machine, sizes and alignment are checked. The subsystem number is copied without a comparison | Static, assembly code |
| Creation of the process | The function that allocates the process does not read the number. The kernel reports it to the caller | Static, assembly code |
| The only comparison found | If the caller asks for it, standard handles are copied only for a program with a given subsystem number | Static, assembly code |
| Process information | The number is stored in the process environment block | Static, assembly code |
| Start-up code in `ntdll.dll` | It loads `kernel32.dll` only for subsystems 2 and 3. The first thread can start without `kernel32.dll` | Static. The condition was checked in the assembly code |
| `CreateProcess` | **The refusal comes after the kernel has created the process.** Everything except 2 and 3 leads to error 129, and the new process is ended | Tested for 1 and 7. The rest is static, assembly code |
| Security cookie | If the subsystem version in the header is 6.3 or later, `ntdll.dll` wants a security cookie | [Tested](#tested-start) for some versions and types. The comparison was checked in the assembly code |

Not read: code signing checks, the graphics part of the kernel, drivers of other vendors, and the 32-bit `CreateProcess`. On another
computer, each could still refuse such a program.

### Tested start

The test [`subsystem7-launch`](../../../tests/native/subsystem7-launch/README.md) started the same tiny program with different header values.
It ran without administrator rights. This table is for subsystem version 6.0.

| Program | `CreateProcess` | `RtlCreateUserProcess` |
| --- | --- | --- |
| Subsystem 3 (console) | Runs, with `kernel32.dll` | Runs, with `kernel32.dll` |
| Subsystem 1 (native) | Process created, then error 129 | Runs, without `kernel32.dll` |
| **Subsystem 7 (POSIX)** | **Process created, then error 129** | **Runs, without `kernel32.dll`** |

SUA works in the same way: its server uses `RtlCreateUserProcess`, and only the start from Windows goes through `CreateProcess`.

**The first run failed.** The programs with subsystem 7 ended with `0xC000007B`, "invalid image". The number 7 was not the cause:

- The linker writes subsystem version 19.90 into POSIX programs by default, and 6.0 into console programs.
- From 6.3 on, `ntdll.dll` wants a security cookie. The C runtime of MSVC normally adds it. The test program has no C runtime.

These programs were started with `RtlCreateUserProcess`. "Refused" means that they ended with `0xC000007B`:

| Program | Subsystem version | Without a cookie | With a cookie |
| --- | --- | --- | --- |
| POSIX | 6.0 | Runs | Not run |
| POSIX | 6.2 | Runs | Runs |
| POSIX | 6.3 | **Refused** | Runs |
| POSIX | 19.90 | **Refused** | Runs |
| Console | 6.0 | Runs | Not run |
| Console | 10.0 | **Refused** | Not run |

| Statement | Evidence |
| --- | --- |
| The limit lies between 6.2 and 6.3 | Tested for POSIX programs |
| The cookie decides, not the header entry that names it | Tested. With an empty entry, version 6.2 runs and 6.3 is refused |
| The rule is not special to POSIX | Tested with one console program, version 10.0 |
| The rule does not depend on the subsystem number at all | INFERRED. The code that was read compares only the version |
| The limit is the same for other types of program | INFERRED from the same code |

**For PIF, this is a rule for the build of programs:** either a cookie or a subsystem version below 6.3. A cookie is the better choice, because it
belongs to a [protection against buffer overruns](https://learn.microsoft.com/cpp/build/reference/gs-buffer-security-check) (INFERRED).

**The test shows only that Windows accepts such a program.** It is built with `/GS-`, so the compiler adds no checks that use the cookie. Whether that
protection works in a POSIX program is open. A program with its own entry point also has to
[set up the cookie](https://learn.microsoft.com/cpp/c-runtime-library/reference/security-init-cookie) for it.

**What the test does not show:** a real POSIX program with a C library, arguments, open files or a console, a start by a server for another user, `fork`, and other
builds of Windows.

### Tested handoff

The test [`subsystem7-handoff`](../../../tests/native/subsystem7-handoff/README.md) divides the work as SUA does: a launcher, a server that starts the
program, and the program with subsystem 7.

```mermaid
sequenceDiagram
    participant W as Launcher (Windows program)
    participant S as Test server
    participant C as Program with subsystem 7
    W->>S: start this program, with a new random message
    S->>C: native call, with one pipe for input and one for output
    S->>C: message
    C-->>S: the same message, its subsystem and its process number
    C-->>S: end, with an exit code from the message
    S-->>W: message and exit code
```

**It works on this build (tested).** The message and the exit code reached the launcher in every round. The server also handled a missing program, one that
wrote nothing, one that wrote too much and one that never ended. It noticed when another process kept the output open after a complete reply. No process was
left. After each launch, the server returned to the number of handles that it had before the first one. The number does not show which handles they are.

**For PIF:** the roles of `posix.exe`, `psxss.exe` and a program can exist on Windows 11 without a registration, as ordinary processes of one user. The
Session Manager was not needed for this (tested only for this small exchange).

**What it does not show:** a start by an unchanged Windows program, a registered subsystem, a server for several users, a terminal or signals.
The launcher is an intermediate step and not the goal.

### Tested fork

SUA builds `fork` on [`RtlCloneUserProcess`](../interix/PROCESS-MODEL.md#fork). The test [`subsystem7-fork`](../../../tests/native/subsystem7-fork/README.md) uses
the same call in the same way: the new process starts suspended, inherits the handles, and is resumed by another process.

**The call still works on this build (tested).**

| Question | Result |
| --- | --- |
| Do both processes go on? | Yes. The call returns 0 in the parent and 0x129, `STATUS_PROCESS_CLONED`, in the child. SUA checks for the same number (static) |
| Is their memory separate? | Yes, for static data, stack, pages and a heap. The child finds the old values, and later changes stay in the process that made them |
| Can memory be shared on purpose? | Yes, with a mapped section whose view is marked for sharing |
| Do inherited pipes work? | Yes, in both directions, also the notice that the other side has closed its end |
| Can it be repeated and nested? | Yes: 20 forks by one program without a lost handle, and a fork by the child |
| Can the child outlive its parent? | Yes. After the parent had ended, the child still received a new number, returned it, and ended with an exit code from it |

**The number 7 is not needed for this.** The same program with subsystem 1 gave the same results. So `fork` alone is no argument for or against a
real subsystem.

**The suspended start matters.** In a copy of the test without it, the child sometimes ended before the test had looked at it. A server that
has to know every process must register the child before it runs, as SUA does.

**For PIF:** the largest single gap from the [M1 report](../../milestones/M1-REPORT.md) has a working call on this build. The call stays undocumented, so a
later build can change or remove it.

**What it does not show:** a program with several threads, a C library or other DLLs, open files and their shared position, a server that
keeps track of the child, signals, and programs built with control-flow protection or shadow stacks.

### Tested interruption

For a signal, SUA has to interrupt a thread that waits in NT and run the handler on it. The test
[`subsystem7-interrupt`](../../../tests/native/subsystem7-interrupt/README.md) does this in two ways: with the [steps of SUA](../interix/PROCESS-MODEL.md#signals),
and directly, with an APC to the waiting thread.

**Both ways work on this build (tested).** The handler runs on the waiting thread, and all 18 registers tested are the same afterwards: eight
general-purpose and ten XMM registers. The stack pointer was not compared directly. But the two ways do not leave the same state:

| Case | As in SUA | Directly |
| --- | --- | --- |
| An alertable wait is interrupted | The wait returns `0x4`. **This is not a result of the wait** | The wait returns `0xC0`, `STATUS_USER_APC` |
| The wait is not alertable | The handler runs when the wait has ended by itself, before the program goes on. The wait returns `0x4`, although it took the event | The wait returns 0. The handler runs only at the next alertable wait |
| The next alertable wait after that | **Ends at once with `0x101`, `STATUS_ALERTED`, without a reason.** The alert was left over | Ends at once with `0xC0`, because the handler runs now |
| Event and interruption together | The interruption wins, and the event stays set | The same |

**Where `0x4` comes from.** SUA's way saves the registers before it ends the wait, so there is no result yet. The saved result register already holds `0x4` (tested), and
going back to the saved registers brings it back. It is probably the number of the system call, which is 4 for this wait on this build (INFERRED, and supported by the [next test](#tested-interruption-of-a-thread-that-computes)).

**Why it matters.** SUA's client repeats a wait after `0xC0` and `0x101`, and takes other values that are not errors as success (static). A program that checks in this
way would take an interrupted wait on Windows 11 for a successful one (INFERRED). Whether SUA on Windows 8 has this problem is UNKNOWN: it was not tested, and the
client defers signals while it holds its internal heap locks. Setting the result to `0x101` by hand does not solve it. In one broken copy of the test, a wait that had
taken the event then also said "alerted", so the program would lose the event.

**For PIF:** for alertable waits, the direct way is simpler and tells the truth about the wait. It needs no second thread and no change of registers. Its documented form is
[`QueueUserAPC`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc), which was not tested here. No way is selected.
In both ways, a wait that is not alertable delays the handler. So the waits of a PIF runtime should be alertable (INFERRED).

**What it does not show:** a blocked read, several signals at once, locks, a C library, and programs built with control-flow protection or
shadow stacks. A thread that computes is the subject of the next test.

### Tested interruption of a thread that computes

A thread that computes never waits, so an ordinary APC does not reach it. The test [`subsystem7-compute`](../../../tests/native/subsystem7-compute/README.md) interrupts such a
thread with the [steps of SUA](../interix/PROCESS-MODEL.md#signals), and with a special APC, the documented
[`QueueUserAPC2`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc2).

**Both ways run the handler in the middle of the computation (tested).** The computation is right afterwards, and so are the register values that were checked: the
general-purpose registers except `RCX`, the carry flag, the `xmm` registers and the rounding mode. But SUA's way loses three other things:

| Case | As in SUA | Special APC |
| --- | --- | --- |
| The upper halves of the vector registers (AVX) | **Lost**, if the handler uses them | Kept |
| A thread that makes short system calls | **Exactly the calls that are interrupted inside return a wrong result**, the number of the system call. In one run, this was so for 1999 of 2000 interruptions | All results are right |
| The next alertable wait | Ends at once with `0x101`, because the alert is left over | Normal |
| A thread in an alertable wait | See the [test before](#tested-interruption) | Interrupted. The wait returns `0xC0` |

**Why.** SUA asks NT for three groups of registers: control, integer and floating point (static). The upper halves are in none of them, and the loss is tested. For the wrong result: the saved
registers still hold the number of the system call, `0xA` here, so they were saved before the call had ended (tested). Going back to them brings the number back in place of the result (INFERRED from the steps, and
it fits every one of these calls). This also explains the [`0x4`](#tested-interruption) of an interrupted wait, whose number is 4. An ordinary APC, tested for comparison, ran only at the next
alertable wait.

**Why the lost result matters.** It is not limited to waits. Probably any direct system call of a busy program can be hit (INFERRED, one kind was tested), and such a number is not an error value. **The effect
of the call stays, and only the answer is lost** (tested: the semaphore was released each time). Whether programs of SUA on Windows 8 have this problem is UNKNOWN. A request to the
server of SUA is not interrupted in this way, so it would concern only calls that go directly to NT.

**For PIF:** the special APC is the better candidate. One documented call, which needs neither a helper thread nor a change of registers, reached a thread in all three cases tested: computing,
during a loop of short system calls, and in an alertable wait. A system call in progress ends first ([documented](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc2), not measured). No way is selected. Its documented limits remain:

- It needs Windows 11 or Windows Server 2022, and does not work for 32-bit programs on 64-bit Windows.
- A wait that is not alertable still delays the handler.
- **A thread cannot block it, and it can interrupt the handler of another one.** So blocked signals and protected sections need a rule of their own in the program
  or the server. SUA also has [such a mark](../interix/PROCESS-MODEL.md#signals) in its client.

**What it does not show:** a second interruption during a handler, interrupted code that holds a lock, a C library, other system calls, AVX-512, and programs built with control-flow
protection or shadow stacks.

### Tested faults

In SUA, a fault of a program arrives at the server, which turns it into a signal. The server is the [exception port](../interix/PROCESS-MODEL.md#signals) of each program. The test
[`subsystem7-fault`](../../../tests/native/subsystem7-fault/README.md) asks whether a server on Windows 11 can hear of a fault, let a handler run on the thread that failed, and let the program go on.

| Way | Result on build 26300 | What speaks against it |
| --- | --- | --- |
| **Exception port, as in SUA** | **Still in the kernel (static), but an ordinary user may not set it** (tested: `0xC0000061`). Whether it works for a server that may is UNKNOWN | Needs the privilege to act as part of the operating system. Undocumented |
| Handler in the program, which asks the server | **Works** for a bad memory access, a division by zero and an illegal instruction (tested) | **The server is not asked if the stack pointer is broken**, and Windows ends the program (tested). The server has to believe a program that has just failed |
| The server is the debugger of each program | **Works for the same faults, and also with a broken stack pointer** (tested) | See below |

**The exception port in the code (static).** The call that sets the port first checks for `SeTcbPrivilege`, and only then looks at the port. The service account
[LocalSystem has this privilege](https://learn.microsoft.com/windows/win32/services/localsystem-account), and an administrator normally does not. The kernel asks the port after the handlers of the program and after a
debugger, as SUA needs it. The message has the same fields that the server of SUA reads. So nothing was found that removes this way for a server that runs as LocalSystem
(INFERRED). **This is the way of a genuine subsystem, and it should be tested before another one is chosen.**

**The debugger way** has the right order too. The server is [told twice](https://learn.microsoft.com/windows/win32/debug/debugger-exception-handling), before and after the handlers of the program. But:

- **Without `kernel32.dll`, the last handler of `ntdll.dll` writes messages and stops at a breakpoint of its own before the second time** (tested). The server has to recognize it and let it pass.
- Each exception that the program handles itself costs a stop of the whole program, and so does each new thread and DLL ([documented](https://learn.microsoft.com/windows/win32/debug/debugging-events)).
- Only the thread that attached can [wait for the events](https://learn.microsoft.com/windows/win32/api/debugapi/nf-debugapi-waitfordebugevent). All programs end with the server, unless it
  [asks for the opposite](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-debugsetprocesskillonexit).
- A program can have only one debugger, so a Windows debugger could not be used at the same time (INFERRED). The program also sees that it has one.

**A limit for every runtime:** if a handler in the program gives a fault back to Windows with `NtRaiseException`, a debugger then reads wrong values of `RBX`, `RSI` and `RDI`. They are those of the
function that made the call, and the other compared registers are right (tested). The normal path does not have this problem.

**The place of a handler in the program.** A vectored handler comes before all other handlers of the program, but SUA's server comes after them. `ntdll.dll` has a last handler for each thread, which a program can replace
with the undocumented `RtlSetUnhandledExceptionFilter`. The whole test gives the same results with this place, and the breakpoint under a debugger is gone (tested in a changed copy). That it comes after the handlers of
the program's own frames is static, not tested.

**No way is selected.** The handler in the program could be an intermediate step, but it is not an equivalent of SUA.

**What it does not show:** the exception port in use, faults in handlers, in system calls or in several threads, a full stack, and programs with handlers of their own frames or with a C library.

## Ways to start a POSIX program

No way is selected.

| Way | What Windows does | State | Limits |
| --- | --- | --- | --- |
| 1. `CreateProcess`, as in Windows 8 | Recognizes subsystem 7 | **Blocked** in `KernelBase.dll`, after the creation of the process | No setting was found in this function that adds a subsystem |
| 2. Starter of PIF | A PIF program creates the process with a call below `CreateProcess` | **Works for a tiny program, also through a server (tested)** | The call is undocumented for this use. The caller must name the starter |
| 3. The registry value `Debugger` for a program name | `CreateProcess` starts the named program instead and passes the command. This comes **before** the check of the subsystem | **Candidate**, present (static), not tested. [Documented](https://learn.microsoft.com/visualstudio/debugger/debug-multiple-processes) for debugging | One entry for each program name, for the whole machine, by an administrator. See the [details](#the-value-debugger). Security software may watch it (INFERRED) |
| 4. A file type of its own | Explorer starts PIF for files with a chosen extension | Documented, not tested with PIF | Only for starts through the shell, not for `CreateProcess` |
| 5. Programs with subsystem 3 and a PIF runtime | Starts like every console program | An ordinary start of Windows. There is no PIF runtime yet | **Not a POSIX image and not the goal.** It can be an intermediate milestone |
| 6. A small Windows program for each POSIX program | A Windows program `name.exe` starts PIF with the POSIX file | Not built or tested | Needs no setting of Windows. The caller gets the process of this program, which has to pass on arguments, handles and the exit code. For which callers that is enough is UNKNOWN. **The caller starts a Windows program, so this is not the goal.** It can be an intermediate step |
| 7. An app execution alias | `CreateProcess` starts the target of the alias | **Candidate**, present (static), not tested. [Documented](https://learn.microsoft.com/uwp/schemas/appxpackage/uapmanifestschema/element-uap3-appexecutionalias) | One alias for each name. It needs an **installed app package** and an **enabled** alias, and the user can turn the alias off in the Settings ([documented](https://learn.microsoft.com/windows/apps/desktop/modernize/desktop-to-uwp-extensions#transition-users-to-your-app)). Windows looks for it in a folder of the user (static), so each user needs it. With a registry entry, the name of an existing program can also lead to the alias. The target goes through the same check, so it has to be a Windows program of PIF (INFERRED) |
| 8. A hook of the shell | The shell can ask registered components before it starts something | Present, **behind a policy** (static) | Only for starts through the shell, and not for all of them. See [the shell](#the-shell-and-the-command-prompt) |
| 9. An error handler of the shell | After a failed start, the shell can call a component that is registered for this error code | Present (static). **No documentation found** | The same limit. PIF should not depend on it |
| 10. A batch file for each POSIX program | `name.cmd` starts PIF with the POSIX file | Not built or tested | Weaker than way 6. A batch file [needs the command interpreter](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-createprocessw) (documented). `CreateProcess` starts `cmd.exe` for such a file (static), but the caller has to name the extension (documented): if `lpApplicationName` is `NULL` and the command starts with a bare name such as `name`, Windows normally looks for `name.exe`. If the caller supplies `lpApplicationName`, Windows assumes no extension. Also not the goal |

Changing `KernelBase.dll`, on disk or in memory, is not on the list. The project does not modify Windows files or disable protections.

**What this means for the goal.** No way was found that lets an unchanged `CreateProcess` start PIF for *every* program with subsystem 7, as Windows 8
did. **Ways 3 and 7 are candidates for single names, identified in the code. Neither has started PIF.** Way 7 also depends on a package and an enabled alias. Ways 8 and 9 do not depend on the name, but serve only
starts through the shell, under [conditions](#the-shell-and-the-command-prompt). This holds for the code that was read.

### Where `CreateProcess` starts something else

Step 8 read this path. Everything here is static. The order in the last three rows, the subsystem check, the flag and the way 3 path rule were checked in the assembly code.

| When | What is started instead | Chosen by | Useful for subsystem 7? |
| --- | --- | --- | --- |
| The file cannot be opened | The target of an app execution alias, or a packaged app | A special file made by Windows, or the package | By name, way 7 |
| It is not an `MZ` file, and its name ends in `.bat` or `.cmd` | `ComSpec`, otherwise `cmd.exe` | The extension | No. A POSIX program is an `MZ` file |
| It is a 16-bit Windows program | The program from a list in the registry, `NtVdm64`, meant for old installers | Product name, internal name and version in the file. `*` is allowed | No. The kernel accepts a program with subsystem 7, so this list is not asked |
| The program name has a registry entry | The program in `Debugger`, or an app execution alias | The name | By name, ways 3 and 7 |
| **The kernel has created the process** | **Nothing. Any subsystem other than 2 or 3 gives error 129** | **The subsystem** | **Windows 8 started `posix.exe` here** |
| After this check | Permission DLLs, compatibility database, message to the Windows subsystem | | Never reached |

So the refusal is the first step that looks at the subsystem. Everything found on this path that others can add to comes earlier and looks at the name or the kind of the file, or comes too late.

`CreateProcessW`, `CreateProcessA` and `CreateProcessAsUserW` share this code. The 32-bit version and the other services that start programs were not read.

**Windows 8 compared.** The check stands at the same place. For 7, it reads the path of the starter from the registry, value `ExePath` in `HKLM\Software\Microsoft\Posix`. Without this value, it searches `posix.exe` in the
Windows directory and `system32`. It then ends the new process and starts the starter with `/P`, the path of the program, `/C` and the command (static, assembly code). The value in the reference VM was not read.
In Windows 11, no program or DLL directly in `System32` contains `posix.exe` or this registry path (4,424 files searched). **Setting `ExePath` there has no effect on `CreateProcess`** (INFERRED).

### The value `Debugger`

- **The name is exact**, apart from upper and lower case. There are no wildcards. With `UseFilter` and `FilterFullPath`, an entry holds only for one full path (static).
- **PIF's starter would not meet the entry again.** `RtlCreateUserProcess` tells the kernel to skip it (static, assembly code).
- **The path of the program is not passed**, only the original command. Windows 8 passed both. If a caller gives the file and a different first word separately, PIF cannot know the file for certain (static).
- The caller gets the process of the starter, as it got `posix.exe` in Windows 8.
- It was not tested, because a test changes the registry.

### The shell and the command prompt

The shell is the part of Windows behind Explorer and `ShellExecuteEx`. Everything here is static.

- **`cmd.exe`** calls `CreateProcessW`. It asks the shell only after error 193 or 740. A program with subsystem 7 gives 129, so it stops with an error message. It reads the subsystem only to decide whether to wait for a program with windows.
- **`ShellExecuteEx`** also ends in `CreateProcessW` or `CreateProcessAsUserW` for a program file. No comparison of the subsystem was found in the functions that were read.
- **Hooks (way 8).** The public SDK still declares `IShellExecuteHook`. The shell calls the registered components only if the policy `EnableShellExecuteHooks` is on. On the host, no component is registered. Where the policy is stored was not read.
  **A hook does not see every start:**
  - The policy has to be on, and a caller can skip all hooks with a flag.
  - The shell asks the hooks one after the other. The first one that does not answer "go on" ends the search and the start. Later hooks are not asked.
  - A component that cannot be loaded is passed over.
  - Whether every start in Explorer reaches this place was not read.

  The shell asks before it has looked for the file, so a hook gets the request as the caller made it. It runs inside the program that asks, so an error in it can hurt that program.
- **Error handlers (way 9).** After a failed start on the path that was read, the shell can look for the error code under `HKLM\Software\Microsoft\Windows\CurrentVersion\AppModel\AppActivationErrorHandlers`. Error 129 would be `80070081`. The host has no entry for it. The interface is in no header of
  the Windows SDK 10.0.26100.0 (folders `um`, `shared` and `winrt`), and Microsoft Learn has no page on it. The key name suggests that it is made for app packages (INFERRED). The code can also skip this step
  under a condition (static), and other paths through the shell were not read.

## Open points

- **Whether an unchanged Windows program can start a POSIX program through PIF at all.** Windows 8 did this in `CreateProcess`. In the code of Windows 11, ways 3 and 7 are candidates for
  single names, and nothing was found for all programs. Nothing of this was tested. A starter of PIF does not answer it, so it stays a question of its own in M2.
- Whether the buffer protection of the compiler works in a program with subsystem 7.
- Whether `fork` still works with several threads, a C library and the other protections of the compiler.
- How a program can hold back a special APC while it is in a protected section or in a handler.
- Whether the exception port works for a server with the privilege. A test needs the rights of the system, so it needs the owner's approval.
- Whether SUA on Windows 8 also gets the wrong result from an interrupted wait or system call. This needs the reference VM.
- Whether way 3 or way 7 really starts PIF for a program with subsystem 7. Way 3 needs a change of the registry, way 7 an installed package, so both need the owner's approval.
- Whether a starter under way 3 can find the requested file if the caller gives the path and the command separately. By the code, it [cannot know it for certain](#the-value-debugger).
- Whether a server under another name really starts and registers, and whether it is then ended, as the code says. A [test](REGISTRATION-TEST-PLAN.md) changes the Session Manager's configuration, so it needs a
  disposable Windows 11 machine and the owner's approval.
- In which session a server from `Optional` runs, and with which rights. Session 0 is expected (INFERRED).
- Whether a server that is an ordinary Windows service can do the same work without registration.
- Other builds of Windows 11. The end of the server after its registration could be limited to some of them.

## Proposed next step

The reading is done. Three directions are open. The owner decides.

1. **On a disposable Windows 11 machine: the registration of a server under another name**, in the list `Optional`. It tests the native subsystem directly. This changes settings of Windows, so it needs the owner's approval and such a
   machine. The [plan](REGISTRATION-TEST-PLAN.md) is written and was revised after its first review. **It predicts that the server does not stay.** A matching Windows [looks available](REGISTRATION-TEST-PLAN.md#a-matching-build). The value `Debugger` (way 3) can follow on the same machine. It answers another question, the start by name, and has to include a caller that gives the path and the command separately.
2. **On this computer, without a setting:** a small Windows program for each POSIX program (way 6), together with the test server. It would show what an unchanged caller gets: exit code, standard handles and arguments. This is an intermediate step,
   not the goal.
3. **With the rights of the system:** whether the [exception port](#tested-faults) works. The test would have to run as LocalSystem, for example as a service for a short time. This changes the configuration of a computer, so it needs the owner's
   approval. It fits into the machine of direction 1.
