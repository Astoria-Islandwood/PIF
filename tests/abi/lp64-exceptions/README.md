# Do the exception tables of LP64 code from Clang arrive in finished Windows files?

Stage 1 of the [plan for group T2](../../../docs/research/posix/CPP-EXCEPTIONS-TEST-PLAN.md). C++ code with a `long` of 8 bytes is compiled and linked, and the tables are read from the finished files.

**No program that is built here is started.** The functions of an exception library do not exist yet. [`stubs.c`](stubs.c) only gives the linker an address for each of them, and each stub would end the program at once.
So a pass says nothing about a running exception.

**State:** passed on the Windows 11 host, build 26300, x64, on 2027-01-01, with Clang 20.1.8 and the linkers of Visual Studio 2026.

## Result

All of this is OBSERVED in the files, without and with optimization. The full list is [`expected.txt`](expected.txt).

| No. | Result |
| --- | --- |
| A1 | By default, Clang names the personality `__gxx_personality_v0`, which does not fit Windows. With `-fseh-exceptions`, it is `__gxx_personality_seh0` |
| A2, A6 | **The tables arrive**, if the linker is `lld-link` with the option `-lldmingw`. This was checked for each call: which `catch` or destructor gets its exception, and where the code goes on. It is right for 191 calls in 38 compiled functions, in the program and in both DLLs |
| A6 | **The linker of MSVC refuses each object that contains an inline function with an exception table or a stack frame** (`LNK1143`). See below |
| A3 | `thread_local` is refused in C++ and in C. `-femulated-tls` changes nothing |
| A4 | A constructor of a global object goes into the section `.ctors`. `main` calls `__main`. With `-ffreestanding` it does not, because `main` is then an ordinary function |
| A5 | For the tested code, a library has to supply 13 functions and `__main`, the type information of the built-in types, and the tables of four classes that describe types |
| A7 | The exception object has 64 bytes with an alignment of 16 on both sides. Without `-fseh-exceptions` it has only 32 on the LP64 side, so **all parts have to use the same option** |
| A8 | The Windows side can keep the 16 bytes of each thread with `__declspec(thread)` |
| A9 | Two unrelated private classes with the same spelling, in two DLLs, have **the same type name**. In the finished file, only the address tells them apart |

## Inline functions and the linker

C++ programs have many inline functions: templates, functions in classes, and `__clang_call_terminate`, which Clang adds for `noexcept`. Several objects can have a copy of the same function, and the linker keeps one.

| Linker | What happens |
| --- | --- |
| `link.exe` of MSVC | Refuses the object |
| `lld-link` | **Links without a warning, and leaves the tables of these functions out.** An exception could not pass them. The list of constructors also has no number -1 at its start, which marks where it begins |
| `lld-link -lldmingw` | Right, but it can leave an entry for a removed copy in the function table, which starts at address 0 |

Two causes, read in the source of LLVM 20.1.8:

- **Two conventions.** For this target, Clang [follows GCC](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/llvm/lib/MC/MCStreamer.cpp#L868-L885): the tables of an inline function have their own removable section without a symbol. The linker of MSVC requires one.
  `lld-link` [drops such a section](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/lld/COFF/InputFiles.cpp#L562-L567), unless the option tells it to [join them by name](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/lld/COFF/InputFiles.cpp#L445-L457).
- **A defect of LLVM 20.** The name of the section should end with the name of the function, but it does so [only for the GNU target](https://github.com/llvm/llvm-project/blob/llvmorg-20.1.8/llvm/lib/CodeGen/TargetLoweringObjectFileImpl.cpp#L1763-L1767). So all inline functions of an object share one section, and the entry of a removed copy stays. LLVM 21 [includes this target](https://github.com/llvm/llvm-project/blob/llvmorg-21.1.0/llvm/lib/CodeGen/TargetLoweringObjectFileImpl.cpp#L1813-L1817).

As a control, the same file was compiled for the GNU target, which has the right names. Then `lld-link -lldmingw` left no such entry, and `link.exe` still refused (OBSERVED, not part of this folder). **So a newer Clang should remove the extra entry, but not the need for `lld-link`** (INFERRED).

The extra entry covers the addresses from 0 to the size of the removed function. In the two programs of this test, it ends at 0x6B and at 0x25, and the first code is at 0x1000. So **no overlap was seen in these two files**. That says nothing about other files: with a larger function, the entry overlapped real code (OBSERVED in the table), and Windows could then use the wrong entry (INFERRED). This test fails in that case, and also if the entry is at the wrong place in the table, or does not say the same as the copy that was kept.

For PIF this means: link application files with `lld-link -lldmingw`, and files of the Windows side with `link.exe`. They are separate modules already, by [ADR-001](../../../docs/decisions/ADR-001-DATA-MODEL.md#consequences).

## What a library has to do

- It supplies the names in the lines `A5` of [`expected.txt`](expected.txt). With optimization, a plain `catch` does not need `_Unwind_Resume`, without it, it does.
- `__cxa_guard_acquire` must not throw. Clang writes no range for its call, so an exception from it would end the program.
- It cannot compare types only by name, because of A9. The [plan](../../../docs/research/posix/CPP-EXCEPTIONS-TEST-PLAN.md#result-of-stage-1) has the rule for stage 2.

## Run

```powershell
.\Read-ExceptionTables.ps1 -WorkDirectory $env:TEMP\pif-lp64-exceptions
```

It needs Visual Studio 2026 with the C++ tools and its Clang, and a Windows SDK. Administrator rights are not needed, and no setting is changed. It takes about 15 seconds. Only `PASSED` and exit code 0 are a pass.

### What is compared

The instructions decide what has to be in the tables. They come from the listing of the objects, and the code in the finished file has to be the same. Each address that the linker fills in has to lead to the name in the object: the called function, the type and the destructor of a thrown object, or a variable. The data are compared in the same way, with the list of constructors. Then, for the program and both DLLs of the LP64 side:

- Each function that calls another one or changes the stack has an entry, and the entry covers all its instructions, also the address after its last call.
- The codes that restore the stack and the registers say what the start of the function does.
- Each call has the handler of [`expected.txt`](expected.txt). The names in brackets there are the functions that the code can call first after the exception. `passes` means that the exception goes on to the caller, `no range` that it would end the program.
- The normal way through a function does not reach a landing pad, which is the place where the code goes on after an exception.

- The entry of a removed function is the first one. It has the same length as the copy that was kept, and its data say the same about each call.
- The file starts where it should, and each exported name leads to its function.
- The record of each type has the kind, the name and the bases of [`expected.txt`](expected.txt), by the [public C++ ABI](https://itanium-cxx-abi.github.io/cxx-abi/abi.html#rtti-layout).
- Windows [corrects addresses](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format#the-reloc-section-image-only) when it loads a file at another place. Each place in this table is there once, overlaps no other, and holds an address of the file. So the zero that stands for `catch (...)` cannot be changed. The other way round, each address in the data has to be in the table.

Of the file of the Windows side, the function table is checked for order and places, and the table of corrected addresses without the last rule: data of Microsoft can look like an address. Its handlers are those of Microsoft.

### Check of the test itself

```powershell
.\Test-ExceptionReader.ps1 -WorkDirectory $env:TEMP\pif-lp64-exceptions-check
```

This needs PowerShell 7 and takes about four minutes. It reads the unchanged test and 72 broken copies: wrong options, changed code, damaged finished files, and changed expected lines. Each has to fail for the right reason.

Four more checks were made once and are not in this folder:

- The handler of each of the 191 calls was also taken from the assembly text of the compiler, by another program. All agree with the reader.
- Each of 14880 bits in the tables of 18 functions of the program and of the functions of one DLL was inverted alone. The reader noticed 14140. The other 740 change nothing: 416 fill a gap in the unwind data, and the rest are bytes that fill other gaps, a second spelling of the same number, a range or an entry that ends at another place without losing a call, and one address of other unwind data with the same content.

- In the table of corrected addresses, the type records with their names, and the entry of the removed function with its data, each of 6624 bits was inverted alone, in the program and in one DLL. 124 were not noticed. They fill gaps, or spell the same number in a second way.
- Each of the 19456 bytes of the program and of one DLL, without and with optimization, was changed once. 11835 were not noticed. Not all of these are harmless, see the [limits](#limits). They are in the headers, apart from the fields that the reader uses; in fill bytes in and behind the sections; in the stubs with their types, which a library replaces; in a second copy of the tables of inline functions, which no entry uses; and in 11 ends of entries that stay in the fill bytes behind a function.

### Weak earlier versions

The first version of the reader passed damaged files, which a review found on 2027-01-01. It listed the types of a function, but not for which call. It compared only the start of an entry with the code. It read only the names in the DLLs, and a damaged block of corrected addresses could stop it forever. The expected handler of each call was then written before the new version ran, from the source and from the list of calls in the compiled code, and without reading the tables. All of them were right.

A second review on the same day found that the next version still passed three kinds of damaged files: a correction of a zero or a second one of a type, and an entry for the removed function at the wrong place or with the data of another function. Two more gaps were found while this was corrected: the records of the types were not read, and the operators of PowerShell 7 ignore control characters, so two different lines could count as equal.

A third review found that a `throw` could name the wrong type: the addresses in the code were only checked for calls and jumps. The same gap was in the data, in the list of constructors, in the entry point and in the exports. This is why whole files were then changed byte by byte.

## Where the expected lines come from

`expected.txt` was written from the public sources before the first compilation. Wrong were:

| Expected | Found |
| --- | --- |
| The linker of MSVC joins all objects | It refuses those with inline functions. `inline.cpp` and the three ways to link were added because of this |
| `_Unwind_Resume` is always needed by a `catch` | Not with optimization |
| Every function is in the table | Small functions that call nothing and use no stack are not, which Windows allows. The test now decides from the instructions which functions need an entry |
| 16 bytes for each thread | 24, because the start code of MSVC adds its own |

All other lines were right, apart from the order of the names in a line.

## Limits

- **Nothing ran.** Whether Windows finds the handler, and whether registers come back, is a question for stage 2.
- The reader knows the code at the start of a function that Clang made here. It reports other forms, such as a very large stack frame, as an error.
- The reader compares with the objects. If the compiler itself forgot a handler, only the expected lines would show it.
- One computer, one version of each tool, x64 only. No standard library, no debug information.
- The code and the data of the stubs are not compared. In stage 2, the test library takes their place and has to be compared.
- Data without a name, and two private names that are spelled the same, are reported as an error, because the map of the linker cannot place them.
- The reader does not check the other fields of the file header, or what the sections allow. Also a file with another machine type than x64 passes. Windows checks some of these fields when it loads a file. The check for x64 is needed before stage 2 starts a program.
- Unused functions are kept in the files (`/OPT:NOREF,NOICF`). Removing them was not tested.
