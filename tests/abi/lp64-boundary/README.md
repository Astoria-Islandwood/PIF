# Can LP64 code from Clang and LLP64 code from MSVC exchange data?

An application side, in which `long` has 8 bytes, and a backend side, in which it has 4, are built by two compilers. They call each other through an
[interface with fixed widths](boundary.h). This is group T1 of the tests that [ADR-001](../../../docs/decisions/ADR-001-DATA-MODEL.md#proposed-order-of-the-tests) requires.

**This is a test, not a part of PIF.** The interface exists only for the experiment. It fixes no public type, and ADR-001 stays Proposed.

**State:** passed on the Windows 11 host, build 26300, x64, on 2027-01-01, with Clang 20.1.8 and MSVC from Visual Studio 2026.

## Parts

| File | Built by | Role |
| --- | --- | --- |
| `application.c` | Clang, target `x86_64-pc-windows-cygnus` | The application: its own types with `long`, no Windows header, no C library |
| `boundarytest.c` | MSVC | The backend with Windows types, and the checks |
| `both.c` | Each of them, once | The same calls on both sides, so that each call goes in both directions |
| `boundary.h` | Both | The interface. Its layout is checked by both compilers |
| `library.c` | Clang | `memset` and `memcpy` for the DLL, which uses no C library |
| `probe.asm` | MASM | `___chkstk_ms`, which Clang calls for large stack frames |
| `registers.asm` | MASM | Checks which registers a callee has kept, and fills the upper bits of narrow values |

There are four runs: both sides without and with optimization, and the application once linked into the test and once in its own `application.dll`.

## What a pass shows

| Statement | How the test sees it |
| --- | --- |
| Both compilers give usable Windows objects | The linker of MSVC joins them into a program and into a DLL |
| Fixed calls agree, in both directions | 1000 sets of values, most of them random: eleven types, in registers and on the stack, in two orders, and as results |
| Structures agree when passed and returned by value | Sizes 3, 8 and 16 bytes, with integers and with `float`. All arguments have different values |
| The calls really cross | Each side counts the calls that come to it, and says which compiler built it and how long its `long` is |
| Each side widens narrow values itself | The upper bits of the register hold other values, for arguments and for results. Assembler code puts them there, so no C code calls through a wrong type |
| Callbacks work | Calls that go back and forth 30 times |
| Each side keeps the registers that it has to keep | All 18 are checked. A callback destroys all others, and the 32 bytes of stack that belong to it. Each side has to write its own results. The runner checks that the function of this case, `hold`, saves all 18 in the optimized application |
| Large stack frames work | 200000 bytes on a new stack, with the first access at the far end |
| A debugger can use the LP64 code | The Windows debug library names each function, file and line through both sides, and the members of an LP64 structure |
| Times, sizes and `mode` arrive | 1000 sets of random values in each direction, so every bit that a valid value can use is sent as 0 and as 1. They are compared after each side has stored them in its own types, with filled padding. Fixed cases are -1 s with 1 ns, 2147483648 s, sizes of 0 and above 4 GiB, and the limits of 64 bits |
| Times also reach a backend that keeps seconds in 32 bits, as SUA did | 1000 random pairs, both limits in each place, and 42 s with 43 s. Both stored values are compared. Each wrong bit from 31 to 63 in one of the times is refused without a change |
| Copying bytes in place of conversion is wrong | The same 16 bytes give other nanoseconds in the application |
| Names arrive | With letters beyond ASCII, and of each length from 0 to 64 bytes. Text and length are checked, and that the rest of the room for the name does not change |
| The tested bad data is refused, and the stored data stays as it was | Unknown versions, values that do not fit or have no meaning, a reserved member, text with a zero byte. With two times, the error is once in the first and once in the second. The same data go to both receivers past the checks of the sender, and both senders get bad values of their own. Each wrong bit is also tried alone in the versions, the size of the table, the reserved members, the two upper bits of the nanoseconds, and the length of a name from bit 7. The whole state is compared with a copy from before the call, and the test stops if a refused value was already there. The same data without the error are accepted |

One case is a good example: 4294967297 ns in a `long` of 8 bytes would become a valid 1 ns if it were cut to 32 bits.

**Variadic calls are only a diagnostic.** The interface does not use them, so they do not count. All of them worked here, in both directions, with seven arguments.

## What the LP64 target needs

Observed with Clang 20.1.8:

- **`-fasynchronous-unwind-tables`.** With `-ffreestanding`, Clang leaves the unwind tables out. Without them, the stack walk goes wrong after the application. Exceptions need the same tables.
- **`___chkstk_ms`**, for stack frames above 4 KiB. MSVC has no function of this name. The one here was written for this test.
- **`memcpy` and `memset`**, which the compiler may call even in freestanding code.
- The debug information calls an 8-byte `long` `__int64`. In `cdb`, values have the right size, but the expression `sizeof(long)` is still 4.

## Run

```powershell
.\Invoke-BoundaryTest.ps1 -WorkDirectory $env:TEMP\pif-lp64
```

It needs Visual Studio 2026 with the C++ tools and its Clang, and a Windows SDK. Nothing else has to be installed. Administrator rights are not needed. Only `PASSED` and exit code 0 are a pass. The test changes no setting and opens no window.

### Check of the test itself

```powershell
.\Test-BoundaryRunner.ps1 -WorkDirectory $env:TEMP\pif-lp64-runner
```

This needs PowerShell 7 and takes about a minute. It runs the test unchanged and in 50 broken copies. Each has to fail for the right reason:

- `long` with 4 bytes, an exchanged or ignored argument, code that trusts the upper bits, a register that is not kept;
- a side that calls itself, shared code from the wrong compiler, a callback that is not called, a result that is not written;
- a compiler that combines the values before the call, also if another function uses the registers, or removes the large frame, so that the case tests nothing;
- no unwind tables, no debug information, no stack probe, or memory used below the stack pointer;
- seconds, nanoseconds, a length, a version or a reserved member cut to fewer bits, one lost bit of `mode`, or a change before the check;
- seconds in 32 bits with one wrong or lost bit, exchanged, or checked only in their lower 40 bits;
- a version, a size, a reserved member or a zero byte that is not checked, or a name with a wrong length, one byte too many or a zero byte after it;
- padding of zeros, a refused value that was already there, a DLL that is not used, a missing line, or code that does not compile.

## Where the expected values come from

`expected.txt` was written before the first run, and the first complete run passed. Two cases were then found too weak by reading the optimized code: Clang had combined the values before the call, so only 3 registers were in use, and it had
removed the large frame. Both are stronger now. The case with seconds in 32 bits was changed to go through the application.

The first review found five wrong programs that passed, and undefined behaviour in the test (T1-01 to T1-06). All are corrected, and the five programs are among the broken copies. The lines for the present form were again written before its first run. One of its new cases, the empty name, showed an error in the backend of this test.

To look for more gaps, 256 programs with one small change each were generated from `application.c`, `both.c` and the backend, and run once. 246 were rejected, 18 of them because they did not compile. Ten passed. In nine, the change makes no difference that this interface can show. The tenth copied one byte too many of
a name, which is now checked. A build of the Clang side that stops at undefined behaviour also passed. The generator is not part of this folder.

The second review found that one bit of `mode` could get lost without a sign (T1-07). The cause was wider: the good data left many bits always the same. To measure this, a build was made in which one bit of one number can be forced to 0 or to 1, in each sender and each receiver. Of 3392 such faults, the test before this correction missed 713. Now it misses 202.
All of them are in a sender, in bits that are the same in every valid message, so they change nothing. This build is not part of this folder either.

The third review closed T1-07 and found the same gap in the backend with 32-bit seconds (T1-08): its only good data were the two limits. The fault build had left this receiver out. With it, 384 faults were added, in the two times before and after the check. The test before this correction missed 190 of them, also in the check of the range. Now it misses none.
In all, 202 of 3776 are left, the same ones as before.

## Limits

- One computer, one version of each compiler, x64 only.
- Both sides are ordinary Windows code. **No part has subsystem 7.**
- There is no C library, start code, C++, exception, thread-local storage or floating-point environment on the LP64 side. C++ is group T2.
- `long double`, `wchar_t`, `va_list` and `bool` do not cross, so they were not tested. Nor were structures that need an alignment of 16 bytes or more.
- Control-flow protection and shadow stacks were not turned on.
- The backend with 32-bit seconds looks only at the seconds. It does not check the version or the other members.
- The application does not check that a name is UTF-8. The backend does.
- The test does not measure time. That is group T4.
