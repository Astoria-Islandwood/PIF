# SUA components on Windows 8

Source: the reference VM, Windows 8 Enterprise x64, build 9200, on 2026-12-28. Hashes were computed on
the VM and checked again after copying to private storage. Unless marked otherwise, entries are OBSERVED
on this one installation.

All files are version 6.2.9200.16384, except `PSXLIBC.DLL`, which is 10.0.7063.0 and matches the version
of the installed Utilities and SDK package.

## Inventory

Paths are relative to `C:\Windows`. "Sub" is the PE subsystem value.

| File | Arch | Sub | Exports | Own description |
| --- | --- | --- | --- | --- |
| `posix.exe` | x64 | 3 | 0 | SUA Subsystem Console Session Manager |
| `psxrun.exe` | x64 | 2 | 0 | SUA Subsystem Nonconsole Session Manager |
| `System32\psxss.exe` | x64 | 2 | 0 | SUA Subsystem Server |
| `System32\psxdll.dll` | x64 | 3 | 833 | SUA Subsystem Client DLL |
| `System32\psxdllsvr.dll` | x64 | 3 | 774 | SUA Subsystem Client DLL |
| `System32\PSXLIBC.DLL` | x64 | 2 | 937 | Dll for libc |
| `System32\suares.dll` | x64 | 3 | 0 | SUA Subsystem support DLL |
| `System32\drivers\psxdrv.sys` | x64 | 1 | 0 | SUA Subsystem Driver |
| `SysWOW64\psxdll.dll` | x86 | 3 | 829 | SUA Subsystem Client DLL |
| `SysWOW64\psxdllsvr.dll` | x86 | 3 | 769 | SUA Subsystem Client DLL |
| `SysWOW64\PSXLIBC.DLL` | x86 | 2 | 609 | Dll for libc |
| `SysWOW64\posixsscom.dll` | x86 | 2 | 8 | SUA Subsystem Client DLL |

Below `C:\Windows\SUA` there are 8058 files, including 124 x64 and 223 x86 images with PE subsystem
value 7. Three files could not be read and were not classified.

## What the imports show

