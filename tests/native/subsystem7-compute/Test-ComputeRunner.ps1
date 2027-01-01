<#
.SYNOPSIS
  Checks Invoke-ComputeTest.ps1: it has to pass as it is, and to reject broken copies of the test for the right reason.
.DESCRIPTION
  Each copy has one defect, except one that has to pass with its own expected.txt. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-ComputeRunner.ps1 -WorkDirectory $env:TEMP\pif-compute-runner
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$lines = 'FAILED: exit code 0, or the lines differ from expected.txt'
$stopped = 'FAILED: exit code 1, or the lines differ from expected.txt'
# Line: all of these lines have to be there. Absent: this line must not be there.
# Change: pairs of the text to replace, which has to be there exactly once, and the new text. A third part names another file than File.
$cases = @(
    @{ Name = 'unchanged'; File = ''; Change = @(); Last = 'PASSED'; Line = 'done' }
    @{ Name = 'other-thread'; File = 'program.c'; Last = $lines
        Line = 'the handler ran once, on the computing thread, in the middle, with the right number: NO', '0 of 2000 handlers right, new calls after each: yes', 'handler: WRONG, the wait returned 0xC0'
        Change = @(, @("    report.thread = NtCurrentTeb();`n    report.helper_thread = helper_thread;",
            "    report.thread = helper_teb;`n    report.helper_thread = helper_thread;")) }
    @{ Name = 'other-number'; File = 'program.c'; Last = $lines
        Line = 'the handler ran once, on the computing thread, in the middle, with the right number: NO', '0 of 2000 handlers right, new calls after each: yes', 'handler: WRONG, the wait returned 0xC0',
            'next wait: ended at once, returned 0xC0, handler: WRONG'
        Change = @(, @('report.number = number;', 'report.number = number ^ 1;')) }
    @{ Name = 'other-count'; File = 'program.c'; Last = $lines; Line = '2000 of 2000 handlers right, new calls after each: NO'
        Change = @(, @('report.handled = handled;', 'report.handled = handled - (request.kind == CALLS);')) }
    @{ Name = 'thread-waits'; File = 'program.c'; Last = $stopped; Line = 'the thread does not wait: NO'
        Change = @(, @('            compute();', "            { LARGE_INTEGER time = { .QuadPart = -500000 }; progress = 1; NtWaitForSingleObject(event, TRUE, &time); }`n            compute();")) }
    @{ Name = 'handler-ends-work'; File = 'program.c'; Last = $stopped; Line = 'progress of the first thread failed: error 258, exit code of the program 0x103'
        Change = @(, @('    report.at = progress;', "    report.at = progress;`n    stop = 1;")) }
    @{ Name = 'other-flag'; File = 'program.c'; Last = $lines; Line = 'result: WRONG, registers: same, upper halves of the vector registers: OTHER in 16 of 16'
        Change = @(, @('    changed = saved;', "    changed = saved;`n    saved.EFlags ^= 1;")) }
    @{ Name = 'other-volatile-register'; File = 'program.c'; Last = $lines; Line = 'result: right, registers: OTHER, upper halves of the vector registers: OTHER in 16 of 16'
        Change = @(, @('    changed = saved;', "    changed = saved;`n    saved.R9 ^= 1;")) }
    @{ Name = 'other-rounding'; File = 'program.c'; Last = $lines; Line = 'result: right, registers: OTHER, upper halves of the vector registers: OTHER in 16 of 16'
        Change = @(, @('    changed = saved;', "    changed = saved;`n    saved.MxCsr = 0x1F80;`n    saved.FltSave.MxCsr = 0x1F80;")) }
    @{ Name = 'special-other-register'; File = 'program.c'; Last = $lines; Line = 'result: right, registers: OTHER, upper halves of the vector registers: same'
        Absent = 'result: right, registers: OTHER, upper halves of the vector registers: OTHER in 16 of 16'
        Change = @('static CONTEXT saved;', "static CONTEXT saved;`nstatic ULONG direct;"), @('    report_handler(number, NULL);', "    report_handler(number, NULL);`n    direct = 1;"),
            @('            compute();', "            compute();`n            found.fixed[3] ^= direct;") }
    @{ Name = 'other-stack'; File = 'program.c'; Last = $lines; Line = 'result: right, registers: OTHER, upper halves of the vector registers: same, handlers: 0'
        Change = @(, @('            compute();', "            compute();`n            found.stack_moved = 8;")) }
    # The registers xmm0 to xmm15 belong to the part that is left out.
    @{ Name = 'registers-not-saved'; File = 'program.c'; Last = $lines; Line = 'result: right, registers: OTHER, upper halves of the vector registers: OTHER in 16 of 16'
        Change = @(, @('saved.ContextFlags = CONTEXT_FULL; ', 'saved.ContextFlags = CONTEXT_CONTROL | CONTEXT_INTEGER; ')) }
    # Not a defect: a handler that leaves the vector registers alone. It shows that SUA's way loses the upper halves only to the handler.
    # It gets its own expected.txt, and has to match all of it.
    @{ Name = 'handler-without-vectors'; File = 'compute.asm'; Last = 'PASSED'; Line = 'done'
        Change = @('result: right, registers: same, upper halves of the vector registers: OTHER in 16 of 16', 'result: right, registers: same, upper halves of the vector registers: same', 'expected.txt'), @("    mov     [rsp + 28h], rcx`n    destroy`n", "    mov     [rsp + 28h], rcx`n"), @("    vmovaps reg, ymm0`n    endm`n    mov     rcx, [rsp + 28h]", "    endm`n    mov     rcx, [rsp + 28h]") }
    # Here it leaves one of them alone, always or only once. An earlier form of the test did not say how many were lost, and accepted both.
    @{ Name = 'handler-spares-one-vector'; File = 'compute.asm'; Last = $lines; Line = 'result: right, registers: same, upper halves of the vector registers: OTHER in 15 of 16', '50 of 50 more with the same findings', 'done'
        Change = @("<ymm6, ymm7, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>`n    vinsertf128", "<ymm6, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>`n    vinsertf128"), @("<ymm6, ymm7, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>`n    vmovaps reg, ymm0", "<ymm6, ymm8, ymm9, ymm10, ymm11, ymm12, ymm13, ymm14, ymm15>`n    vmovaps reg, ymm0") }
    @{ Name = 'handler-spares-one-vector-once'; File = 'compute.asm'; Last = $lines; Line = 'result: right, registers: same, upper halves of the vector registers: OTHER in 16 of 16', '49 of 50 more with the same findings',
            'no. 9 is different: the thread does not wait: yes, the handler is right: yes, result: right, registers: same, upper halves of the vector registers: OTHER in 15 of 16'
        Change = @("own_control dd ?`n", "own_control dd ?`nspared dq 2 dup (?)`ntimes dd ?`n"), @("    mov     [rsp + 28h], rcx`n    destroy`n", "    mov     [rsp + 28h], rcx`n    vextractf128 xmmword ptr [spared], ymm7, 1`n    destroy`n"),
            @("    mov     rcx, [rsp + 28h]`n", "    inc     times`n    cmp     times, 10`n    jne     @F`n    vinsertf128 ymm7, ymm7, xmmword ptr [spared], 1`n@@:`n    mov     rcx, [rsp + 28h]`n") }
    @{ Name = 'no-alert'; File = 'program.c'; Last = $lines; Line = '2000 of 2000 handlers right, new calls after each: yes'; Absent = 'next wait: ended at once, returned 0x101, handler: none'
        Change = @(, @('NtAlertThread(thread) < 0', 'thread == NULL')) }
    @{ Name = 'result-repaired'; File = 'program.c'; Last = $lines; Line = 'wrong results: none', 'the wrong ones are exactly the calls that were interrupted inside: NO'
        Change = @(, @('    changed = saved;',
            "    changed = saved;`n    if (saved.Rax == *(const ULONG UNALIGNED *)((const BYTE *)(ULONG_PTR)NtReleaseSemaphore + 4)) saved.Rax = 0;")) }
    @{ Name = 'inside-not-seen'; File = 'program.c'; Last = $lines; Line = 'the wrong ones are exactly the calls that were interrupted inside: NO'
        Change = @(, @('helper_thread ? saved_rax : 0;', 'helper_thread && number % 64 != 0 ? saved_rax : 0;')) }
    @{ Name = 'one-other-result'; File = 'program.c'; Last = $lines
        Line = 'wrong results: yes, OTHERS', 'the wrong ones are exactly the calls that were interrupted inside: NO', 'wrong results: YES'
        Change = @(, @('        if (status != 0) {', "        if (progress == 100) status = 5;`n        if (status != 0) {")) }
    # The next six are for findings of the review. Earlier forms of the test accepted them.
    @{ Name = 'one-call'; File = 'program.c'; Last = $stopped; Line = 'new calls failed: error 258, exit code of the program 0x103'
        Change = @('        status = NtReleaseSemaphore(', "        if (progress) { progress++; continue; }`n        status = NtReleaseSemaphore("), @('report->calls = progress;', 'report->calls = 1;') }
    @{ Name = 'one-call-counted-as-many'; File = 'program.c'; Last = $stopped; Line = 'new calls failed: error 258, exit code of the program 0x103'
        Change = @(, @('        status = NtReleaseSemaphore(', '        status = progress ? 0 : NtReleaseSemaphore(')) }
    @{ Name = 'last-call-stalls'; File = 'program.c'; Last = $stopped
        Line = 'the wrong ones are exactly the calls that were interrupted inside: yes', 'new calls failed: error 258, exit code of the program 0x103'
        Change = @('    write_report(&report, 1);', "    if (!helper_thread && handled == 2000) report.at = 1;`n    write_report(&report, 1);"),
            @('        status = NtReleaseSemaphore(', "        if (handled == 2000 && number_for_handler == 0) continue;`n        status = NtReleaseSemaphore("),
            @('    wrong.count = wrong.last = 0;', "    if (wrong.count) number_for_handler = 0;`n    wrong.count = wrong.last = 0;") }
    @{ Name = 'computation-stalls'; File = 'program.c'; Last = $stopped; Line = 'progress of the first thread failed: error 258, exit code of the program 0x103'
        Change = @('static volatile WRONG_CALLS wrong;', "static volatile WRONG_CALLS wrong;`nstatic volatile ULONG computing;"),
            @('    write_report(&report, 1);', "    if (computing) report.at = 1;`n    write_report(&report, 1);`n    while (computing && !stop) YieldProcessor();"),
            @('            compute();', "            computing = 1;`n            compute();`n            computing = 0;") }
    @{ Name = 'wrong-one-call-later'; File = 'program.c'; Last = $lines
        Line = 'wrong results: yes, always the number of the system call', 'the wrong ones are exactly the calls that were interrupted inside: NO'
        Change = @('static volatile WRONG_CALLS wrong;', "static volatile WRONG_CALLS wrong;`nstatic NTSTATUS moved;"),
            @('        if (status != 0) {', "        if (!moved && status != 0) { moved = status; status = 0; } else if (moved > 1) { status = moved; moved = 1; }`n        if (status != 0) {") }
    @{ Name = 'special-handler-reports-wrong'; File = 'program.c'; Last = $lines
        Line = 'the wrong ones are exactly the calls that were interrupted inside: yes', 'wrong results: YES'
        Change = @(, @('    report.wrong = wrong;', "    report.wrong = wrong;`n    report.wrong.count += !helper_thread && number % 64 == 0;")) }
    @{ Name = 'old-progress'; File = 'program.c'; Last = $lines
        Line = 'the handler ran once, on the computing thread, in the middle, with the right number: NO', '2000 of 2000 handlers right, new calls after each: NO'
        Change = @(, @('    report.at = progress;', '    report.at = 1;')) }
    @{ Name = 'end-hides-wrong'; File = 'program.c'; Last = $lines; Line = 'the wrong ones are exactly the calls that were interrupted inside: NO'
        Change = @(, @('    report->wrong = wrong;', "    report->wrong = wrong;`n    report->wrong.count = 0;")) }
    @{ Name = 'one-call-left-out'; File = 'program.c'; Last = $lines; Line = 'calls counted by the program and by the semaphore: OTHER numbers'
        Change = @(, @('        status = NtReleaseSemaphore(', '        status = progress == 0 ? 0 : NtReleaseSemaphore(')) }
    @{ Name = 'late-end'; File = 'program.c'; Last = $stopped; Line = 'the program did not end within 5000 ms', 'it ended later, with the right exit code'
        Change = @(, @('        if (request.kind == END)', "        if (request.kind == END) { LARGE_INTEGER time = { .QuadPart = -70000000 }; NtWaitForSingleObject(event, FALSE, &time); }`n        if (request.kind == END)")) }
    @{ Name = 'special-is-ordinary'; File = 'computetest.c'; Last = $stopped; Line = 'report of the handler failed: error 258, exit code of the program 0x103'
        Change = @(, @('QUEUE_USER_APC_FLAGS_SPECIAL_USER_APC)', 'QUEUE_USER_APC_FLAGS_NONE)')) }
    @{ Name = 'ordinary-is-special'; File = 'computetest.c'; Last = $stopped; Line = 'handler during the computation: YES, the computation goes on: yes'
        Change = @(, @('number = interrupt(ORDINARY);', 'number = interrupt(SPECIAL);')) }
    @{ Name = 'other-exit-code'; File = 'program.c'; Last = $lines; Line = 'exit code of the program: WRONG, a report that nobody read: none'
        Change = @(, @('NtTerminateProcess(THIS_PROCESS, request.exit_code);', 'NtTerminateProcess(THIS_PROCESS, request.exit_code ^ 0x200);')) }
    @{ Name = 'other-subsystem'; File = 'Invoke-ComputeTest.ps1'; Last = $lines
        Line = 'program: Windows says subsystem 1. The program says subsystem 1, version 6.0, and has a second thread: yes'
        Change = @(, @('/SUBSYSTEM:POSIX', '/SUBSYSTEM:NATIVE,6.0')) }
    @{ Name = 'missing-line'; File = 'expected.txt'; Last = $lines; Line = 'exit code of the program: right, a report that nobody read: none'
        Change = @(, @("exit code of the program: right, a report that nobody read: none`n", '')) }
)
foreach ($case in $cases) {
    $folder = New-Item -ItemType Directory -Path "$work\$($case.Name)"
    Get-ChildItem -LiteralPath $PSScriptRoot -File | Copy-Item -Destination $folder
    foreach ($pair in $case.Change) {
        $path = "$folder\$(if ($pair.Count -gt 2) { $pair[2] } else { $case.File })"
        $text = [IO.File]::ReadAllText($path).Replace("`r`n", "`n")
        if ($text.Split([string]$pair[0]).Count -ne 2) { throw "$($case.Name): the text to change is not there exactly once" }
        [IO.File]::WriteAllText($path, $text.Replace($pair[0], $pair[1]))
    }
}

$bad = @($cases | ForEach-Object -ThrottleLimit 3 -Parallel {
    $output = @(& "$using:work\$($_.Name)\Invoke-ComputeTest.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $output | Set-Content -LiteralPath "$using:work\$($_.Name).txt"
    $missing = @($_.Line | Where-Object { $output -cnotcontains $_ })
    $right = $code -eq [int]($_.Last -ne 'PASSED') -and $output[-1] -ceq $_.Last -and $missing.Count -eq 0 -and
        -not ($_.ContainsKey('Absent') -and $output -ccontains $_.Absent)
    [pscustomobject]@{ Name = $_.Name; Right = $right; Code = $code; Last = $output[-1] }
} | ForEach-Object {
    [Console]::Out.WriteLine(('{0}: {1}, exit code {2}, {3}' -f $_.Name, $(if ($_.Right) { 'as expected' } else { 'WRONG' }), $_.Code, $_.Last))
    if (-not $_.Right) { $_ }
})
$left = @(Get-Process | Where-Object { $_.Path -like "$work\*" })
"$($cases.Count) copies, $($bad.Count) wrong, $($left.Count) processes left"
if ($bad.Count -or $left.Count) { 'FAILED'; exit 1 }
'PASSED'
exit 0
