# M0 third review experiment record

2026-12-28 · [Review](../../reviews/M0-REVIEW-R3.md) · [Original controls](M0-R2-LOG.md#r2-3-abi-runner-controls)

## R3-1. Snapshot

The [review](../../reviews/M0-REVIEW-R3.md#2-reviewed-git-revision-and-working-tree-state) records HEAD and
the SHA-256 of the private manifest. Reproduce it from the repository root on the reviewed working tree.
The input is the checked-out bytes, including new files. Each manifest row uses a lowercase digest, two
spaces, the repository-relative path with forward slashes and one LF. The following prints the count and digest.

```python
from hashlib import sha256
from pathlib import Path
from subprocess import check_output

roots = [
    "tests/abi", "tools/inventory", "docs/research/interix", "docs/research/posix",
    "docs/decisions", "docs/milestones", "docs/reviews/M0-RESPONSE.md", "docs/DECISIONS.md",
    "docs/research/QUESTIONS.md", "docs/ROADMAP.md", "docs/PROGRESS.md",
]
paths = check_output(["git", "-c", "safe.directory=D:/Projects/PIF", "ls-files",
                      "--cached", "--others", "--exclude-standard", "--", *roots], text=True)
paths = sorted(set(paths.splitlines()))
records = [sha256(Path(p).read_bytes()).hexdigest() + "  " + p + "\n" for p in paths]
print(len(paths), sha256("".join(records).encode("utf-8")).hexdigest())
```

Each negative control used an isolated copy on NTFS. Private results and the manifest
are in the research archive. Each guest job reported cleanup. The guest session was closed.

## R3-2. Reference builds

**OBSERVED.** Follow the [ABI build instructions](../../../tests/abi/README.md) with fresh work paths.
Wait for the terminal record in the result file. Check the executable headers separately using the PE
signature, COFF machine, optional-header magic and subsystem. Compare the main and library records
against their corresponding fixtures. Check the diagnostic about the live address separately.
Use the target flags listed in [the build matrix](../../../tests/abi/run_abi_probe.sh#L121).

| Compiler and target | Variants | Result |
| --- | --- | --- |
| Windows 8 SUA x86 | `cc`, `cc -O`, `c89 -D_ALL_SOURCE` | All three returned 81 main records and matched after the documented C89 macro adjustment. |
| Windows 8 SUA amd64 | Same three, default `cc`, `cc -m amd64 -N nol2ll` | All five returned 81 main records. The last is a deliberate mismatch. |
| Windows 11 MSVC 14.51 | x86 and x64 with `/Od` and `/O2` | All four matched. One numeric `macro._MSC_VER` per main output. The front-end checks ran. |

All 16 SUA images used subsystem 7. All eight MSVC images used subsystem 3. The machines were 0x14c
and 0x8664 as requested. The default guest pair was 0x8664. Clean runs ended with `failures=0` and
zero changed observations or skips. The receiver recovered eight correctly typed arguments in all
variants. Both ordinary amd64 and the deliberate mismatch advertised `macro.lp64=1`. Their measured
`long` widths differed. Only the latter lost high bits of the observed x64 address through `unsigned long`.

## R3-3. File layout and type identity

**OBSERVED.** On the guest, create a private 21-byte file from SUA. For each of the three modes below,
compile a separate caller using the [runner's compiler environment](../../../tests/abi/run_abi_probe.sh).
Use an aligned buffer large enough for either structure. Record the declared member offsets, call `stat`
and inspect the object representation with `memcpy` into four-byte and eight-byte integers. Compare the
known length with the declared field and the eight bytes at 40 on amd64. Compare the owner at 28 with
the creating account on that file. For files supplied by another creator, use the normal build's owner
as the reference. Never assume that the caller owns an arbitrary input.

| Caller | `sizeof(struct stat)` | `st_uid` offset | `st_size` offset | Read 21 | `sizeof(FILE)` |
| --- | ---: | ---: | ---: | --- | ---: |
| x86 | 132 | 20 | 28 | Yes | 84 |
| amd64 | 232 | 28 | 40 | Yes | 152 |
| amd64 with rewriting disabled | 132 | 20 | 28 | No | 144 |

Both amd64 buffers contained 21 at byte 40 and the owner ID at byte 28. The mismatched caller interpreted
that ID as its size. The normal amd64 stream addresses relative to `stdin` were 152 and 304 bytes.
With rewriting off they were 144 and 288. **INFERRED.** The second pair is consistent with the earlier
lost diagnostic. These address measurements alone cannot establish exactly where that write went.
The mismatched calls are observations specific to this library.

**OBSERVED.** For each selected SDK alias, put two function definitions with the same name in a temporary
C++ translation unit, one taking the alias and one taking the candidate type from the
[type table](../interix/HISTORICAL-ABI.md#types). Use unique names per pair. Check the duplicate-definition
diagnostic for each pair, then check that distinct arguments (`int` and `double`) compile. Both ordinary
SUA targets gave 17 expected collisions and zero errors for the distinct pair. This checks effective types.
The source declaration itself needs the header. On both host targets I compiled separate C files with
the probe includes. Nine selected POSIX names were unavailable. The `off_t`, `size_t` and `time_t` controls compiled.

## R3-4. Negative controls

**OBSERVED.** Run [the guest self-test](../../../tests/abi/check_runner.sh) from a separate clean copy.
The counts below are the failures reported by each damaged run. The self-test itself ended with zero failures.

| Extra record | Missing dumpbin | Empty listing | Macro change | Other error | Other error behind control |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 8 | 22 | 2 | 4 | 2 | 1 |

Changing only the mismatched library fixture gave `failures=0 changed_observations=1`.
On the host, removing the image headers, emptying the listings, adding a record or forcing an impossible
`long` width each triggered a failure. Simulating an absent front end produced one skip.

Further controls reproduced two new false passes. Use the same clean commands on separate source copies.

- **ABI-06, SUA.** Insert `grep -E '^_?[a-z_]+:| ret'` between the CR filter and file redirection
  in [the guest script](../../../tests/abi/run_abi_probe.sh#L96). Each output retained five names and five returns.
  Both listings passed and the final failure and change counts stayed at zero.
- **ABI-06, host.** Capture the complete disassembly before [the comparison](../../../tests/abi/Invoke-HostAbiProbe.ps1#L78).
  Use `findstr /r /c:"^[a-z_A-Z].*:$" /c:"^ *00*:" complete.txt > calls.txt` on the genuine output.
  The two listings shrank from 71 and 72 lines to 10 each. All five functions retained their first instruction.
  Neither output could establish argument placement. Both passed.
- **ABI-07, host.** Replace [the compiler record](../../../tests/abi/abi_probe.c#L215) with two identical
  `puts("macro._MSC_VER=invalid")` statements. The runner removed both records and finished with zero
  failures and zero skips. The clean probe emitted a single numeric record in each configuration.

## R3-5. Inventory

**OBSERVED.** Repeat the [second review controls](M0-R2-LOG.md#r2-2-inventory-metadata-and-startup) with the
[corrected script](../../../tools/inventory/Get-SuaInventory.ps1). In 64-bit Windows PowerShell 5.1, six
malformed images gave six diagnostics including the 92-byte control. One real image of each machine
type was counted. Text was ignored. The separate 32-bit script launch was blocked by execution policy.
The 32-bit result is attributed to [Claude](../../reviews/M0-RESPONSE.md#second-review).

Windows 8 PowerShell 3.0 enumerated 8,058 paths, three read errors and zero traversal errors. I counted
223 x86 and 124 AMD64 subsystem-7 paths and eight AMD64 subsystem-3 paths. All 12 selected hashes agreed
with the earlier inventory. These are PE header counts. The executable tests in R3-2 establish launch
only for the particular programs exercised.