An import shows that a component can call a function. It does not show when or why. The table lists direct
imports only. The client DLLs import `LdrLoadDll`, and the server and session managers import
`LoadLibraryExW`, so they can load further DLLs at run time. `psxdll.dll` does this with `kernel32.dll` in
[two cases](RUNTIME.md#layers). For the others it is UNKNOWN.

| Component | Imports | Reading |
| --- | --- | --- |
| `psxdll.dll`, `psxdllsvr.dll` | `ntdll.dll` only | The client side has no direct dependency on Win32 DLLs |
| `PSXLIBC.DLL` | `psxdll.dll` only | The dynamic C library is layered on the client DLL. Programs can also import `psxdll.dll` directly |
| `psxss.exe` | 15 DLLs, including `ntdll`, `kernel32`, `advapi32`, `samlib` and `ws2_32` | The server uses Win32 services as well as native ones |
| `posix.exe`, `psxrun.exe` | `kernel32`, `user32`, `ntdll` and others | Win32 programs that bridge to the subsystem |
| `posixsscom.dll` | `kernel32`, `msvcrt`, `ntdll` | Win32 code that talks to the server |
| `psxdrv.sys` | `ntoskrnl.exe` only, 31 functions | Creates a device, manages pools and lookaside lists, sets security |

- **Transport.** All four client DLLs import only the classic port calls `NtConnectPort` and
  `NtRequestWaitReplyPort`. `psxss.exe` imports both classic and ALPC server calls. `posix.exe` and
  `psxrun.exe` import both kinds of client call. All of them import section-mapping calls. M1 confirmed that
  programs use classic ports and shared memory, as in 1997, and that ALPC serves the session managers.
  See [PROCESS-MODEL.md](PROCESS-MODEL.md#messages-between-a-program-and-the-server).
- **Process creation.** `psxdll.dll` imports `RtlCloneUserProcess` and `RtlCreateUserProcess`. The first is
  the core of [`fork()`](PROCESS-MODEL.md#fork).
- **Signals.** `psxss.exe` imports `NtQueueApcThread` and the thread-context calls. The server uses both to
  [interrupt a program](PROCESS-MODEL.md#signals) for a signal.
- **Driver.** `psxdrv.sys` is registered as a file-system driver with demand start, and it was running.
  It is not a filesystem. It keeps times and flags that processes share through an open file. The server opens
  its device and hands the handles to programs. See [DEPENDENCIES.md](DEPENDENCIES.md#kernel-driver-psxdrvsys).
- **`posixsscom.dll`** exports functions including `ConnectToPSXSS`, `RequestToPSXSS`,
  `WaitForNotification`, `SuspendProcess` and `ResumeProcess`. It is the Windows end of the server's port for debuggers,
  `\PSXSS\DBGMSGPORT` (OBSERVED in its code). It can also tell whether a file is a POSIX program, a mixed-mode program or an ordinary
  Windows program. Which debugger loads it is not known. HYPOTHESIS: the Visual Studio add-in of SUA.
- **`psxdllsvr.dll`** looks like a second build of `psxdll.dll` for programs whose C library holds the locale (INFERRED). Only
  programs of the optional SVR-5 utilities were found to name it. They are not installed here. See [RUNTIME.md](RUNTIME.md#psxdlldll-and-psxdllsvrdll).

## Startup

CONFIRMED on this VM:

- `Session Manager\SubSystems` has `Posix = %SystemRoot%\system32\psxss.exe`. Both `Required` and
  `Optional` name `Posix`, and `PosixSingleInstance` is 1.
- `psxss.exe` runs in session 0. Its parent is `smss.exe`, and it started 8 seconds after boot.
- `init`, `inetd` and `cron` were running in session 0.

OpenNT in 1997 started the server on first use by default. Here it starts at boot, which fits the
`Required` entry. The entry comes from the installation: the SUA component manifest (`amd64_subsystem-for-unix-based-applications`,
version 6.2.9200.16384) tells Windows to append `Posix` to `Required` (OBSERVED in the
[M0 review](../codex/RESEARCH-LOG.md#t1-inventory-and-startup)). Other releases are UNKNOWN.

How the server registers itself, what it needs before it serves programs, and which parts of Windows know about POSIX is in
[DEPENDENCIES.md](DEPENDENCIES.md#session-manager-and-start). How a program is started is in
[PROCESS-MODEL.md](PROCESS-MODEL.md#launch-from-windows).

## SHA-256

The first three files belong to Windows 8 itself. They were copied to private storage on 2026-12-31 to study the start of programs.

| File | SHA-256 |
| --- | --- |
| `System32\smss.exe` | `04b671cf2f269a12b996633e83b397f2924ebbac425919d74e2bbc3013a238b5` |
| `System32\kernel32.dll` | `eedcab219f45b452529f053c300a8d869bcd5890f7bf7565432c3a59a0d0508e` |
| `System32\KernelBase.dll` | `a3799415d371e76d12f1c26752cf948ea296bc666887324155e250300df54c39` |
| `posix.exe` | `2f5e2a5f8afe60a39afe3e95ae0dc20323d7631ba40d18e898b3360a4c7d9ae8` |
| `psxrun.exe` | `b78c036e537c7247fe8252a9f87fef24310803e43843a7d706421037f43aa872` |
| `System32\psxdll.dll` | `33a9763c300d0bfc53e829258c16b6152693cea8adbcad0efaf65c11f791bdf2` |
| `System32\psxdllsvr.dll` | `a3fad24fc5878a1828a5c3a0abd87da91e3f787919cabee69671679b1b1216e2` |
| `System32\PSXLIBC.DLL` | `0226eb0c83ab7074631f3ef5889f5345e2adad9255e5ed172bd8fad31dc4543c` |
| `System32\psxss.exe` | `bd22ae29fe5dd20b8540c7512eeae5594e064a5a9ee2a5f2b7f6b9a96beec7b6` |
| `System32\suares.dll` | `739be74a5d5291ec7503cc5e7260efb0eca828745d7a7a2dfbc340ff32bd55bf` |
| `System32\drivers\psxdrv.sys` | `f1f5f6bb2b14d626433b8049a587f6ef81095404be27cb5bf013c1fcb2964727` |
| `SysWOW64\posixsscom.dll` | `ef3328922e5c6964f96132482626b88eb490d98f226b1a3450ee0a7f178c0ba3` |
| `SysWOW64\psxdll.dll` | `ff9123a70ca47fe93b2f8bd1ede38aa5ed65a04c5675fb74779639fcf6230253` |
| `SysWOW64\psxdllsvr.dll` | `834c12c2b1d5552c61951767c3543152c59acd34b49be5dab0e031383f88eaed` |
| `SysWOW64\PSXLIBC.DLL` | `7762bf3e561d9d726ca7d1aa9578a395c1c9249791c2a896c31ecb7e1ff06374` |
