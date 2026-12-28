# ADR-001: Data model of the PIF application environment

| | |
| --- | --- |
| **Status** | **Proposed.** Needs independent review and the project owner's approval |
| **Date** | 2026-12-28 |
| **Question** | Q10 in the [question register](../research/QUESTIONS.md) |
| **Evidence** | [DATA-MODEL.md](../research/posix/DATA-MODEL.md), [HISTORICAL-ABI.md](../research/interix/HISTORICAL-ABI.md) |

No public PIF type may be fixed on the basis of this document while it is Proposed.

## Context

- Windows on x64 is LLP64: `long` has 4 bytes. MSVC offers nothing else.
- SUA gave its x64 programs LP64, through source rewriting.
- POSIX does not require LP64, but LLP64 matches none of its named programming environments.
- SUA's x64 ABI has a 32-bit `time_t`. POSIX.1-2024 requires at least 64 bits. One ABI cannot serve both.

## Options

**A. MSVC-native LLP64 runtime.** Applications and runtime use the Windows data model.

**B. Dedicated LLVM/Clang LP64 target.** Applications are compiled by a compiler whose `long` has 8 bytes.

**C. Dual ABI.** Applications see an LP64 environment. The Windows backend stays LLP64. A boundary with explicit
widths separates them.

B and C are not true alternatives. C describes how the system is divided, and its LP64 side still needs a
compiler. B is one way to supply it. B without C would have to use Windows headers and DLLs from LP64 code,
which the headers do not support unchanged.

## Evaluation

| Criterion | A. LLP64 | B. Clang LP64 target | C. Dual ABI |
| --- | --- | --- | --- |
| Works with installed tools | Yes | No. Clang is not installed | Backend yes, application side no |
| UNIX source that assumes LP64 | Must be patched. Failures can be silent | Compiles with the expected widths | Same as B |
| POSIX.1-2024 environments on x64 | Matches none | Widths can match `LP64_OFF64` | Widths can match `LP64_OFF64` |
| Use of Windows headers and DLLs | Direct | Difficult in application code | Direct in the backend only |
| Historical precedent | None in SUA | None | Similar to SUA (INFERRED) |
| Main technical risk | Silent truncation in ported code | Variadic calls, `long double`, C++ run-time library, debugging | Errors at the boundary |
| Maintenance | Lowest for PIF, highest for ports | Depends on one compiler target | Highest for PIF: two models to test |
| Performance and memory | UNKNOWN | UNKNOWN | UNKNOWN: boundary conversion is not measured |
| Later change | Moving to LP64 breaks every binary | Moving away breaks every binary | The backend can stay unchanged |

None of the options runs existing SUA binaries. That needs SUA's own type sizes and is a separate goal.

## Proposed decision

1. **Take C as the design direction**, with LP64 for x64 applications and LLP64 behind the boundary.
2. **Treat B as the leading candidate for compiling the LP64 side**, subject to the tests below. Do not start a
   custom compiler.
3. **Use a 64-bit `time_t` and `off_t`** in the PIF SDK. Do not aim for binary compatibility with SUA
   programs in the same ABI.
4. **Use only fixed-width types at the boundary.** No `long`, `time_t`, `long double`, `wchar_t` or `va_list`
   may cross it.
5. **Do not redefine `long`**, by macro or by source rewriting.
6. **Keep A as the fallback** if the tests for B fail. Rule 4 lets the backend serve either choice.

The runtime prototype planned for M3 can then start with MSVC as backend code, without deciding the application side.

## Consequences

- PIF needs its own headers for applications. They cannot include the Windows headers.
- Application code and backend code must be separate modules with separate headers.
- Applications depend on a second compiler, which must be packaged or documented.
- A 32-bit application model is not covered. POSIX allows ILP32, and SUA offered it. This needs its own decision.
- The size of `wchar_t` is open: 2 bytes in SUA and on Windows, 4 on conventional UNIX.

## Tests required before acceptance

| Test | Question | Result that would change the proposal |
| --- | --- | --- |
| Compile and link a freestanding LP64 object with Clang, and call it from MSVC code | Does the target produce usable Windows objects? | It cannot be linked or debugged |
| Pass every boundary type in both directions, including variadic calls and structures | Do the calling conventions agree? | They differ outside the variadic case |
| Unwind a C++ exception through the application side | Is C++ practical? | It is not, and C++ is required |
| Build a small text tool, an archiver and a process-heavy tool under LLP64 and LP64, and count patches and failures | How large is the benefit of LP64? | LLP64 needs few patches |
| Measure the cost of a boundary call | Is the split affordable? | The cost dominates common calls |

The first three need a Clang compiler, whose installation needs the owner's approval.

## Questions for the reviewers

1. Is it correct that LLP64 matches no POSIX.1-2024 programming environment, and that an ILP32 default would be a
   valid alternative?
2. Is it acceptable to give up SUA binary compatibility in the main ABI?
3. Should 32-bit applications be in scope at all?
4. Is an existing Clang target acceptable, given its different `long double` and `va_list`?
