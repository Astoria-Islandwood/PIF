# M0 second review experiment record

2026-12-28 · `7befedc` · [Review](../../reviews/M0-REVIEW-R2.md) · [ABI analysis](ABI-REVIEW.md)

The host used Windows 11 x64, MSVC 14.51 and an NTFS temporary volume. The guest used Windows 8
Enterprise build 9200 x64, PowerShell 3.0 and SUA 6.2. All guest inputs were LF copies under newly generated
temporary directories. Each work directory was absent on entry. The source directories, projects and system
configuration were left untouched. The helper sent ordinary jobs serially. Each reported cleanup and the
session was closed after the last result. Private transcripts use the review job names and timestamps. The
completion record inside the guest job is the test result. The outer transport status alone is insufficient.

## R2-1. Reference probe

**OBSERVED.** Launch the [runner](../../../tests/reference/run_probe.sh) from Windows with the
[fresh-shell instructions](../../../tests/reference/README.md). The standard launcher returned before
the script completed. Poll the final line with a deadline and check for `finished failures=0`. Use a
separate work directory for each control. Never run the old source in an owner's working directory.

| Case | Expected | Actual |
| --- | --- | --- |
| Fresh source, new runner | Both clean records and all safety checks pass | 30 passed, 0 failed. x86 014C, amd64 8664, both subsystem 7. |
| Replace only the probe with `git show 400ad16:tests/reference/posix_probe.c` | The runner detects the old defect | 18 failures. The original sentinel disappeared on each architecture and concurrent records changed. |
| Give the runner a nonexistent VC root | Two failed builds, no execution | Status 127 for each compiler, two failures, zero programs run. |

