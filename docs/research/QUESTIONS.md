# Research question register

| ID | Question | State | Next step |
| --- | --- | --- | --- |
| Q1 | Which SUA components, versions and architectures are on the VM? | ANSWERED: see [COMPONENTS.md](interix/COMPONENTS.md) | None |
| Q2 | What do `psxdllsvr.dll`, `psxdrv.sys`, `psxrun.exe` and `posixsscom.dll` do? | PARTLY: all are present. `psxrun.exe` is the non-console session manager | M1: static analysis |
| Q3 | Which POSIX operations need the kernel driver? | UNKNOWN. The driver is small and was running | M1: analyse `psxdrv.sys` and find what opens its device |
| Q4 | How is the subsystem registered on Windows 8? | ANSWERED: a `Posix` value under `Session Manager\SubSystems`; `smss.exe` starts it | None |
| Q5 | Which compilers work, and what does `cc` pass to them? | ANSWERED for VS 2012 x86 and x64. No GCC program is installed, only part of its directory tree | None |
| Q6 | Do generated executables carry PE subsystem value 7? | ANSWERED: yes, x86 and x64 | None |
| Q7 | Does SUA behave as POSIX requires for the M0.4 calls? | PARTLY: no discrepancy seen in the basic cases | Compare with the text of R10 |
| Q8 | Are LPC and shared memory still the transport in SUA? | INFERRED from imports | M1: confirm by analysis |
| Q9 | Does Windows 11 keep any usable path for a third environment subsystem? | UNKNOWN; see below | M2 |
| Q10 | Should the PIF SDK offer LP64 on x64, and how, given that MSVC has no such mode? | OPEN; needs an owner decision | Before M8, and before any public type is fixed in M3 |
| Q11 | Is `Posix` in `Required` the installer's default or a later change? | UNKNOWN | Ask the owner; compare with a clean installation |
| Q12 | Is `fork()` built on `RtlCloneUserProcess`? | INFERRED from imports | M1 |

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
