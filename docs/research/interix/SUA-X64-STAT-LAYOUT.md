# `struct stat` of 64-bit SUA programs on Windows 8

M0 research addendum, 2026-12-28. Author: Claude. For owner review and independent review by Codex. Scope: x64 programs
only. Whether PIF will ever support x86 programs stays undecided.

Revised the same day after the [Codex review](../../reviews/M0-STAT-REVIEW.md), which approved the layout. The
[response](../../reviews/M0-RESPONSE.md#stat-study) lists what changed.

## Result

**The layout is fully verified for this one installation.** The SDK declaration, a compiled program, the machine code of
the original library and calls on the live system agree on all 232 bytes.

- The structure has 232 bytes and is aligned to 8. `st_uid` has 4 bytes at offset 28, `st_size` has 8 bytes at offset 40.
- 15 named fields and three gaps fill bytes 0 to 87. A reserved array of 18 `long` fills bytes 88 to 231.
- `stat`, `lstat` and `fstat` write the 15 fields one by one. They never touch the gaps or the reserved array.
- SUA itself already converts an internal record into this layout inside the client library.
- Values that do not fit are not reported as errors. Late dates wrap, and block counts are wrong from
  4 GiB - 511 bytes.

Open points concern the meaning of some values and the part of SUA that produces them. None affects the start of M1. See
[remaining questions](#remaining-questions).

## Basis

| Input | Identity |
| --- | --- |
| Repository | `ec1fba8`. Uncommitted input: [SUA-FSTAT-LAYOUT.md](../codex/SUA-FSTAT-LAYOUT.md), SHA-256 `84a8ea07…a7886` |
| System | Windows 8 Enterprise x64 build 9200, NTFS, one local account |
| SDK | Utilities and SDK for UNIX-based Applications 10.0.7063.0 |
| `sys/stat.h`, `sys/types.h` | SHA-256 `b6dc8dbe…1940b`, `10a76e0a…5446f` |
| Wrapper `/bin/cc`, rewriter `/bin/l2ll` | SHA-256 `575f4ca3…da2f0`, `b5e7188e…5b1aa`. `c89` is the same file as `cc` |
| Compiler | VS 2012 Update 5, x86-hosted x64 `cl.exe` 17.00.61030, SHA-256 `a9de754d…994bc` |
| `System32\psxdll.dll`, `System32\PSXLIBC.DLL` | The [recorded hashes](COMPONENTS.md#sha-256). Private copies and live files were hashed again and match |

Evidence classes are those of the [M0 report](../../milestones/M0-REPORT.md). Everything below was seen on this installation
only.

## Byte map

Offsets and widths are in bytes. The alignment of every field equals its element width. All rows are OBSERVED.

| Bytes | Field | Declared as | Type after rewriting | Signed | Client writes it at |
| --- | --- | --- | --- | --- | --- |
| 0–3 | `st_mode` | `mode_t` | `unsigned int` | No | `5BA8` |
| 4–7 | *gap* | | | | Never |
| 8–15 | `st_ino` | `ino_t` | `unsigned long long` | No | `5BAF` |
| 16–19 | `st_dev` | `dev_t` | `unsigned int` | No | `5C62` |
| 20–23 | `st_rdev` | `dev_t` | `unsigned int` | No | `5C66` |
| 24–27 | `st_nlink` | `nlink_t` | `unsigned int` | No | `5BB6` |
| 28–31 | **`st_uid`** | `uid_t` | `unsigned int` | No | `5BE8` |
| 32–35 | `st_gid` | `gid_t` | `unsigned int` | No | `5C1A` |
| 36–39 | *gap* | | | | Never |
| 40–47 | **`st_size`** | `off_t` | `long long` | Yes | `5C22` |
| 48–51 | `st_atime` | `time_t` | `int` | Yes | `5C29` |
| 52–55 | `st_mtime` | `time_t` | `int` | Yes | `5C30` |
| 56–59 | `st_ctime` | `time_t` | `int` | Yes | `5C37` |
| 60–63 | *gap* | | | | Never |
| 64–71 | `st_blksize` | `blksize_t` | `long long` | Yes | `5C3F` |
| 72–79 | `st_blocks` | `blkcnt_t` | `long long` | Yes | `5C4A` |
| 80–83 | `st_attrs` | `int` | `int` | Yes | `5C54` |
| 84–87 | `st_info` | `int` | `int` | Yes | `5C5E` |
| 88–231 | `st_reserved[18]` | `long` | `long long[18]` | Yes | Never |

The sum is 76 bytes of fields, 12 bytes in gaps and 144 reserved bytes. There is no padding at the end, no nested
structure and no union, so no fields overlap. The write addresses are relative to the start of `psxdll.dll`.

How each column was checked:

- **Declaration:** read from the two headers and followed through every typedef.
- **Type:** a C++ file binds a reference of the exact expected type to each of the 16 members. It compiles without errors.
  Two controls, one with a wrong type and one with a wrong array length, each fail with the expected error.
- **Offset, width, alignment and sign:** printed by a compiled program.
- **Write address:** read from two disassemblers, IDA and `dumpbin`.

## Which layout a build gets

The wrapper passes no packing option. It preprocesses the source, rewrites `long` to `long long`, and compiles the result
with `/Dlp64` and without `_WIN32`. The declaration of `struct stat` has no conditional members. Two things can still
change its layout: the width of `long`, and packing.

| x64 build | Size, alignment | `st_size` at |
| --- | --- | --- |
| `cc`, `cc -m amd64`, `-O`, `c89` | 232, 8 | 40 |
| With `_ALL_SOURCE`, `_POSIX_SOURCE`, `_POSIX_C_SOURCE=199506L`, `_XOPEN_SOURCE=500`, `_SVR_I18N`, `_REENTRANT`, `_FILE_OFFSET_BITS=64` or `_PSX_KERNEL` | 232, 8 | 40 |
| Source with `#pragma pack(4)` before the headers | **220**, 4 | **32** |
| Source with `#pragma pack(1)` before the headers | **220**, 1 | Not printed |
| `-N nol2ll`, deliberate mismatch | **132**, 4 | **28** |
| `-N nol2ll -D_PSX_KERNEL`, not a supported build | 232, 8 | 40 |

- The headers do not protect themselves against packing set by the program.
- The last row shows what `_PSX_KERNEL` does in these headers: a compiler with a 4-byte `long` then produces the
  application layout. This supports the [earlier inference](HISTORICAL-ABI.md#define-long-in-the-sdk-headers) that Microsoft
  built the subsystem that way, but does not prove it. `long` itself still has 4 bytes there, so other library calls would
  still be wrong.

## Why the original probe read the owner as the size

OBSERVED. Without the rewriting, the caller's layout differs from offset 4 on: it expects `st_ino` there, while the library
leaves a gap. All later fields shift. The caller's structure has 132 bytes, but the library writes only within the first 88,
so nothing overflows.

| Mismatched caller reads | At | Gets |
| --- | --- | --- |
| `st_ino` | 4 | The gap: the caller's old memory |
| `st_dev`, `st_rdev` | 8, 12 | The two halves of `st_ino` |
| `st_nlink`, `st_uid`, `st_gid` | 16, 20, 24 | `st_dev`, `st_rdev`, `st_nlink` |
| **`st_size`** | 28 | **`st_uid`** |
| `st_atime`, `st_mtime` | 32, 36 | `st_gid`, then a gap |
| `st_ctime`, `st_blksize` | 40, 44 | The two halves of the real `st_size` |
| `st_blocks`, `st_attrs`, `st_info` | 48, 52, 56 | The three times |

The value follows the *file's owner*, not the caller and not the file:

| File | Real size | Owner | Mismatched `st_size` |
| --- | ---: | --- | ---: |
| Created by a SUA program | 21 | The calling user, 197609 | 197609 |
| Created by a Windows program in the same session | 21 | Administrators, 131616 | 131616 |
| Same creator, other length | 300 | Administrators, 131616 | 131616 |
| `notepad.exe` | 243712 | A Windows service account, 328384 | 328384 |

The calling user was 197609 in all four cases. The earlier test in `abi_library.c` compares with the caller's ID. That works
only because it creates its own file.

## How the original client fills the structure

OBSERVED in `psxdll.dll`. Addresses are relative to the module.

| Function | Entry | Path | Request number |
| --- | --- | --- | --- |
| `stat` | `5E5C` | Converts the path to 16-bit characters, then jumps to `wcs_stat` | |
| `wcs_stat` | `5D10` | Makes the path canonical, calls the shared helper | `0x20` |
| `lstat` | `8028` | Converts the path, then jumps to `wcs_lstat` | |
| `wcs_lstat` | `7DD4` | As `wcs_stat`, plus a second buffer of 1024 bytes whose content the client ignores | `0x74` |
| `fstat` | `5E94` | Calls the shared helper directly | `0x21` |
| Shared helper | `5A48` | Sends the request and fills the structure | |

Each function also exists under a second name with two leading underscores and the same address. The helper has exactly three
callers. The caller's pointer is only handed on until it reaches the helper, which works as follows:

1. It allocates an intermediate record of 200 bytes and passes the server an address for it. The helper itself does not
   clear the record.
2. It sends the request. If the server reports an error, it sets `errno`, returns -1 and leaves the caller's structure alone.
3. Otherwise it copies 15 values, each with its own write. There is no block copy and no clearing. No write depends on the
   file type.
4. An invalid destination raises an exception, which the helper turns into `EFAULT`. Fields written before that point stay
   changed.

Conversions in step 3:

| Field | Conversion |
| --- | --- |
| `st_uid`, `st_gid` | The record holds 64 bits. -1 and -2 are kept. For other values, bits 0–19 stay in place, bits 40–51 become bits 20–31, and **the rest is dropped without a check** |
| `st_dev`, `st_rdev` | The record holds 64 bits. The upper 16 bits are a class, whose low 8 bits become the top byte of the result. The low 24 bits are kept. One class, `0x34`, packs `st_rdev` differently |
| `st_ino`, `st_size`, `st_blksize`, `st_blocks` | 8 bytes copied unchanged |
| Times and all others | 4 bytes copied unchanged. In the record the three times are already 4 bytes wide |

So dates are shortened to 32 bits *before* the record reaches the client. Where that happens is UNKNOWN.

**Protected-page test.** The structure was placed so that an inaccessible page began after its first *n* bytes, for *n* from
0 to 88 in steps of 4 and for eight more values up to 232. Child processes that touched the page were first shown to end
with signal 11. All three functions fail with `EFAULT` up to 84 bytes and succeed from 88. They therefore neither read nor
write the reserved array in these calls. This is stronger than an unchanged fill pattern. With 84 accessible bytes, each of
the three had written every field except the last three in the client's order: `st_info`, `st_dev` and `st_rdev`.

**Route.** Both kinds of program were built and give the same results:

| Build | Imports the three functions from |
| --- | --- |
| `cc -m amd64`, static C library, the default | `PSXDLL.dll`, as `__stat`, `__lstat` and `__fstat` |
| `cc -m amd64 -B dll`, shared C library | `PSXLIBC.DLL`, as `stat`, `lstat` and `fstat` |

The exports in `PSXLIBC.DLL` (`stat` `4C528`, `fstat` `4C49E`, `lstat` `4C52E`) are plain jumps to the functions in
`PSXDLL.dll`. The option `-B dynamic` is something else: it calls the program `ld`, which is not on the search path here.

## What programs receive

OBSERVED. Every call was made with four fill patterns and with guard bytes on both sides. The first runs kept only the last
of the four results. The final run records each call separately, and all four agree. In all
successful calls the same bytes changed: 0–3, 8–35, 40–59 and 64–87. Their values never depended on the pattern. After a
failure nothing had changed, except when the destination itself was invalid, as in the protected-page test.

| Object | Result |
| --- | --- |
| Regular files | `stat`, `lstat` and `fstat` agree in every field |
| Directory | Size 0 for a small one, 24576 for `C:\Windows`; link count 1 |
| Symbolic link | `lstat` describes the link: mode `0120444`, size is the length of the target text. `stat` and `fstat` describe the target |
| Hard link | Link count 2 |
| Named pipe | Type bits for FIFO, size 0. `fstat` was not tried |
| Unnamed pipe | `fstat` gives **mode 0** and link count 0, so no type test recognizes it |
| `/dev/null`, `/dev/tty` | Type bits for a character device, and a nonzero `st_rdev` |
| File of 2³² + 21 bytes | Correct 64-bit size |

| Failure | `errno` |
| --- | --- |
| Missing file, link to a missing file (`stat` only), empty path | 2, `ENOENT` |
| Bad descriptor | 9, `EBADF` |
| Null path or null structure pointer | 14, `EFAULT` |
| Path below a regular file | 20, `ENOTDIR` |
| Path of 4999 characters | 38, `ENAMETOOLONG` |
| Link to itself (`stat` only) | 62, `ELOOP` |

The names were compared with the SDK's `errno.h` by a compiled program.

### Meaning of the values

| Field | Observation |
| --- | --- |
| `st_size` | Correct for all tested sizes from 0 to 2⁴⁰ bytes |
| `st_blocks` | **Follows the length modulo 2³², not the space in use**: see below |
| `st_atime`, `st_mtime`, `st_ctime` | Seconds since 1970, limited to 32 bits: see below |
| `st_uid`, `st_gid` | Local account with RID 1001: `0x303E9`. Administrators: `0x20220`. A service account: `0x502C0` |
| `st_ino` | Equal to the 64-bit NTFS file ID, compared for one file |
| `st_dev` | `0x41000043` for everything on `C:`. The low byte is the letter `C`, so it probably encodes the drive (INFERRED) |
| `st_mode` | Files created by Windows programs also have bit 31, which the SDK calls `S_ADDACE`: the file has further access rules. Comparing the whole mode with an expected number fails for them |
| `st_attrs` | Windows file attributes. Sparse files have bit `0x200`, which the SDK header does not name |
| `st_info` | Always 1, which means that `st_ino` is reliable. The header names no other bit |
| `st_blksize` | Always 4096 |

**Block count.** All results fit `((length mod 2³² + 511) mod 2³²) / 512`, rounded down. All three functions agree.

| Length in bytes | Reported | Rounding up would give |
| --- | ---: | ---: |
| 2²¹ - 1 | 4096 | 4096 |
| 2³² - 513, 2³² - 512 | 8388607 | 8388607 |
| **2³² - 511**, 2³² - 510, 2³² - 1, 2³² | **0** | 8388608 |
| 2³² + 1, 2³² + 2 | 1 | 8388609 |
| 2³³ - 512 | 8388607 | 16777215 |
| 2³³ - 511 | 0 | 16777216 |
| 2⁴⁰ | 0 | 2147483648 |

The first wrong count at 2³² - 511 is now OBSERVED. The first version of this report only calculated it. The space in use was
read separately through Windows. It was 0 for the sparse files and 2³² for two ordinary files with lengths of 2³² - 512 and
2³² - 511, which report 8388607 and 0 like the sparse ones. That the original code computes the count this way is INFERRED
from the results. The code was not located.

**Dates.** The three times of each file were set to different values and read back through Windows before and after the
calls. The rule is the same for `st_atime`, `st_mtime` and `st_ctime`, and no field was swapped.

| Time set, seconds since 1970 | Reported by all three functions |
| --- | --- |
| -4294967295, -1 | 0 |
| 0, 1, 2147483647 | The same value |
| 2147483648, 4294967295 (years 2038 to 2106) | -2147483648, -1: **wrapped** |
| 4294967296, 4294967297 | 0 |

Values that do not fit gave no error: every such call returned 0 and wrote all 15 fields.

## Review of the advice

The advice is to preserve SUA's x64 application layout and to convert internal file information into it explicitly.
**I agree, for a historical compatibility profile.** It is what SUA does.

| Question | Answer |
| --- | --- |
| What does SUA already do? | The client keeps an internal record separate from the application's structure and converts each field |
| What would PIF have to reproduce? | The 15 fields at the offsets above, the untouched bytes, the error behaviour, and the value rules below. The internal record, the request numbers and the transport are private to SUA and need no copy |
| Do normal compiler settings alone fix the original probe? | **Yes, with the SUA wrapper:** plain `cc -m amd64` is enough. **No, with a Microsoft compiler alone:** no packing option widens `long`, and `/Dlp64` does not either |
| Can a modern compiler produce the layout? | Yes. A test structure with fixed-width members has 232 bytes and the same offsets in MSVC 14.51. `long` must not appear in it |

What exact historical compatibility requires, and where it hurts:

| Subject | Exact behaviour | Consequence |
| --- | --- | --- |
| Dates | 4-byte fields. 0 before 1970 and from 2106, negative from 2038 | Wrong dates without an error. The SDK defines `EOVERFLOW`, but these calls do not use it |
| Large files | 8-byte `st_size`, correct. `st_blocks` wrong from 2³² - 511 bytes | The historical profile keeps the original result. A correct count is a separate, later decision |
| Ownership | The same mapping from Windows security IDs to 32-bit numbers | Only three mappings were observed. Dropped bits mean that different owners could share a number |
| Reserved bytes and gaps | Left untouched | Clearing them would look harmless but is a visible difference. Programs must not rely on their content |

### Two different failures

The first version of this report saw a conflict between SUA's `EFAULT` behaviour and the
[boundary contract](../../decisions/ADR-001-DATA-MODEL.md#boundary-contract) of ADR-001. **That was wrong.** The contract
says that a value which does not fit *the other side* is an error and changes nothing. It does not speak about invalid
memory.

| Case | What SUA does | What follows for PIF |
| --- | --- | --- |
| The value does not fit, the buffer is valid | Reports success with a wrapped or zero value and writes all fields | Keep full-width values inside PIF, so the contract holds there. The historical profile then shortens them on purpose, as its last step |
| The value fits, the buffer is invalid | -1 and `EFAULT`. Fields before the fault have been written | ADR-001 has no rule for this. It needs its own decision and its own test |
| The request itself fails | -1 and an error number. Nothing is written | No conflict |

So no exception to ADR-001 is needed.

None of this decides PIF's modern ABI. A 32-bit `time_t` does not meet POSIX.1-2024, so the modern types need another layout
in any case. ADR-001 is unchanged and stays **Proposed**.

## Comparison with the Codex review

All x64 claims in [SUA-FSTAT-LAYOUT.md](../codex/SUA-FSTAT-LAYOUT.md) that were checked are correct: size, alignment,
offsets, widths, entry points and both write addresses, and the reason for the wrong size. Its x86 rows were not checked,
because x86 is outside this task. Additions and one refinement:

- The review follows `fstat` through `PSXLIBC.DLL`. Programs built with `-B dll` do that. Default builds do not.
- The review lists the reserved fields as UNKNOWN. They are now known to be untouched in these calls.
- The open questions about other entry points, owners and large files are answered above.

## Remaining questions

| Unknown | What would resolve it |
| --- | --- |
| Purpose of the reserved array (bytes 88–231). It may be mere room for growth | Original documentation, or a release that uses it |
| Which component limits dates to 32 bits and computes `st_blocks` | M1: follow the three requests into `psxss.exe` |
| Full mapping of security IDs, including domain accounts, and what the dropped ID bits contain | M1 for the code; test accounts in a domain for the behaviour |
| Meaning of class `0x34` in `st_rdev`, and of the other device classes | M1: device handling in the server |
| Intermediate record: bytes that the client does not read (4–7, 44–47, 84–119, 144–199) | M1. Not needed for the application layout |
| Sockets, pseudo-terminals, named pipes through `fstat`, network and FAT volumes | Further calls with the same probe |
| Other releases of SUA, SFU and Interix, and Itanium | Their SDKs and binaries |

**Effect on M1: none that blocks it.** The date and block rules, the owner mapping and the device classes are useful starting
points for the analysis of the server.

## Reproduce

Sources, generated jobs, raw output and listings are private, in `PIF-Research\logs\stat-layout`. The probes are original
code. Each `job*.ps1` contains the exact sources it used, and `SHA256.txt` lists the hashes.

1. Check the hashes under [Basis](#basis).
2. Open the VM link. The owner types the password. Run each job, for example
   `python vm.py stat D:\Projects\PIF-Research\logs\stat-layout\job1.ps1 200`. A job works in a new NTFS directory and
   removes it.
   - `job1`: layout, 16 build variants, behaviour of 23 objects, and the mismatched build. About 30 seconds.
   - `job2`: limits of sizes and dates, and the protected-page test. Its type check failed because of an error in the test.
   - `job3`: corrected type check with two controls, file ID, and the protected-page test again.
3. The core commands are `cc -m amd64 -o layout layout.c`, and `cc -m amd64 -N nol2ll -DSKIP_EDGE -o behave-nol2ll behave.c`
   for the mismatch. Expect machine `8664` and subsystem 7.
4. The final run uses the [compatibility test](../../../tests/compat/sua-x64-stat/README.md) in this repository, which can
   be repeated in three steps. Its log is private, in `PIF-Research\logs\stat-r2`.
5. Open the private `System32\psxdll.dll` in REA with IDA at image base `180000000` and compare the addresses above.

### What the checks cover

| Check | Scope | Result |
| --- | --- | --- |
| `verify.py`, the first checker | **Only the first ordinary section of `job1` to `job3`:** 129 successful and 26 failed result groups. Its 395 checks compare values, not return codes. It skipped the null pointers, the protected pages and the repeated section, and saw one of four return codes per group | 395 passed |
| `old_archive.py`, added later | The skipped parts: 12 null pointer calls, 150 protected-page results, 15 groups of the repeated section. The deliberately mismatched build is counted but not judged | As expected. In the repeated section a new unnamed pipe has a new number |
| `audit.py`, in the repository | The final run: two builds, 968 single calls, 372 protected-page calls, 6 null pointer calls. It lists every expected case, so a missing one is an error | 3713 passed, 0 failed |
| `audit.py --self-test` | 20 damaged copies of the log | All rejected |

## Handoff to Codex

For the second look, please check:

1. STAT-01 to STAT-03 against the [response](../../reviews/M0-RESPONSE.md#stat-study).
2. The [compatibility test](../../../tests/compat/sua-x64-stat/README.md): are its expectations exactly what was observed, and
   does `audit.py` still accept anything it should reject?
3. Both live controls that were open: the protected page with its own proof of protection, and the shared library build.

The study and its corrections were made on top of `ec1fba8`.
