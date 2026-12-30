# Process creation and messages in SUA

This test records how the Windows 8 SUA creates processes and how they are connected to the server. It is a historical
reference, not a proposal for PIF and not a test of POSIX conformance. The [study](../../../docs/research/interix/PROCESS-MODEL.md)
explains the results.

## Expected behaviour

**From inside**, `expected.txt`:

| Lines | Expectation |
| --- | --- |
| `FORK` | The child has its own memory, but shares the file offset, also through descriptor 256 |
| `VFORK` | The child has its own process ID, but shares the parent's memory |
| `BUFFER` | An invalid buffer gives error 14, `EFAULT`, on every path: through the server on both sides of its limit of 2048 bytes, and directly |
| `ATFORK` | `1` and `2` are "prepare" handlers, `p` and `q` "parent", `c` and `d` "child". `S` means that the other thread is not running in the child |

**From outside**, `expected-outside.txt`. The probe keeps one process with 40 children that wait on a pipe, and one `vfork`
child. Each child opens a file whose name says which descriptor of the test file it still has, and reports that it is ready
before it blocks. An observer looks at every one of these processes:

- 41 processes, so the `vfork` child is not one of them. The first process is the direct NT parent of the 40 others.
- Two threads, one port handle and one section of 128 KiB in each process. The server has a handle to the same section. The
  41 sections are 41 different objects. Each process has one mapped region of that size. That this region is a view of that
  section was read in the code, not observed.
- Parent, child and server share the file object of the test file. 30 children keep only the descriptor from `open`, and
  their driver handle has access 1 (read). The other 10 keep only the one from `fcntl(F_DUPFD)`, with access 3 (read and
  write). This is checked for each child: its own file name says what it kept, and its own handles show the access.
  The names also carry the child's number, and 0 to 39 must appear once each.
- The first process has one more driver handle, with access `12019f`, whose object no child holds. With `fork` in place of
  the last `vfork`, the first process does not have it (both OBSERVED). The likely reason is that the server supplies it when
  the `vfork` child first writes to the inherited standard output (INFERRED). The test does not tie the handle to a
  descriptor and does not watch the write.
- In each of 10 samples, all 40 children have a thread that waits for the reply to an LPC request.

The job also fails in these cases:

- In a sample, the server process seen at the start is gone, or has 40 threads or more. With 40, the test could not show
  that blocked calls hold no thread each. A smaller growth is accepted and printed.
- One of the five named ports is missing or is not of type `ALPC Port`.
- A child ends by a signal or with a status other than 0. The runner tests this check with one child of each kind.

## Files

| File | Purpose |
| --- | --- |
| `forkstate.c` | The probe, in strict C89 |
| `run.sh` | Builds it for x64 and x86, checks both, tests its own checks, then starts the processes for the observer |
| `observe.ps1` | The observer. It only reads. It duplicates handles into itself to ask for their type, name and size |
| `make_job.py` | Packs everything into one PowerShell script that works in a new temporary directory and removes it |

[`../lib`](../lib) holds the parts that are shared with the other tests: `runner.sh` and `job.py`.

## Run

1. On the host: `python make_job.py job.ps1`.
2. On the reference VM, run `job.ps1` in a 64-bit PowerShell as administrator. It takes about 20 seconds and needs the SUA
   SDK, Visual Studio 2012 and an NTFS volume.
3. Only `JOB PASSED` and exit code 0 are a pass.

Verified on 2026-12-29: passed. Seven broken copies failed as they should: one wrong line in `expected-outside.txt`, `fork` in
place of the last `vfork` (42 processes), a child that ends with status 1, a child that ends by a signal, one more required
port that does not exist, two children with swapped descriptors, and one sample without the server. After that, the check of the
child numbers was made stricter. The changed test passed on the VM, and three more broken copies failed as they should: a child
number changed to 99, a child number used twice, and the swapped descriptors again.