The ordinary and two simultaneous outputs matched their 59-line fixtures per target. Four individual
faults ended at status 1 on each architecture. The intentional stall printed the timeout record and
exited 2 on each. The sentinels and directory listings were checked separately from exit codes. This
repeats [the first review](../../reviews/M0-REVIEW.md#7-implementation-findings) using the reviewed
runner. The documented fixture identity was preserved.

## R2-2. Inventory, metadata and startup

**OBSERVED.** Run the unchanged [inventory](../../../tools/inventory/Get-SuaInventory.ps1) with defaults on the reference.
I compared the twelve live hashes against the twelve published values and recomputed hashes on the twelve
private copies. The sets and component paths agreed. The walk returned 8058 paths, zero walk errors, three
classification errors, 124 AMD64 and 223 x86 POSIX paths. I separately read machine and subsystem fields
for the files immediately below the installed SUA binary directory. There were 91 AMD64 and 79 x86 POSIX
paths in that smaller set. The installed AMD64 manifest still specifies the append to `Required`. See
[the original procedure](RESEARCH-LOG.md#t1-inventory-and-startup).

I mapped the import directory of each private reference image to its file offset, counted entries through
the first zero thunk using the correct pointer width, and grouped by provider. The driver has 31 names
under the sole kernel provider. The library and ordinary clients have the documented direct dependencies.
All four clients import the classic port and section mapping functions. Only the two session managers
and the server import ALPC calls. The [updated diagram](../../ARCHITECTURE.md#L44) captures this distinction.

**OBSERVED.** On an NTFS host directory I repeated the [original T8 inputs](RESEARCH-LOG.md#t8-inventory-boundaries).
The updated scanner rejected all three. I added three controls retaining the same DOS offset and signature.

| File | Change | Included | Listed in errors |
| --- | --- | --- | --- |
| Invalid magic | 360 bytes, optional size 160, magic 999 decimal | No | Yes |
| Declared end past EOF | 200 bytes, optional size 240, PE32+ magic | No | Yes |
| Truncated after magic | 92 bytes, optional size 240, PE32+ magic | No | No |

Both real client control DLLs were counted, once per architecture with subsystem 3. The walk succeeded with
five header errors. The last synthetic case returns early at [line 32](../../../tools/inventory/Get-SuaInventory.ps1#L32).
This is a diagnostic gap. None of these malformed files contributed to the POSIX total. 32-bit host
PowerShell's file execution was blocked by its policy. I left the policy in force. Claude's 32-bit result
is reported separately in the [response](../../reviews/M0-RESPONSE.md).

## R2-3. ABI runner controls

**OBSERVED.** Follow the [guest commands](../../../tests/abi/README.md) and compare each report with
the [expected directory](../../../tests/abi/expected). Run the complete script on each disposable source
copy. The compiler sources are original probe files. Use a fresh working directory for every mutation.

| Input | Completion | Other evidence |
| --- | --- | --- |
| Reviewed source | 0 failures | Five named runs compared, expected amd64 duplicate-definition error C2084, distinct x86 overloads, two populated listings. |
| Added a record with a new `macro.` key in `main` | 3 failures | The three cc cases failed. Both c89 cases passed with the added record. |
| Replaced only the overload file with a simple function plus invalid amd64-only syntax | **0 failures** | C2059 syntax error. The runner credited this as merged overloads. |
| Replaced only the tool name used for headers and disassembly with an absent tool | **0 failures** | Empty image summaries, both disassembly files zero bytes. |
| Supplemental default run and full comparisons | 0 failures | Default executable ran and matched the amd64 set. On each architecture C89 differed only in `unix`. |

For the unrelated failure use a valid function without overloads, then guard `int broken = ;` with the
amd64 preprocessor condition. For the extra-record control insert a single `puts` before returning from
`main`. For the missing tool control change the command name only in the temporary runner. All three
negative cases must cause a failed or explicitly incomplete test after correction.

The normal five named cases are x86 and amd64 via `cc`, x86 and amd64 via `c89` with extensions
explicitly enabled, and the deliberate amd64 SDK mismatch. Each produced 79 records. The runner removes
the macro group for the two C89 comparisons. Independently comparing the full archived outputs against
the matching cc fixtures gave one difference per C89 build, `macro.unix=1` becoming undefined. My expanded
live rerun compared those fields as well. The sixth executable is the wrapper's default target, which
the committed script builds and inspects. Claude's five-run description is accurate. Counting a sixth
fixture-checked execution requires the separate step.

## R2-4. Independent width and call check

**OBSERVED.** I built an additional caller and a separate variadic receiver on each target. Compile each
file with the same wrapper options under test, then link their objects with those options. Pass fixed
`long`, `unsigned long` and an object pointer before the ellipsis. Pass explicit `(long)-3`,
`(unsigned long)7`, the object address as `void *`, `0.5` and a `long long` with bit 40 set. The receiver
compares the first three with the corresponding fixed arguments and the last two with their constants.
All five comparisons passed in each build. This isolates the caller and callee from the format routine.

| Width in bytes | x86 | amd64 | amd64 with rewrite disabled |
| --- | --- | --- | --- |
| `long` | 4 | 8 | 4 |
| `sizeof(LONG_MIN)` | 4 | 8 | **8** |
| `sizeof(ULONG_MAX)` | 4 | 8 | **8** |
| `sizeof(time_t)` | 4 | 4 | 4 |
| `offsetof(struct stat, st_size)` | 28 | 40 | 28 |
| Correctly typed variadic values recovered | 5/5 | 5/5 | 5/5 |

A second ordinary wrapper check verified 4-byte IDs, the signed-size and pointer-related widths, and
the file field offsets. `gmtime` applied to 2147483647 produced 2038-01-19 03:14:07 UTC on both
ordinary builds. A later second lies outside this signed type's representation. This test does not
establish the behaviour of a running clock in 2038.

**OBSERVED.** The separate calls object and private earlier listings agree for the tested signatures.
On x86 the fixed caller reclaimed 32 bytes, the variadic caller 24. A small two-int return used EAX and
EDX. The larger return used a caller-provided destination. On x64 the caller reserved 56 bytes including
the 32-byte home area, two additional slots and alignment. The first spilled fixed argument occupied
the caller's stack slot at +32. The second occupied +40. The variadic double was duplicated in the
third argument's integer register. An eight-byte result used RAX and a sixteen-byte result used storage
addressed through RCX. No proprietary listing is included here.

## R2-5. Host controls and compiler candidate

**OBSERVED.** In a fresh NTFS work area run the [host script](../../../tests/abi/Invoke-HostAbiProbe.ps1).
Both targets matched 78 records after the runner's compiler-version exclusion. I separately compared the
ordered records case-sensitively. The images reported 8664 and 014C, each subsystem 3. Both listings
contained instructions. An extra line in a disposable source copy failed both comparisons as expected.
Changing the null arithmetic in the private host copy to the address of the local integer kept both
fixtures on this run. A single allocated address may have zero upper bits on a later run.

For the host negative controls use isolated copies and the same MSVC build. Replace the metadata command
with an ordinary line producing no matching headers and substitute empty output for disassembly. The runner
reported zero failures with both listings empty. In another copy change only the Clang eight-byte long
guess to an impossible value. The LP64 target's long entry disappeared, and the runner again reported
zero failures.

**OBSERVED.** I reran the four Clang front-end checks. I also submitted a header-free C11 source to the
installed `clang-tidy` with target `x86_64-pc-windows-cygnus`. Use separate static assertions for the pointer and
long width of 8, two-byte wide characters, 16-byte `long double`, a 24-byte built-in argument list,
`__LP64__`, the absence of `_WIN32` and the distinction between `long` and `long long`. Compare the
default function pointer type with its `ms_abi` equivalent using `__builtin_types_compatible_p`.
The positive control with the following predicate passed. Reversing the predicate produced the expected
incompatible-type diagnostic.

```c
!__builtin_types_compatible_p(__builtin_va_list, __builtin_ms_va_list)
```

No Clang code generation, linker test, cross-runtime variadic test or SDK installation was performed.
The two front-end types differ. Raw argument-list exchange would require an explicit, independently
tested conversion. The proposed boundary forbids sending it.

## Limits and provenance

All guest results above came from the owner's single reference system. The guest link used the project login tool.
The reviewed state, earlier raw toolchain survey, independent runs and private component copies are distinct
inputs. Private evidence is indexed by job prefix and timestamp. Use the reference, control, invalid path,
inventory, ABI, macro mutation, missing tool, syntax mutation, expanded build and width jobs from this
review. Each guest job ended with its cleanup marker. Review-only variants never replaced Claude's code.
No header extracts, proprietary binaries, raw listings, addresses or credentials are included here.
