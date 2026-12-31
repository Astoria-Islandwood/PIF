# Architecture

## The original, as documented

This section describes OpenNT in 1997, from the Walli paper ([REFERENCES.md](REFERENCES.md), R1).
The next section compares it with the Windows 8 SUA.

```mermaid
flowchart LR
    app[POSIX process] -->|calls| dll[PSXDLL.DLL]
    dll -->|LPC and shared memory| ss[PSXSS.EXE]
    dll -->|some services handled directly| nt[NT kernel]
    ss --> nt
    tty[POSIX.EXE<br/>one per session] ---|tty device| app
    tty --> con[Console window]
```

| Component | Documented role |
| --- | --- |
| `PSXSS.EXE` | The subsystem server. Manages process relationships and signal delivery. |
| `POSIX.EXE` | Terminal session manager. One per session; acts as the application's tty. |
| `PSXDLL.DLL` | Client library. Handles some services itself and talks to the server for others. |

Further points from the same source:

- The Win32 side detects at launch that an image belongs to the POSIX subsystem and passes it
  on. The server starts with the first POSIX application by default, or at boot if configured.
- File access uses NTFS through the ordinary I/O manager. There is no container filesystem.
  Hard links and case-sensitive names are real NTFS features.
- Permission bits are mapped onto ACL entries. There is no root user and no `/etc/passwd`.
- Applications are built with the Microsoft compiler and linker behind a `cc`/`c89` wrapper,
  and the linker marks the image as POSIX.

Microsoft's archived documentation agrees on the three components and the LPC server model for
the Windows NT 4.0 POSIX subsystem (R3). It adds that the subsystem is registered by a `POSIX`
value under `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\SubSystems`. For SUA on
Windows Server 2008 R2 it documents native 64-bit applications, with 32-bit ones supported on
64-bit Windows (R4).

## Windows 8 SUA, as observed

Details and evidence are in [COMPONENTS.md](research/interix/COMPONENTS.md).

```mermaid
flowchart LR
    smss[smss.exe<br/>Session Manager] -->|starts at boot| ss[psxss.exe]
    ss -.->|registers image type 7| smss
    win[Windows program] -->|CreateProcess finds<br/>subsystem 7| con
    app[POSIX program] --> dll[psxdll.dll]
    app -.->|only if linked to the dynamic libc| libc[PSXLIBC.DLL]
    libc --> dll
    dll -->|LPC port and shared section| ss
    dll --> nt[ntdll.dll]
    ss --> nt
    con[posix.exe: console<br/>psxrun.exe: no controlling terminal] -->|ALPC| ss
    ss -->|loads, opens| drv[psxdrv.sys<br/>shared state of open files]
    dll -->|handles from the server| drv
```

Solid lines show process parentage or direct imports. Lines to `psxss.exe` are
[messages](research/interix/PROCESS-MODEL.md#messages-between-a-program-and-the-server). Dotted lines are optional links. Direct
imports are not a complete list of dependencies, because most components can also load DLLs at run time.

### Where the boundaries are

| Boundary | What crosses it | Who decides |
| --- | --- | --- |
| Windows and the subsystem | [Start, registration, licence](research/interix/DEPENDENCIES.md#session-manager-and-start), and the [launch of a program](research/interix/PROCESS-MODEL.md#launch-from-windows) | The Session Manager registers a server that it started, with [one exception](research/interix/DEPENDENCIES.md#registration-and-start-of-the-server) for each session. `CreateProcess` passes POSIX programs to `posix.exe` |
| Program and C library | Ordinary calls in the same process | The C library reaches the system only through `psxdll.dll` |
| Client DLL and server | [191 kinds of requests](research/interix/RUNTIME.md#how-a-function-reaches-the-server), one shared section for each process, faults, duplicated handles | The server. It keeps processes, signals, sessions, open files and users |
| Client DLL and NT kernel | [Memory, time, most locks, reading and writing open files](research/interix/RUNTIME.md#which-functions-go-where) | The program itself, with handles that the server gave it |
| Server and NT services | [Files, tokens, accounts, sockets, timers](research/interix/DEPENDENCIES.md#files) | The server, as SYSTEM |
| Both and the driver | [Times and flags of open files](research/interix/DEPENDENCIES.md#kernel-driver-psxdrvsys) | The driver only stores them. The client DLL and the server act on them |

The three paths of a call:

```mermaid
sequenceDiagram
    participant P as Program with psxdll.dll
    participant S as psxss.exe
    participant K as NT kernel
    Note over P,K: local, for example mmap of anonymous memory
    P->>K: native call
    Note over P,K: server, for example getpid
    P->>S: request
    S-->>P: reply
    Note over P,K: mixed, for example a regular file
    P->>S: open
    S->>K: open the file, check rights
    S-->>P: handle for the program
    P->>K: read and write directly
```

| Aspect | OpenNT 1997 | Windows 8 SUA |
| --- | --- | --- |
| Server, client DLL, console manager | Three components | Same three, still present |
| Server start | First use by default | At boot, by `smss.exe`, on this VM. The code for a start on demand is still present |
| Session managers | `POSIX.EXE` | `posix.exe`, plus `psxrun.exe` without a console |
| Kernel driver | Not mentioned | `psxdrv.sys`, running. Holds [times and flags of open files](research/interix/DEPENDENCIES.md#kernel-driver-psxdrvsys) |
| Transport | LPC and shared memory | The [same for programs](research/interix/PROCESS-MODEL.md), on top of ALPC in the kernel. The session managers call ALPC directly |
| x64 data model | Not applicable | LP64, by source rewriting |

## Candidates for PIF

**The final goal is A.** M2 asks by which way Windows 11 can reach it, not whether PIF wants it. B and C can be intermediate
milestones. No design has been selected yet. What M1 found for each of them is in the
[M1 report](milestones/M1-REPORT.md#what-m1-means-for-the-candidates). The first study of M2 covers
[registration and program start on Windows 11](research/windows11/SUBSYSTEM-ENTRY.md).

- **A.** Original NT environment-subsystem integration
- **B.** User-mode compatibility runtime on NT and Windows APIs
- **C.** Hybrid: a runtime with a separate user-mode subsystem server

Each is assessed on feasibility, public API availability, Windows version compatibility,
maintenance cost, performance, memory use, security, deployment, testability and
long-term sustainability.
