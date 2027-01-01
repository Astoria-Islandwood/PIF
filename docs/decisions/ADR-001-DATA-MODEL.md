# ADR-001: Data model of the PIF application environment

| | |
| --- | --- |
| **Status** | **Proposed.** [Reviewed by Codex](../research/codex/ABI-REVIEW.md), which advises keeping it Proposed until the tests below are done. [Group T1](#result-of-t1) passed and is accepted. T2 to T4 are open. Needs the project owner's approval |
| **Date** | 2026-12-28 |
| **Question** | Q10 in the [question register](../research/QUESTIONS.md) |
| **Evidence** | [DATA-MODEL.md](../research/posix/DATA-MODEL.md), [HISTORICAL-ABI.md](../research/interix/HISTORICAL-ABI.md) |

No public PIF type may be fixed on the basis of this document while it is Proposed.

## Context

- Windows on x64 is LLP64: `long` has 4 bytes. MSVC offers nothing else.
- SUA gave its x64 programs LP64, through source rewriting.
- POSIX does not require LP64, but LLP64 matches none of its named programming environments.
- SUA's x64 ABI has a 32-bit `time_t`. POSIX.1-2024 requires at least 64 bits. One ABI cannot serve both.
- Matching size, alignment and offsets do not make a structure safe to share. `struct timespec` matches in all
  three between SUA and MSVC on x64, yet the
  [widths of its members are swapped](../research/posix/DATA-MODEL.md#same-layout-different-meaning).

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
| Works with installed tools | Yes | Objects and boundary calls yes, [tested](#result-of-t1). C library, start code and C++ not tested | Same as B, and the backend yes |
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
4. **Use only fixed-width types at the boundary, and convert explicitly.** No `long`, `time_t`, `long double`,
   `wchar_t`, `va_list` or variadic call may cross it. No structure is copied because its layout looks equal. See
   [the boundary contract](#boundary-contract).
5. **Do not redefine `long`**, by macro or by source rewriting.
6. **Keep A as the fallback** if the tests for B fail. Rule 4 lets the backend serve either choice.

The runtime prototype planned for M3 can then start with MSVC as backend code, without deciding the application side.

### Boundary contract

These rules must be written out in full before any boundary call is defined:

- The interface is C, has a version number, and uses fixed argument lists.
- For each structure it states the signedness, width, offset and alignment of every member, the packing, and the
  text encoding and length rules for buffers.
- A value that does not fit the other side is an error, and nothing is changed. An unknown version is refused.
- Memory is freed by the side that allocated it. Formatting, `va_list`, C++ exceptions and C run-time objects stay on
  their own side.
- Pointers cross only within one process. Messages to a server use offsets or identifiers.
- Error codes, `errno`, callbacks, handles and cancellation each have a stated owner.

## Consequences

- PIF needs its own headers for applications. They cannot include the Windows headers.
- Application code and backend code must be separate modules with separate headers.
- Applications depend on a second compiler, and for C++ also on a [second linker](#first-stage-of-t2). They must be packaged or documented.
- A 32-bit application model is not covered. POSIX allows ILP32, and SUA offered it. This needs its own decision.
- The size of `wchar_t` is open: 2 bytes in SUA and on Windows, 4 on conventional UNIX.

## Tests required before acceptance

| Test | Question | Result that would change the proposal |
| --- | --- | --- |
| Compile and link a freestanding LP64 object with Clang, and call it from MSVC code | Does the target produce usable Windows objects? | It cannot be linked or debugged |
| Pass every boundary type in both directions between separately built modules, with fixed argument lists, structures and callbacks. Try variadic calls too, as a diagnostic only | Do the calling conventions agree? | Fixed calls differ |
| Send time values both ways through the boundary, with the padding filled: seconds -1 with 1 nanosecond, and seconds 2147483648. Send a file size above 4 GiB. Compare the values on each side, not only the layout | Is the conversion correct? | It cannot be made reliable |
| Send an unknown version, a value that does not fit, and text with an embedded zero byte | Are errors refused without a partial change? | They cannot be detected |
| Unwind a C++ exception through the application side | Is C++ practical? | It is not, and C++ is required |
| Build a small text tool, an archiver and a process-heavy tool under LLP64 and LP64, and count patches and failures | How large is the benefit of LP64? | LLP64 needs few patches |
| Measure direct calls, conversion alone and whole file operations, against a budget agreed beforehand | Is the split affordable? | The cost dominates common calls |

The tests that involve LP64 code need a Clang compiler. Clang 20.1.8 came with Visual Studio 2026. The owner approved its use for T1 on 2027-01-01. Of the [targets for Windows](../research/posix/DATA-MODEL.md#clang-targets-for-windows) that were checked, one gives LP64.

### Proposed order of the tests

Proposed on 2027-01-01. T1 is done. Of T2, only the first stage is done. T3 and T4 were not started. All groups can run on the host without a change of its settings.

| Group | Tests of the table | Needs | What it decides |
| --- | --- | --- | --- |
| **T1. Objects and boundary** | The first four | Done, with own code and the installed Clang | Whether this Clang target and MSVC exchange data reliably. **First, because the other groups depend on it** |
| **T2. C++** | Unwinding | T1. [Planned](../research/posix/CPP-EXCEPTIONS-TEST-PLAN.md) in four stages. Stage 1, which only compiles and reads, [is done](#first-stage-of-t2). No exception was run | Whether C++ programs are practical |
| **T3. Real programs** | The three tools | Permission to download their sources, and a check of their licences. The LP64 side also has **no C library yet**, so at first only compiling and counting patches is possible. Running them needs a small library, or M3 | Whether LP64 is worth the work |
| **T4. Cost** | The measurements | T1, and a budget that is agreed beforehand | Whether the split is affordable |

T1 alone cannot accept this ADR, and a single failure in it cannot reject LP64:

- Only one Clang target gives LP64 here. A failure is first a result about **this target and this version**, and its cause has to be found.
- The variadic calls are a diagnostic. [The boundary](#boundary-contract) does not use them, so their failure does not count against the proposal.
- Option A, the fallback, is proposed only if fixed calls or the conversion of values cannot be made reliable, and no other practical way to build the LP64 side is found.

### Result of T1

**All four tests of this group passed on 2027-01-01** (OBSERVED, one computer, Clang 20.1.8 and MSVC of Visual Studio 2026). The test is [`lp64-boundary`](../../tests/abi/lp64-boundary/README.md).
Three reviews found wrong programs that it accepted. The test is corrected, and the results are the same.

| Question | Result |
| --- | --- |
| Does the target produce usable Windows objects? | Yes, for the C code of this test. The linker of MSVC joins them into a program and into a DLL, but [not if C++ inline functions are in them](#first-stage-of-t2). A Windows debugger shows names, lines and values. The target needs [three things](../../tests/abi/lp64-boundary/README.md#what-the-lp64-target-needs) that PIF would have to supply or set |
| Do the calling conventions agree? | Yes, for all tested fixed calls, structures, results and callbacks in both directions, with and without optimization. The variadic calls worked too, but stay outside the boundary |
| Is the conversion correct? | Yes, for negative and large times and for sizes above 4 GiB. A copy of the bytes in place of a conversion gave wrong nanoseconds |
| Are errors refused without a partial change? | Both sides rejected the tested invalid inputs, and the stored data matched the copies made before each call. Each side checks everything before it changes anything |

So nothing in T1 speaks against options B and C. It does not show that LP64 is worth its cost, or that C++, a C library or a program with subsystem 7 works with this target. **The status stays Proposed.**

### First stage of T2

On 2027-01-01, C++ code was compiled and linked, and its exception tables were read from the finished files. Nothing was started. The test is [`lp64-exceptions`](../../tests/abi/lp64-exceptions/README.md) (OBSERVED, Clang 20.1.8):

- The tables are right, with the option `-fseh-exceptions` and the linker `lld-link -lldmingw`.
- **The linker of MSVC refuses C++ objects with inline functions that need a table.** So option B needs a second linker for applications, not only a second compiler. Both come with Visual Studio 2026.
- `thread_local` is refused with every option that was tried. This is a real gap for C++ programs, and for C programs with `_Thread_local`.

Whether an exception can be thrown and caught is still open.

## Questions and the reviewer's answers

The [full answers](../research/codex/ABI-REVIEW.md#answers-to-the-four-adr-questions) are in the review. They are advice;
the owner decides.

| Question | Answer in short |
| --- | --- |
| Does LLP64 match no POSIX.1-2024 programming environment, and is an ILP32 default a valid alternative? | Yes to both. An ILP32 default should use large offsets and a wide `time_t` |
| May the main ABI give up SUA binary compatibility? | Yes. Keep the old layouts as a separate reference profile, for M12 |
| Should 32-bit applications be in scope? | Keep x86 in reference tests. Defer a 32-bit SDK until a real need exists |
| Is an existing Clang target acceptable? | Yes, for an experiment. Its licence, SDK, startup code and libraries need checking before adoption |
