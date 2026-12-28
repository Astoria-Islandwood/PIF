# M0 report: research baseline

**Status: awaiting the owner's acceptance.** Date: 2026-12-28. The two parts have separate results:

| Part | Review result | State |
| --- | --- | --- |
| Historical baseline | [Approved with conditions](../reviews/M0-REVIEW-R2.md) at `7befedc`; all six corrections verified | Ready for the owner's decision. The reviewer supports starting M1 |
| Added ABI study | [Changes requested](../research/codex/ABI-REVIEW.md) at `7befedc` | [Corrected](../reviews/M0-RESPONSE.md#second-review), awaiting re-review. ADR-001 stays Proposed |

The Windows 8 reference VM runs a working, genuine NT environment subsystem: Windows' own Session Manager
starts the POSIX server. SUA programs were built for x86 and x64, and their behaviour was recorded. No
component has been disassembled yet, so its internals remain open.

| Task | State |
| --- | --- |
| M0.1 Host verification | Done |
| M0.2 Reference VM verification | Done. The C shell is present but was not run |
| M0.3 Reference inventory | Done |
| M0.4 POSIX experiments | Done |
| M0.5 Architecture report | This document |
| Added: data model and ABI investigation | Corrected after review; [ADR-001](../decisions/ADR-001-DATA-MODEL.md) is Proposed |

Evidence classes are CONFIRMED, OBSERVED (seen on this VM only), INFERRED, HYPOTHESIS and UNKNOWN. Source
identifiers such as R1 refer to [REFERENCES.md](../REFERENCES.md).

## Verified environment

- **Host:** Windows 11 build 26300 x64, Visual Studio 2026, MSVC 14.51, CMake 4.3.4.
- **Analysis:** REA 7.2.0 drives IDA Professional 9.1. Decompilation was checked on x86 and x64 programs
  with known source.
- **VM:** Windows 8 Enterprise x64 build 9200, SUA enabled, SUA SDK 10.0.7063.0, Visual Studio 2012
  Update 5, Korn shell. `uname` reports Interix 6.2.

Details are in [ENVIRONMENT.md](../ENVIRONMENT.md).

## Repository status

The first version of this baseline is commit `400ad16` on `main`. Nothing has been pushed. The GitHub repository is public, so machine
details, reference binaries and raw logs are kept outside it.

## Architecture overview

| Finding | Class |
| --- | --- |
| `smss.exe` starts `psxss.exe` at boot, from a `Posix` value under `Session Manager\SubSystems` | CONFIRMED on this VM |
| The 1997 design of server, client DLL and console manager is still present (R1) | CONFIRMED on this VM |
| POSIX programs are PE images with subsystem value 7, for x86 and x64 | CONFIRMED |
| The client DLL directly imports only `ntdll.dll`, while the server also uses Win32 services | OBSERVED |
| Programs reach the server through classic ports and shared memory | HYPOTHESIS from imports; documented for 1997 (R1) |
| `fork()` uses `RtlCloneUserProcess` | HYPOTHESIS from imports |
| The SUA package itself adds `Posix` to the `Required` list | OBSERVED in the component manifest |
| A small kernel driver, `psxdrv.sys`, is loaded; its purpose | OBSERVED; UNKNOWN |

The diagram is in [ARCHITECTURE.md](../ARCHITECTURE.md).

## Component inventory

Twelve files were found, eight for x64 and four for x86. All were copied to private storage and matched
their hashes. The SUA tree holds a further 124 x64 and 223 x86 POSIX images. See
[COMPONENTS.md](../research/interix/COMPONENTS.md).

## POSIX test results

- The owner's sample passes: `uname`, `getpid`, `pipe`, `fork`, `write`, `read`, `close`, `waitpid`.
- The probe covers all 11 requested calls. Seven deliberate error cases returned the expected `errno`.
- The probe cannot damage existing files and cannot hang. Both are tested on x86 and x64.
- The VS 2012 and `cc` builds for x86 gave identical output. x86 and x64 differ only in type sizes and
  machine name.

These are basic cases and do not demonstrate POSIX conformance. See
[COMPATIBILITY.md](../COMPATIBILITY.md).

## Main finding: SUA uses LP64 on x64

In x64 SUA programs `long` has 8 bytes, as on UNIX. In ordinary Win64 programs it has 4. The Microsoft
compiler has no such mode in any version tested. SUA's `cc` rewrites `long` to `long long` in the
preprocessed source before compiling it.

This affects PIF directly. Much UNIX source assumes that `long` can hold a pointer. If PIF uses plain MSVC
types, such code can break. If PIF adopts LP64, it needs its own compiler step, and its types will differ
from those of the Windows headers.

The added investigation measured this in detail:

- POSIX.1-2024 does not require LP64, but Windows' LLP64 model matches none of its named environments.
- SUA's x64 ABI has a 32-bit `time_t`, which POSIX.1-2024 no longer allows. One ABI cannot serve old SUA
  binaries and modern POSIX source.
- SUA and MSVC pass arguments in the same way on x64 in the call shapes that were tested.
- Both normal SUA builds, x86 and x64, read file sizes correctly. Only a build with the rewriting deliberately turned
  off (`-N nol2ll`) read a wrong size, without any compiler error.
- On x64, `struct timespec` has the same size, alignment and offsets in SUA and MSVC, but the widths of its members
  are swapped. A boundary must therefore convert values, not copy structures.

See [HISTORICAL-ABI.md](../research/interix/HISTORICAL-ABI.md) and [DATA-MODEL.md](../research/posix/DATA-MODEL.md).

## Assumptions checked

| Assumption | Result |
| --- | --- |
| The VM has a working POSIX subsystem | Correct |
| REA, IDA and the needed decompilers work | Correct |
| `psxss`, `psxdll`, `psxdllsvr`, `psxdrv`, `psxrun`, `posix` and `posixsscom` exist | Correct; `posix.exe` and `psxrun.exe` are in `C:\Windows`, not `System32` |
| The server starts on first use, as documented for 1997 | Incorrect on this VM: it starts at boot |
| SUA is a purely user-mode design | Incorrect: a kernel driver is loaded |
| `long` has the Windows size in x64 SUA programs | Incorrect: it has 8 bytes |
| Existing SSH keys give access to the VM | Incorrect: password login is needed |
| The repository volume can host filesystem tests | Incorrect: it is exFAT |

## Unknowns

- What `psxdrv.sys` does, and which operations need it.
- What separates `psxdllsvr.dll` from `psxdll.dll`.
- Which ports and sections programs, session managers and the server actually use.
- Whether Windows 11 can still start a third environment subsystem.

The full list is in the [question register](../research/QUESTIONS.md).

## Technical risks

1. **Subsystem support on Windows 11.** Architecture A depends on it. Leftover registry values and `ntdll`
   exports exist, but nothing shows that the mechanism still works.
2. **Kernel dependency.** If essential semantics live in `psxdrv.sys`, a user-mode runtime cannot fully
   reproduce them. A new driver would raise signing, security and maintenance costs.
3. **Undocumented interfaces.** SUA relies on native calls that Microsoft does not document as stable.
4. **Data model.** Choosing LP64 or LLP64 late would break the public API.
5. **Single reference.** All behavioural evidence comes from one VM. No snapshot has been confirmed.

## Recommended next milestone

Start M1 with `psxdrv.sys`. It is small, and its role largely decides between architectures A, B and C. Then
confirm the transport and the `fork()` mechanism. No architecture should be selected before that.

## Questions for independent ChatGPT review

The review [answered or advised on](../research/codex/OPEN-QUESTIONS.md#answers-to-the-six-m0-questions) all six
questions. Two are settled: the SUA package itself adds `Posix` to `Required`, and SFU 3.0 was released to
manufacturing in May 2002. The others continue in the question register: component roles (Q2, Q3), the x64 data
model and its compiler (Q10), and the behaviours that separate a subsystem from a runtime (M2).
