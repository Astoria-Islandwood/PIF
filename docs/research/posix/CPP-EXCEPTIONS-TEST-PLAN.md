# Test plan: C++ exceptions in LP64 code on Windows

Group T2 of [ADR-001](../../decisions/ADR-001-DATA-MODEL.md#proposed-order-of-the-tests). Date: 2027-01-01. Reviewed once by Codex on the same day; the five findings, T2-PLAN-01 to -05, are corrected here. **Stage 1 is accepted by the owner on 2027-01-02**, after its reviews (T2-S1-01 to -07, all closed), see its [result](#result-of-stage-1). **The program for SUA ran completely and is accepted by the owner on 2027-01-02**, see [its answers](#the-same-questions-to-sua-before-b6-and-c5-are-fixed). Stages 2 to 4 and every download are not approved. ADR-001 stays Proposed.

"Source" means read in the public source code of LLVM 20.1.8, the version of the installed Clang. The build in Visual Studio can differ from it, so stage 1 checks these points first.
Every prediction is INFERRED. Stage 1 confirmed points 1, 2, 3 and 7 for the installed Clang.

## Question

Can C++ code with a `long` of 8 bytes throw and catch exceptions on Windows, with the installed Clang target `x86_64-pc-windows-cygnus`?

**The answer expected is yes, but not with the default options and not without a run-time library.** The installed tools have no such library for this target.

## How it works

Four parts have to fit together:

| Part | Who supplies it | State |
| --- | --- | --- |
| Tables that describe each function | Clang | T1 showed that Windows can walk through the code. Tables for `catch` were not tested |
| The search for a `catch`, and the way back to it | Windows: [`RaiseException`](https://learn.microsoft.com/windows/win32/api/errhandlingapi/nf-errhandlingapi-raiseexception), [`RtlUnwindEx`](https://learn.microsoft.com/windows/win32/api/winnt/nf-winnt-rtlunwindex) and the [handler of each function](https://learn.microsoft.com/cpp/build/exception-handling-x64#language-specific-handler) | Documented |
| Functions named `_Unwind_...`, which connect the two | A run-time library | **Missing** |
| Functions named `__cxa_...`, the *personality* that reads the tables, and the type information | A run-time library, by the [C++ ABI](https://itanium-cxx-abi.github.io/cxx-abi/abi-eh.html) that Clang uses for this target | **Missing** |

`ntdll.dll` on the host exports `RtlRaiseException`, `RtlUnwindEx`, `RtlVirtualUnwind`, `RtlLookupFunctionEntry` and `RtlCaptureContext` (OBSERVED in its export table). So the Windows part may also work in a program that has only `ntdll.dll`.

## What the reading found

**1. The default names the wrong personality (source).**

- For this target, the driver of Clang 20 [chooses a general tool chain](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/Driver/Driver.cpp#L6682-L6691), and that [sets no exception model](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/Driver/ToolChain.cpp#L1085-L1088).
- Without a model, Clang [names `__gxx_personality_v0`](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/CodeGen/CGException.cpp#L176-L189). But the code generator still [writes Windows tables](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/llvm/lib/Target/X86/MCTargetDesc/X86MCTargetDesc.cpp#L452-L454).
  Windows would then call this function with arguments that it does not expect.
- The option `-fseh-exceptions` [sets the model](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/Driver/ToolChains/Clang.cpp#L7471-L7483). The name becomes `__gxx_personality_seh0`, which has the arguments of Windows.
  The option also [defines `__SEH__`](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/Frontend/InitPreprocessor.cpp#L1028-L1031), which changes the size of the exception header in `unwind.h`.
- Clang 21 has [its own tool chain](https://github.com/llvm/llvm-project/blob/llvmorg-21.1.0/clang/lib/Driver/ToolChains/Cygwin.h) for this target. In the [current development version](https://github.com/llvm/llvm-project/blob/main/clang/lib/Driver/ToolChains/Cygwin.cpp), it chooses the Windows model for x64 by itself.

**2. `thread_local` is probably refused, with any option (source).** The target [says that it has no thread-local storage](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/Basic/Targets/X86.h), and the front end then [reports an error](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/Sema/SemaDecl.cpp#L7842-L7855).
Emulated storage does not help: for this target it is [already the default](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/llvm/include/llvm/TargetParser/Triple.h#L1118-L1124), and the front end does not ask for it.
C++ has had `thread_local` since 2011, so this would be a real gap for programs. It is not about exceptions, but it belongs to the question whether C++ is practical.

**3. Constructors of global objects need start code (source).** They go into a [section `.ctors`](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/llvm/lib/CodeGen/TargetLoweringObjectFileImpl.cpp#L1938-L1950), and `main` [calls a function `__main`](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/llvm/lib/Target/X86/X86ISelDAGToDAG.cpp#L1780-L1791). MSVC uses another section. So start code of MSVC does not run them (INFERRED).

**4. An exception that nobody catches needs care.** C++ requires a call of [`std::terminate`](https://eel.is/c++draft/except.terminate). The [library of LLVM](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/libunwind/src/Unwind-seh.cpp#L351-L367) makes it when `RaiseException` returns.
By its documentation, Windows normally ends the program instead. Then `terminate` and `abort` are never called, and the program does not end with the signal that POSIX expects. PIF needs one of these:

| Way | What it is | Open |
| --- | --- | --- |
| A last handler at the start of each thread | The start code of MinGW [has one](https://github.com/mirror/mingw-w64/blob/master/mingw-w64-crt/crt/crt_handler.c#L181-L195) that lets such an exception return | It must be at each start, so also for threads that others create |
| A [filter for the process](https://learn.microsoft.com/windows/win32/api/errhandlingapi/nf-errhandlingapi-setunhandledexceptionfilter) | By its documentation, one call covers all threads, present and future | It is in `kernel32.dll`, it is not called under a debugger, and another part of the program can replace it. Whether it works in subsystem 7 is UNKNOWN |
| A search before the throw | The run-time library looks for a `catch` itself, with `RtlVirtualUnwind`, and calls `terminate` if there is none | It costs a second search |

Stage 2 measures the first two with the same cases. It does not choose for PIF.

**5. A throw is also a Windows exception, if the library uses `RaiseException`.** Then a debugger hears of it first, and so does a vectored handler. Two of the [ways to receive faults](../windows11/SUBSYSTEM-ENTRY.md#tested-faults) use these places, so they have to recognize such an exception and let it pass.
The code is a choice of the library: LLVM uses [`0x20474343`](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/libunwind/src/Unwind-seh.cpp#L44-L47) for a throw, and `0x21474343` on the way back. **This says nothing about another library.** The one for this test has its own code, and its behaviour has to be measured.
The exception port is asked after the handlers of the program, so it should not see an exception that the program catches.

**6. What happens to an exception of the other side is also a choice of the library.** In LLVM, the [handler](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/libunwind/src/Unwind-seh.cpp#L97-L103) ignores every exception that is not its own, so the destructors of the LP64 side would be skipped. The C++ ABI lets a library also catch foreign exceptions.
The other way, [`catch(...)` with `/EHs`](https://learn.microsoft.com/cpp/build/reference/eh-exception-handling-model#arguments) catches only C++ exceptions. Whether MSVC counts those of Clang among them is not stated. The [boundary contract](../../decisions/ADR-001-DATA-MODEL.md#boundary-contract) does not depend on any of this, because exceptions stay on their own side.

**7. The name of a type does not always identify it (source).** In a program and its DLLs, the same class has several descriptions at different addresses. So the library of LLVM [compares the names](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/libcxx/include/typeinfo#L175-L177) on Windows.
But two unrelated classes in unnamed namespaces can have the same name, and [nothing in the name](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/clang/lib/CodeGen/ItaniumCXXABI.cpp#L3523-L3542) marks them as private. In two DLLs, a library that compares only names would take one for the other. Stage 1 looks at the names, and B9 tests the case.

**SUA.** How its x64 programs handled C++ exceptions was UNKNOWN when this plan was written. The [answers](#the-same-questions-to-sua-before-b6-and-c5-are-fixed) came on 2027-01-02. Its SDK has a `libstdc++.a` and a header `eh.h` in the style of Microsoft (OBSERVED in listings of M0).

## Which run-time library

| Way | For | Against |
| --- | --- | --- |
| **A. A small one, written for the test** | Needs no download. Shows whether compiler, linker and Windows work together. Errors are easy to place | It is not a real library, so it does not show that one can be ported |
| B. `libunwind` and `libc++abi` of LLVM 20.1.8 | Real code, and a likely choice for PIF later | Cannot be built here now, see below |
| C. The libraries of GCC | Widely used | Made for other run-time environments and under another licence. Not studied |

**Why B is not possible yet.** Its Windows part is [chosen by `_WIN32`](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/libunwind/src/config.h#L31-L35), which this target does not define. It [includes Windows headers](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/libunwind/src/Unwind-seh.cpp#L17-L29), which are
[wrong with a `long` of 8 bytes](DATA-MODEL.md#what-an-lp64-environment-on-windows-breaks). It also needs headers of a C library, which the LP64 side does not have.

**Recommendation: A now, B when PIF has a small C library.** For B, the files would be `libunwind-20.1.8.src.tar.xz` (120,780 bytes) and `libcxxabi-20.1.8.src.tar.xz` (585,796 bytes) from the
[release page of LLVM](https://github.com/llvm/llvm-project/releases/tag/llvmorg-20.1.8), and probably headers from `libcxx-20.1.8.src.tar.xz` (4,455,756 bytes). They are not needed for this plan.

Way A is split like PIF itself:

- **Windows side, MSVC:** the `_Unwind_...` functions and the function that Windows calls. Only this side uses Windows headers.
- **LP64 side, Clang:** the `__cxa_...` functions, the reading of the tables, and the type information.
- Between them there are only pointers and numbers of fixed width.

It is written from the public documents of the C++ ABI and of Windows, not from the source of a library. It needs about ten functions on each side. It is test code, and not the start of a PIF library.

**State of each thread.** C++ needs two values for each thread: the exceptions caught at the moment, and the number of those that are not caught yet. The LP64 side cannot keep them, because `thread_local` is refused. So the Windows side keeps the 16 bytes in a variable with `__declspec(thread)`, and hands out their address.
Windows creates and frees this memory with the thread. Whether that also works in subsystem 7 with only `ntdll.dll`, and after `fork`, is UNKNOWN. Stage 4 asks the first. PIF may keep them in its own data of a thread instead.

## Stages

Each stage needs the one before it. Every expected line is written down before the first run.

### Stage 1: compile and read, nothing runs

No program built here is started. **Order:** first compile, then list the missing names, and only then link. The library does not exist yet, so the link uses **stubs**: one for each missing name, all in one file, and each would end the program at once if it were called.
So stage 1 shows that the parts fit together as files. It cannot show that an exception works. Stage 2 replaces the stubs with a real library and links again.

| No. | Check | Expected |
| --- | --- | --- |
| A1 | The personality without and with `-fseh-exceptions`, and the macro `__SEH__` | As in point 1 above |
| A2 | The Windows tables of functions with `catch`, with a destructor, with `noexcept`, and with neither | The first three have a handler and data for it, the last has none |
| A3 | `thread_local` in C++ and `_Thread_local` in C, also with `-femulated-tls` | Refused each time |
| A4 | A global object with a constructor, and a `main`, with and without `-ffreestanding` | `.ctors`. `main` calls `__main`, but not with `-ffreestanding`, because `main` is then an ordinary function |
| A5 | The names that each kind of C++ code needs from a library | A list for each kind, written down before. It decides what the library of stage 2 has to contain |
| A6 | **Only linking, with the stubs:** the linker of MSVC joins the objects. The function table and the data of each function are read from the finished files | The table is sorted and complete. Each handler is the personality. Each `catch` names the right type, and its address is corrected when the file is loaded somewhere else |
| A7 | Size, alignment and members of the exception object on both sides | The same: 64 bytes, a multiple of 16. Without `-fseh-exceptions`, 32 bytes |
| A8 | The 16 bytes of each thread on the Windows side | The finished file has a directory for thread-local storage |
| A9 | The names of the types in two DLLs: one shared class, and two private ones with the same spelling | The private ones have the same name, and nothing in the file format but their linkage tells them apart |

**Stop after stage 1,** record the results and wait for a review. If A1, A2, A6 or A7 is not as expected, stage 2 is not ready.

#### Result of stage 1

Done on 2027-01-01 with the test [`lp64-exceptions`](../../../tests/abi/lp64-exceptions/README.md). Nothing that was built was started. **All is as expected, except A6** (OBSERVED):

- **The linker of MSVC refuses objects with inline functions that need a table.** T1 could not show this, because its C code has no such functions. `lld-link`, which is installed too, accepts them, but **without a warning it leaves their tables out**, unless the option `-lldmingw` is given. With it, all tables of this test are right.
- With this option, one entry for a removed copy of an inline function can stay in the function table. In the two programs of the test, it covers no code. With a function above 4096 bytes, it did. The cause is a defect of LLVM 20 that is corrected in LLVM 21 (source).

So the files for LP64 code need `lld-link -lldmingw`. By the rule above, stage 2 was not ready with the linker of MSVC. **It is ready with this one, and the review agreed.** For stage 2 this means:

| Point | Rule for stage 2 |
| --- | --- |
| Linking | The LP64 side with `lld-link -lldmingw`, also in the form without a DLL. The Windows side in a DLL of its own with `link.exe` |
| Before each start | The reader of stage 1 checks every finished file of the LP64 side, also each DLL: every entry against the code, every address in the code and in the data against the objects, the handler of every call and the records of the types against lines that were written before, and the addresses that Windows corrects when it loads the file at another place. A file that does not pass is not started. A wrong entry for a removed function counts as such an error. **Two additions to the reader are needed first:** it has to check that the file header says x64 (`0x8664`), and it has to compare the code and the data of the test library, which are left out now like all stubs |
| B6b | `noexcept` adds the inline function `__clang_call_terminate` to each object, so this case depends on the linking |
| A new case | B11: an inline function with a `catch`, and a template, with copies in two objects |
| B9b | The test library gets a list of the types that both DLLs share, and gives each of them one identity. All other types stay in their module, and only their address counts. So nothing has to be read out of a name. For a real library, the question stays open: a program does not give it such a list |

### Stage 2: exceptions that stay on the LP64 side

It starts with one case: an `int` is thrown, passes one destructor in a second function, and is caught. Only when this works, the others follow. Four forms as in T1: without and with optimization, linked in and as a DLL.

| No. | Case | What is checked |
| --- | --- | --- |
| B1 | Throw and catch `int`, `long`, `unsigned long`, `long long`, `double`, a pointer, and a class by value and by reference | The right `catch` runs and the value arrives. **`long` and `long long` are different types**, and 4294967297 in a `long` stays whole. Rewriting in SUA [made them one type](../interix/HISTORICAL-ABI.md#how-cc-creates-lp64) |
| B2 | Base classes, several bases, a virtual base, order of the `catch` parts, `catch(...)`, pointers to `const` | The right part runs, and the address of the base is right |
| B3 | Destructors over several frames, a half-built object, an array | Each runs exactly once, in the right order |
| B4 | **Registers after a `catch`** | All 18 that a callee keeps have their values again, also `xmm6` to `xmm15`. The optimized code is read, to see that it uses them |
| B5 | `throw;`, an exception inside a `catch`, an exception thrown while another is handled, the number of uncaught exceptions | Order and numbers. No exception object is left or freed twice |
| B6a | **No `catch`**, on the first thread and on a second one, with each way of point 4 | The terminate handler ran, see below |
| B6b | An exception leaves a `noexcept` function | The same |
| B6c | A destructor throws during the way back | The same |
| B7 | A large frame, a frame of variable size, a local variable with an alignment of 64 bytes, 1000 nested calls | Right values after the `catch` |
| B8 | Two threads that throw at the same time, 1000 times each | No mixing |
| B9a | One shared class, thrown in a DLL and caught in the program, and the other way | Caught. The addresses of the two type descriptions are written down and differ |
| B9b | Two unrelated classes with the same spelling in unnamed namespaces, one in each DLL, and with different contents. Each is thrown to the `catch` of the other, in both directions | **Never caught as the other.** The `catch(...)` after it runs instead. Addresses, names and the part that ran are written down |
| B10 | A C function with tables but without `catch` lies between | The exception passes |
| B11 | An inline function and a template, each with a `catch` and a destructor, with copies in two objects | The same as B1 and B3. This came from stage 1 |

**B6: how `terminate` is proved.** Each case has its own process. The process sets a terminate handler of its own. This writes a text that belongs to the case alone, and ends the process with an exit code that belongs to the case alone.
Both are required, exactly once. A process that ends in any other way has failed, also if it ends with an error code of Windows. B6b and B6c need no last handler, because there the tables of the function itself lead to `terminate`. So they are counted apart from B6a.

Two classes with the same name that are *not* private are not tested. C++ forbids them, so there is no right answer.

### Stage 3: the boundary

| No. | Case | Counts? | Expected |
| --- | --- | --- | --- |
| C1 | The backend calls an LP64 function that throws inside. It catches everything and returns a code | **Yes** | No exception leaves. The backend has the code, the LP64 side has counted the `catch`, and a second call without an error works |
| C2 | A callback: backend, application, backend. The function of the **backend** throws in MSVC code, catches there and returns a code to the LP64 side | **Yes** | The same, with the sides exchanged. The LP64 destructors run because of an ordinary return, and its `catch(...)` stays unused. A second call works |
| C3 | An LP64 exception passes MSVC code: C with `__finally`, and C++ with `catch(...)` | No, diagnostic | `__finally` runs. The rest is open |
| C4 | An MSVC exception passes LP64 code | No, diagnostic | It depends on the test library. Destructors and `catch(...)` are counted |
| C5 | A bad memory access in an LP64 function with `catch(...)`, in a process of its own. The address is known. The caller on the Windows side has a `__try` around it | **Yes** | The `__try` sees the code `0xC0000005` and the known address, writes a text and ends the process with a code of its own. The `catch(...)` has counted nothing |
| C6a | What a vectored handler sees for one throw that is caught, without a destructor between | No, diagnostic | Written down: number, codes and order |
| C6b | The same with one destructor between | No, diagnostic | As above, compared with C6a |
| C6c | The same with one `throw;` | No, diagnostic | As above, compared with C6a |

C3 and C4 are forbidden by the contract. They only show what the rule protects against. In C5, a crash alone proves nothing: it must be seen that the fault arrived outside and that the `catch` was not used.

### Stage 4: subsystem 7, only after stages 1 to 3

One small program with image subsystem 7 and only `ntdll.dll` repeats B1, B3, B4 and B6, and checks the data of each thread. It starts as in the [launch test](../../../tests/native/subsystem7-launch/README.md). This is closest to the final goal, so it should not be left out. **It needs its own approval**, after the result of the first three stages.

### The same questions to SUA, before B6 and C5 are fixed

A short C++ program, built with the original tools on the Windows 8 VM, can show what SUA x64 did. It uses copies in a temporary folder, as before. **It ran on 2027-01-02**, each job with its own approval: the controls twice, then all cases once. Another run needs a new approval.

SUA is the [baseline for behaviour](../../PROGRESS.md#current-state). So two things are kept apart, and neither replaces the other:

| Question | What C++ requires | What SUA x64 did |
| --- | --- | --- |
| B6a: nobody catches the exception | `std::terminate` is called. Whether destructors run before that is the choice of the implementation | **First thread:** the own terminate handler runs, and no destructor before it. Without an own handler, the parent sees exit status 3. **Second thread:** the worker's handler recorded nothing, and the parent sees signal 7. Whether the handler ran is UNKNOWN. By the [code of SUA](../../../tests/compat/sua-cpp-exceptions/README.md#why-the-two-threads-differ), it likely did not (INFERRED) |
| B6b, B6c: `noexcept`, and a throw on the way back | `std::terminate` is called | **B6b has no answer from SUA**, because its compiler does not know `noexcept`. An exception passes through a function with `throw()`, the old form, and can be caught. **B6c:** the own terminate handler runs |
| C5: a bad memory access inside `catch(...)` | Nothing. It is undefined behaviour | `catch(...)` did not catch it. The program got `SIGSEGV`, or its handler for it ran |

**The right column is OBSERVED with [`sua-cpp-exceptions`](../../../tests/compat/sua-cpp-exceptions/README.md#full-run-the-answers), 2027-01-02: one job, two builds, x64, both with the same result.** It is valid for the model `/EHsc`, which SUA's `cc` adds to every C++ source. Writing it showed that the question for C5 was not complete. In Microsoft's compiler, the option `/EH` decides whether `catch(...)` catches a bad memory access. The right column asks for the model that `cc` gives, `EHsc`. The other two are an optional experiment for later. Each build has to prove its model before it is started.

**The second thread of B6a is a difference from the middle column, not a verdict that SUA broke the C++ standard.** The test starts it with `pthread_create` and an `extern "C"` function. The current draft has an explicit rule for an exception that leaves the function of a [`std::thread`](https://eel.is/c++draft/thread.thread.constr). For a thread of another kind, a verdict needs the rules that applied to SUA's compiler and its threads. They were not checked.

Stage 2 can test the middle column without SUA. **What PIF should do in the cases of the right column is fixed only after the measurement.**

## Check of the test itself

From the reviews of T1:

- Every case counts what ran, and compares the count. Values are different in every place, and every usable bit is 0 once and 1 once.
- Broken copies have to fail for the right reason. At least: the default personality, no unwind tables, a wrong offset of a base class, a destructor left out or run twice, one register not restored, a `catch` of the wrong type, no last handler, a terminate handler that is not called or called twice, types compared only by name, a run-time library that catches foreign exceptions.
- Programs with one small change each are generated from the run-time code **before** the review, and each one that passes is explained.
- The optimized code is read, so that the compiler has not removed the case.
- Each process that should end is waited for with a limit, no window opens, and no process is left.

## What each result means

| Result | Meaning | Next |
| --- | --- | --- |
| Stages 1 and 2 pass, with `-fseh-exceptions` | Compiler, linker and Windows can do C++ exceptions with LP64. **A real library is still not shown** | Stage 4, later way B |
| Stage 1 is as expected | The files fit together. **Nothing is shown about a running exception** | Stop for a review. Stage 2 needs its own approval |
| A1 is not as read | The installed Clang differs from the public source | Find out how, then go on or stop |
| A case fails only in our run-time code | Our error, not a result about LP64 | Correct and repeat |
| A register is wrong after a `catch`, or a table is wrong, and our code is right | An error of this Clang version | Find the cause in the public source. Ask about a newer Clang, which needs the owner's approval |
| `thread_local` is refused also with the option | C++ programs that use it cannot be built with Clang 20 | Record it as a cost of option B. Check Clang 21 or later by reading |
| B6a fails with one way of point 4 | This way is not enough | Use another way of the table |
| C1 or C2 fails | The boundary contract cannot be kept for C++ | Stop and ask the owner |
| C++ does not work, and no way is found | By ADR-001, this changes the proposal **only if C++ is required** | The owner decides |

**No result of T2 accepts ADR-001.** T3 and T4 stay open.

## What is needed

| Point | Answer |
| --- | --- |
| Tools | The installed Clang 20.1.8, MSVC and Windows SDK. **No download and no installation** |
| Machine | The host. No administrator rights, no setting of Windows is changed |
| Risk | Some test programs end on purpose with an error. They are ordinary processes |
| Approved and done | Stage 1, accepted. The [SUA program](../../../tests/compat/sua-cpp-exceptions/README.md) on the Windows 8 VM on 2027-01-02: the five controls twice, then the full job once, accepted |
| Approval later, one by one | Stages 2 and 3, with the test library. Stage 4. Another run of the SUA program. Any download for way B |

## Not covered

- A standard C++ library, `std::exception_ptr`, `dynamic_cast` beyond what `catch` needs, coroutines, and `longjmp` over C++ frames.
- Exceptions thrown from a signal handler, cancelled threads, and an exception after `fork`. They need parts of PIF that do not exist.
- Control-flow protection and shadow stacks. They check where a program may go on after an exception, so they need their own test later.
- Speed, which is group T4. ARM64 and x86.
