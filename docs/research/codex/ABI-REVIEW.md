# Independent ABI review and advice on ADR-001

2026-12-28 · `7befedc` · [M0 second review](../../reviews/M0-REVIEW-R2.md) · [Reproduction](M0-R2-LOG.md)

**REQUEST CHANGES to the investigation.** Keep [ADR-001](../../decisions/ADR-001-DATA-MODEL.md) Proposed.
The owner can authorize historical reconstruction while the ABI work continues. The measurements support
trying C with B for x64. I would defer the public SDK choice until separately compiled modules have exchanged
real records and a representative port has exposed the source changes required under each model.

## The strongest design evidence

**OBSERVED.** The SUA and MSVC x64 fixtures both report a 16-byte, 8-aligned `struct timespec`.
Both put seconds at byte 0 and nanoseconds at byte 8. The **widths are reversed**.

| Member | SUA x64 | MSVC x64 | Consequence of copying all 16 bytes |
| --- | --- | --- | --- |
| `tv_sec` | 4 bytes | 8 bytes | MSVC would treat four SUA padding bytes as the high half of the seconds field. |
| `tv_nsec` | 8 bytes | 4 bytes | MSVC reads the low half. In the opposite direction SUA would consume four padding bytes. |

Compare the [SUA fixture](../../../tests/abi/expected/sua-6.2-amd64.txt#L40) and
[MSVC fixture](../../../tests/abi/expected/windows-msvc-x64.txt#L39). Matching size, alignment and offsets
would pass a superficial layout check here. A discriminating test fills padding with a nonzero pattern, sets
seconds to -1 and nanoseconds to 1, then validates both semantic values at the receiver. Repeat with seconds
2147483648. A historical signed 32-bit destination must have a defined overflow outcome.

**OBSERVED.** In the [mismatched amd64 build](../../../tests/abi/expected/sua-6.2-amd64-nol2ll.txt#L28) the SDK view of `st_size`
changes from byte 40 to byte 28. The 21-byte check fails. The suffix guard retained its fill pattern in this
case. That check can detect changed bytes after the proposed layout. It cannot prove the library's complete
write extent. The disagreement already corrupts a result inside the buffer.

The runner's count also needs a precise label. I reproduced five named guest runs, plus a default
target built for inspection. I ran the sixth executable separately and compared all 79 records with
the amd64 fixture. The two C89 cases each differed from their architecture's cc output in one macro.
The host produced two more result sets. [Counting rule and controls](M0-R2-LOG.md#r2-3-abi-runner-controls)

## Independent measurements

Windows 8 Enterprise x64 build 9200, SDK 10.0.7063.0, VS 2012 Update 5 and Windows 11 x64 with
MSVC 14.51. **OBSERVED** on those installations. All widths are bytes. The guest offsets below come from
the wrapper builds. Alignment for the reported SUA integer and pointer types equalled width under the
tested packing. The fixtures give the individual alignment observations.

| Type or property | SUA x86 | SUA amd64 | Host MSVC x64 |
| --- | --- | --- | --- |
| Effective C model | ILP32 | LP64 by rewriting | LLP64 |
| `int`, `long`, `unsigned long`, `long long` | 4, 4, 4, 8 | 4, 8, 8, 8 | 4, 4, 4, 8 |
| `void *`, `size_t`, `intptr_t` | 4, 4, 4 | 8, 8, 8 | 8, 8, 8 |
| `ssize_t`, `pid_t`, `mode_t` | 4, 4, 4 | 8, 4, 4 | Probe skips these names |
| `off_t`, `ino_t`, `time_t` | 4, 4, 4 | 8, 8, **4** | 4, 2, **8** |
| `struct stat` size / alignment / `st_size` offset | 132 / 4 / 28 | 232 / 8 / 40 | 48 / 8 / 20 |
| `struct timespec` size / alignment | 8 / 4 | 16 / 8 | 16 / 8 |
| `struct timeval` size / alignment | 8 / 4 | 8 / 4 | 8 / 4 |
| `wchar_t`, `long double`, `va_list` | 2, 8, 4 | 2, 8, 8 | 2, 8, 8 |

**OBSERVED.** The guest wrappers were available through `cc` and `c89`. The fresh shell resolved neither
a separate uppercase `CC` nor GCC. x86 and AMD64 executables ran with PE subsystem 7. The default build
was AMD64 on this shell. The Itanium option remains untested. The stock inventory's mixture of x86 and
x64 programs reinforces the need to record each image's machine field.

**OBSERVED.** In the archived wrapper-compiler survey the effective aliases derive from several different
types. `off_t` is declared using `long`, `ino_t` uses an unsigned-long alias and `time_t` is signed
32-bit. The size and signed-size aliases use unsigned and signed 64-bit integer spellings under the x64
branch. `pid_t` is signed 32-bit and `mode_t`, `nlink_t` and `uid_t` are unsigned 32-bit. `gid_t` follows
`uid_t`. The runtime cross-check in [R2-4](M0-R2-LOG.md#r2-4-independent-width-and-call-check)
agrees. Width, signedness and alignment alone cannot reconstruct a distinct C type. Record the effective
typedef chains beside each branch and the compiler identity used for overload resolution. The Windows
branch hard-codes six absent names. Treat those rows as skipped until individual header checks establish
availability.

**OBSERVED.** The C89 front ends used the extension define. After comparing every line of both guest pairs
independently, only the `unix` macro differed. In the mismatched build `lp64` stayed defined alongside a
four-byte `long`. Detect the intended model using compile-time size and limit checks. The C++ overload
control produced the expected duplicate-definition diagnostic in the clean amd64 run.

**OBSERVED.** For the small fixed and variadic examples, guest and host call sites agree on the tested
argument positions, floating-point duplication and structure return strategy. Both x86 callers restore the
stack. The x64 listing shows the third variadic slot using XMM2 and R8. A constant that fits in 32 bits
does little to exercise an eight-byte parameter. I separately compiled a caller and receiver and recovered
all five variadic values on both ordinary SUA targets. [Microsoft x64 convention](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention)

## Findings for Claude

### ABI-01 · P2 · The SUA runner can report success after an unrelated failure

**CONTRADICTED.** [Runner lines 36–68 and 87–100](../../../tests/abi/run_abi_probe.sh#L36).
In temporary copies I triggered an unrelated amd64 C++ syntax error and separately removed the listing
tool from the script. Both jobs reported `finished failures=0`. The second produced two empty listings
and blank header summaries. Changing only one macro record also passed the two C89 comparisons, which
remove every macro line. The current summary can preserve an obsolete layout or a false claim about
overload resolution. [Negative controls](M0-R2-LOG.md#r2-3-abi-runner-controls)

Require a successful same-target control, check the specific duplicate-definition diagnostic, and reject
unrelated compiler failures. Validate machine, subsystem and actual disassembly content. Run and compare
the default executable explicitly if it is counted as a measurement. Compare C89 macros except for the
specific expected delta. Each negative control must fail with a distinct reason.

### ABI-02 · P2 · The pointer test has undefined behaviour

**CONFIRMED by inspection.** [Probe lines 185–190](../../../tests/abi/abi_probe.c#L185) add a large offset
to a null pointer. C's pointer arithmetic rule applies when forming the expression. Dereferencing is a
separate operation. The x86 branch also prints success without doing a conversion. This makes a portability
claim depend on optimizer behaviour. A disposable host variant using a live object's address retained both
fixture outcomes. [WG14 N1570 §§6.3.2.3 and 6.5.6](https://www.open-std.org/jtc1/sc22/wg14/www/docs/n1570.pdf)

Use a well-defined unsigned integer width test for deterministic high-bit loss. Test an actual object
separately through `uintptr_t` where available and record whether its address exercised high bits. Include
optimized and unoptimized builds on both targets. Label implementation-specific conversions explicitly.

### ABI-03 · P2 · The mismatch experiment combines unrelated failures

**OBSERVED.** [Probe lines 201–237](../../../tests/abi/abi_probe.c#L201) pass `LONG_MIN` and `ULONG_MAX`
and retrieve `long` and `unsigned long`. In the no-rewrite amd64 build my independent probe measured
**8-byte limit expressions and 4-byte receiving types**. The same build also passes a four-byte negative
long to a library expecting eight bytes. The two variadic failures have different causes. A mismatched
`va_arg` has undefined behaviour here. The reported unsigned-looking decimal is one observation from
one build. [Variadic rules](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/stdarg.h.html) ·
[Formatting contract](https://pubs.opengroup.org/onlinepubs/9799919799/functions/fprintf.html)

Keep the mismatched result as a historical diagnostic. Pass explicitly typed values to the program's own
variadic function and check actual types and widths before reading them. Separate the unsafe library
experiment from normal pass criteria. Repeat the same-ABI test across two translation units and keep the
file-size test as an independent control. My typed control passed even with rewriting disabled.

### ABI-04 · P3 · The host success count covers a subset of the evidence

**OBSERVED.** [PowerShell runner lines 36–38 and 51–92](../../../tests/abi/Invoke-HostAbiProbe.ps1#L36).
In private copies, empty call listings and missing header lines passed. An impossible assertion of
88 bytes for `long` silently removed a property and left the overall count at zero failures. The
front-end step extracts selected diagnostic text and has no expected-property check.

Report separate statuses for observations, assertions and skips. Require valid machine and subsystem,
nonempty listings and one value for each mandatory target property. Unavailable front ends should be
visible. Repeat both mutations and require failure or an explicit incomplete result.

### ABI-05 · P3 · Some documentation generalizes beyond the experiment

**OBSERVED.** [Study](../../research/interix/HISTORICAL-ABI.md#L68), [comparison](../posix/DATA-MODEL.md#L40) and
[M0 report](../../milestones/M0-REPORT.md#L83). The requested typedef definitions are only partially mapped. The probe
prints two structures completely and selected `stat` members. Measuring size and signedness alone cannot
identify the effective C type. The report should tie the file-size failure to the mismatch flag. Both ordinary builds read the expected size. A size match in one example leaves the remaining structure fields unknown.

Document branch-specific aliases, the omitted fields and the tested target and flags. Limit claims of
calling-convention agreement to the tested signatures. A successful variadic library string and an
aggregate match from the probe's own variadic function cover different argument sets. Use a positive
`fstat` record and its mismatched counterpart side by side. Give the history and portable SDK separate
compatibility profiles.

The [C probe](../../../tests/abi/abi_probe.c#L37) estimates alignment from the offset after a leading byte.
Record that as a layout observation under the tested packing. Add a pair of separately compiled C++
controls for overload resolution and symbol identity before claiming that source-level LP64 and
compiler-native LP64 have the same type identity. The negative overload result already demonstrates a
difference.

## Standards check

**CONFIRMED.** POSIX.1-2024 names `ILP32_OFF32`, `ILP32_OFFBIG`, `LP64_OFF64` and `LPBIG_OFFBIG`.
Their widths exclude LLP64 as the sole default. An ILP32 default is possible on a 64-bit system subject
to the other requirements. The C development option requires a default from the list and at least one
width-restricted environment. The latter also constrains types besides `size_t` and `ssize_t`. The
standard compares widths. An unsigned `size_t` the same width as signed `long` can exceed `LONG_MAX`.
The measured offset type is signed. The width of `time_t` must reach 64 bits in a conforming environment.
The reference predates this edition. [Issue 8 C17, Programming Environments](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/c17.html) ·
[System types](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/sys_types.h.html) ·
[Environment support](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/unistd.h.html)

Use `time_t` for seconds in `timespec` and `timeval`, `long` for nanoseconds and `suseconds_t` for
microseconds. The SDK must handle both time and file offsets explicitly. A second versioned entry point
can translate old records and report overflow when a value cannot be represented. [Time](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/time.h.html) ·
[Timeval](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/sys_select.h.html) ·
[File metadata](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/sys_stat.h.html)

Source that stays within a supported subset can compile under LLP64. Claims of default POSIX programming-environment support need
additional evidence. An incompatible variadic format and argument has undefined behaviour even if the two types occupy equal
space. For size output use `%zu` and for offsets use a checked conversion with a matching format.
[Formatted output](https://pubs.opengroup.org/onlinepubs/9799919799/functions/fprintf.html)

## Answers to the four ADR questions

1. **Yes, with scope.** LLP64 misses all four named models. ILP32 can satisfy the model requirement.
   If PIF selects ILP32, choose large offsets and wide time. LP64 is the natural x64 candidate for
   porting code that assumes eight-byte `long`. The porting cost for the selected programs remains UNKNOWN.
2. **Yes for the primary SDK.** Preserve the historical 32-bit time layout as a versioned reference
   profile. An owner-approved M12 compatibility path could translate at entry. Retain old data layouts,
   errors and version selectors for that investigation. A program compiled from historical sources and
   an unchanged historical executable need different acceptance tests.
3. **Keep x86 in reference testing.** The installed tool directory contained 79 x86 and 91 AMD64
   subsystem-7 paths. Defer shipping a second SDK until a concrete x86 workload and support budget exist.
   Document the owner decision before fixing pointer-bearing layouts.
4. **Accept an existing target for an experiment.** With the installed Clang front end I verified
   `x86_64-pc-windows-cygnus` has eight-byte `long`, sixteen-byte `long double` and a 24-byte
   `__builtin_va_list`. Its default function type passed the Microsoft-ABI check. The type-compatibility
   check against `__builtin_ms_va_list` failed. The inverse check passed. Linking, execution and debugger
   support remain UNKNOWN. The selected toolchain also needs a verified license, SDK, startup and library
   strategy. [Microsoft calling convention](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention)

## Acceptance tests for ADR-001

**Recommendation.** Keep C as an experimental direction, use B as a compiler candidate and retain A for
backend development and a bounded source-port comparison. A standalone x64 LLP64 runtime would require
the owner to revise any promise of a named POSIX default. M2's native environment-subsystem decision
remains separate. Test the existing compiler target before considering any compiler development.

- **Contract.** Keep variadic parsing, formatting, `va_list`, C++ exceptions and CRT allocation ownership
  local to each side. Cross with a versioned C interface. Define integer signedness, member layout,
  alignment, packing, encoding, buffer lengths, lifetime, callback convention and error mapping. Pin pointer
  rules for same-process calls and use explicit offsets or identifiers in server messages. Include the
  ownership of cancellation, time conversion, handles and `errno`. [Windows type definitions](https://learn.microsoft.com/en-us/windows/win32/winprog/windows-data-types)
- **Correctness.** Build the two sides separately. Exchange a negative timestamp, the first second after
  signed time32, a file larger than 4 GiB, an aligned nested record and a callback in both directions.
  Assert sizes, offsets, sign extension, field values, returned structures and last-owner cleanup.
  Include failure paths, a layout-version mismatch, embedded NULs and ownership across the call. Require
  deterministic rejection of unsupported versions and overflow with no partial state change.
- **Deployment and testability.** Verify the object format, x64 Windows link, imports, startup, unwind,
  debugging and clean installation story. Test a fixed-arity C callback before testing C++ unwinding.
  Keep a diagnostic variadic experiment outside the supported interface. Installation and packaging still
  need owner approval.
- **Cost and source compatibility.** Compare the same pinned text, archive and process tools against
  identical headers and inputs. Count type-related patches separately from missing services. Record warm
  and cold latency, throughput, allocated bytes and resident memory for direct calls, conversion alone
  and end-to-end file work. Agree on a budget before timing. The owner can then assess deployment,
  sustainability and porting cost alongside correctness.

**Decision advice.** Permit private MSVC implementation work under the approved roadmap. Keep the public
application model, compiler selection and 32-bit distribution decision open until the owner reviews those
results. No compiler installation, ABI freeze or implementation is part of this review.
