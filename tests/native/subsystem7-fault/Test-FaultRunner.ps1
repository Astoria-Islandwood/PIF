<#
.SYNOPSIS
  Checks Invoke-FaultTest.ps1: it has to pass as it is, and to reject broken copies of the test for the right reason.
.DESCRIPTION
  Each copy has one defect, except two that have to pass with their own expected.txt. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-FaultRunner.ps1 -WorkDirectory $env:TEMP\pif-fault-runner
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$lines = 'FAILED: exit code 0, or the lines differ from expected.txt'
$stopped = 'FAILED: exit code 1, or the lines differ from expected.txt'
# Line: all of these lines have to be there. Fits: each line about a fault for the debugger has to match this pattern.
# Except: one of these lines, and only one, has to match this pattern and not the one in Fits.
# Change: pairs of the text to replace, which has to be there exactly once, and the new text. A third part names another file than File.
# A copy without a defect gets its own expected.txt, and has to match all of it.
$last = @(
    @("    if (!RtlAddVectoredExceptionHandler(1, own_handler))`n        FAIL(5);", '    RtlSetUnhandledExceptionFilter(own_handler);'),
    @('void destroy_volatile(void);', "void destroy_volatile(void);`nNTSYSAPI PVOID NTAPI RtlSetUnhandledExceptionFilter(PVECTORED_EXCEPTION_HANDLER handler);")
)
$given_back = @(
    @("    if (NtCurrentTeb() != first_thread || now == NOBODY)`n        return EXCEPTION_CONTINUE_SEARCH;", "    if (NtCurrentTeb() == first_thread && now == NOBODY)`n        NtRaiseException(pointers->ExceptionRecord, pointers->ContextRecord, FALSE);`n    if (NtCurrentTeb() != first_thread)`n        return EXCEPTION_CONTINUE_SEARCH;"),
    @('void destroy_volatile(void);', "void destroy_volatile(void);`nNTSYSAPI NTSTATUS NTAPI NtRaiseException(EXCEPTION_RECORD *record, CONTEXT *context, BOOLEAN first);")
)
function Get-Line([string] $Name, [int] $Way, [hashtable] $Other = @{}) {
    $is = @{ Knows = 'yes'; Stop = 'after'; At = 'right'; Waits = 'yes'; Handler = 'right'; Count = 1; Memory = 'right'; Then = 'right'; Changed = ': none' }
    foreach ($key in $Other.Keys) {
        if (-not $is.ContainsKey($key)) { throw "no part of a line: $key" }
        $is[$key] = $Other[$key]
    }
    "${Name}: the server knows the fault: $($is.Knows)" + $(if ($Way -eq 3) { " ($($is.Stop) a breakpoint of ntdll), its registers: $($is.At)" }) +
        ", the program waits for the server: $($is.Waits), handler: $($is.Handler), handled for the server: $($is.Count), by itself: 0, then memory: $($is.Memory), registers: $($is.Then)" +
        $(if ($Way -eq 3) { ", changed since the fault$($is.Changed)" })
}
# A line of a server that does not save the vector registers. xmm0 to xmm5 are mostly right, but not always, and the cause is not known. So the
# pattern allows them, the same ones in both lists, and no other register. All of xmm6 to xmm15 have to be there.
function Get-VectorPattern([string] $Name, [string] $Stop, [string] $Before = '') {
    $list = "${Before}SOME " + ((6..15 | ForEach-Object { "xmm$_" }) -join ' ')
    $pattern = [regex]::Escape((Get-Line 'NAME' 3 @{ Stop = $Stop; Then = "WRONG$list"; Changed = ":$list" })).Replace('NAME', $Name)
    '^' + ([regex] 'SOME').Replace($pattern, '(?<some>( xmm[0-5])*)', 1).Replace('SOME', '\k<some>') + '$'
}
$vectors_lost = (Get-VectorPattern '(no\. \d+ is different: )?(bad memory access|division by zero|illegal instruction)' 'after') + '|' +
    (Get-VectorPattern 'the server is the debugger' 'without')
$three = 'WRONG rbx rsi rdi'
foreach ($name in 'bad memory access', 'division by zero', 'illegal instruction') {
    $last += , @((Get-Line $name 3), (Get-Line $name 3 @{ Stop = 'without' }), 'expected.txt')
    $given_back += , @((Get-Line $name 3), (Get-Line $name 3 @{ Stop = 'without'; At = $three; Then = $three }), 'expected.txt')
}
$last += , @('signal: the server knows the fault: yes (after', 'signal: the server knows the fault: yes (without', 'expected.txt')
$given_back += , @('signal: the server knows the fault: yes (after a breakpoint of ntdll), its registers: right', "signal: the server knows the fault: yes (without a breakpoint of ntdll), its registers: $three", 'expected.txt')
# One more error in the copy that already expects wrong registers, on the tenth return from an illegal instruction. This is no. 27 of the 60.
$once = '{ static ULONG back; if (request.fault == INSTRUCTION && request.handling == NOBODY && ++back == 10)'
$hidden = foreach ($one in @(
    @{ Name = 'register'; At = '    go_back(&saved);'; Do = 'saved.R9 ^= 1;'; Line = @{ Then = "$three r9"; Changed = ': r9' } }
    @{ Name = 'register-already-wrong'; At = '    go_back(&saved);'; Do = 'saved.Rbx ^= 1;'; Line = @{ Then = $three; Changed = ': rbx' } }
    @{ Name = 'stack'; At = '        report.kind = WENT_ON;'; Do = 'found.stack_moved = 8;'; Line = @{ Then = 'WRONG rbx rsp rsi rdi'; Changed = ': rsp' } }
    @{ Name = 'count'; At = '        report.kind = WENT_ON;'; Do = 'handled++;'; Line = @{ Then = $three; Count = 2 } }
    @{ Name = 'memory'; At = '        report.kind = WENT_ON;'; Do = 'cell ^= 1;'; Line = @{ Then = $three; Memory = 'WRONG' } })) {
    $line = Get-Line 'illegal instruction' 3 ($one.Line + @{ Stop = 'without'; At = $three })
    @{ Name = "no-breakpoint-one-wrong-$($one.Name)"; File = 'program.c'; Last = $lines; Line = "no. 27 is different: $line", '59 of 60 more with the same findings', 'done'
        Change = $given_back + , @($one.At, "    $once $($one.Do) }`n$($one.At)") }
}
$vectors_left_out = @("    context.ContextFlags = CONTEXT_FULL;`n    if (!GetThreadContext(first_thread, &context) || !WriteProcessMemory", "    context.ContextFlags = CONTEXT_CONTROL | CONTEXT_INTEGER;`n    if (!GetThreadContext(first_thread, &context) || !WriteProcessMemory")
$cases = @(
    @{ Name = 'unchanged'; File = ''; Change = @(); Last = 'PASSED'; Line = 'done' }
    @{ Name = 'other-thread'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Handler = 'WRONG' }), (Get-Line 'division by zero' 3 @{ Handler = 'WRONG' })
        Change = @(, @("    report.kind = HANDLER;`n    report.thread = NtCurrentTeb();", "    report.kind = HANDLER;`n    report.thread = &saved;")) }
    @{ Name = 'other-number'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Handler = 'WRONG' }), (Get-Line 'division by zero' 3 @{ Handler = 'WRONG' })
        Change = @(, @('report.number = number;', 'report.number = number ^ 1;')) }
    @{ Name = 'asks-from-other-thread'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Knows = 'NO' }), (Get-Line 'bad memory access' 3)
        Change = @(, @("        report.kind = ASKED;`n        report.thread = NtCurrentTeb();", "        report.kind = ASKED;`n        report.thread = &saved;")) }
    @{ Name = 'other-code'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'division by zero' 2 @{ Knows = 'NO' }), (Get-Line 'division by zero' 3)
        Change = @(, @('        write_report(&report, 2);', "        report.fault.ExceptionCode ^= 1;`n        write_report(&report, 2);")) }
    @{ Name = 'other-bad-address'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Knows = 'NO' }), (Get-Line 'division by zero' 2)
        Change = @(, @('        write_report(&report, 2);', "        report.fault.ExceptionInformation[1] ^= 8;`n        write_report(&report, 2);")) }
    @{ Name = 'other-instruction-address'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'illegal instruction' 2 @{ Knows = 'NO' })
        Change = @(, @('        write_report(&report, 2);', "        report.fault.ExceptionAddress = NULL;`n        write_report(&report, 2);")) }
    @{ Name = 'one-wrong-record'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2), (Get-Line 'division by zero' 2), (Get-Line 'illegal instruction' 2), ('no. 37 is different: ' + (Get-Line 'bad memory access' 2 @{ Knows = 'NO' })), '59 of 60 more with the same findings'
        Change = @(, @('        write_report(&report, 2);', "        { static int asked; report.fault.ExceptionCode ^= ++asked == 40; }`n        write_report(&report, 2);")) }
    # The same with the debugger: one wrong register at the fault, which is right again when the program goes on.
    @{ Name = 'one-wrong-register'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'illegal instruction' 3), ('no. 37 is different: ' + (Get-Line 'bad memory access' 3 @{ At = 'WRONG r9'; Changed = ': r9' })), '60 of 60 more with the same findings', '59 of 60 more with the same findings'
        Change = @('        cell = 0;', "        { static ULONG asked; once = request.handling == NOBODY && ++asked == 40; }`n        put.general[7] ^= once;`n        cell = 0;"),
            @('        report.cell = cell;', "        found.general[7] ^= once;`n        report.cell = cell;"), @('static volatile ULONGLONG cell;', "static volatile ULONGLONG cell;`nstatic ULONG once;") }
    @{ Name = 'does-not-wait'; File = 'program.c'; Last = $stopped
        Line = (Get-Line 'bad memory access' 2 @{ Waits = 'NO'; Handler = 'WRONG' }), 'the program did not end: a report came, requested exit code 0xB, present exit code 0xB'
        Change = @(, @("        read_from_test(&answer, sizeof answer, 3);`n        signal_handler(answer.number, pointers->ContextRecord);", "        signal_handler(0, pointers->ContextRecord);`n        read_from_test(&answer, sizeof answer, 3);")) }
    @{ Name = 'other-register'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Then = 'WRONG r9' }), (Get-Line 'division by zero' 3 @{ Then = 'WRONG r9'; Changed = ': r9' })
        Change = @(, @("static void repair(CONTEXT *context)`n{`n    const BYTE *const after[KINDS] = { access_after, divide_after, instruction_after, stack_after };`n", "static void repair(CONTEXT *context)`n{`n    const BYTE *const after[KINDS] = { access_after, divide_after, instruction_after, stack_after };`n`n    context->R9 ^= 1;")) }
    @{ Name = 'other-vector-register'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Then = 'WRONG xmm7' }), (Get-Line 'division by zero' 3 @{ Then = 'WRONG xmm7'; Changed = ': xmm7' })
        Change = @(, @("static void repair(CONTEXT *context)`n{`n    const BYTE *const after[KINDS] = { access_after, divide_after, instruction_after, stack_after };`n", "static void repair(CONTEXT *context)`n{`n    const BYTE *const after[KINDS] = { access_after, divide_after, instruction_after, stack_after };`n`n    context->Xmm7.Low ^= 1;")) }
    @{ Name = 'other-stack'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Then = 'WRONG rsp' }), (Get-Line 'division by zero' 3 @{ Then = 'WRONG rsp'; Changed = ': rsp' })
        Change = @(, @('        report.kind = WENT_ON;', "        found.stack_moved = 8;`n        report.kind = WENT_ON;")) }
    @{ Name = 'vectors-not-saved'; File = 'faulttest.c'; Last = $lines; Line = (Get-Line 'bad memory access' 2), 'done'; Fits = $vectors_lost; Change = @(, $vectors_left_out) }
    # The same with one more error in one of the 60. An earlier form of this list did not see another register there.
    @{ Name = 'vectors-not-saved-one-wrong-register'; File = 'faulttest.c'; Last = $lines; Line = (Get-Line 'bad memory access' 2), 'done'; Fits = $vectors_lost
        Except = Get-VectorPattern 'no\. 27 is different: illegal instruction' 'after' ' r9'
        Change = $vectors_left_out, @('    go_back(&saved);', "    $once saved.R9 ^= 1; }`n    go_back(&saved);", 'program.c') }
    @{ Name = 'not-repeated'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Memory = 'WRONG' }), (Get-Line 'division by zero' 2), (Get-Line 'bad memory access' 3 @{ Memory = 'WRONG' }), (Get-Line 'division by zero' 3)
        Change = @(, @('        context->Rcx = (ULONG64)&cell;', '        context->Rip = (ULONG64)after[ACCESS];')) }
    @{ Name = 'handler-twice'; File = 'program.c'; Last = $lines
        Line = (Get-Line 'bad memory access' 2 @{ Count = 2 }), (Get-Line 'bad memory access' 3 @{ Count = 2 })
        Change = @(, @('    handled++;', '    handled += 2;')) }
    @{ Name = 'handles-in-secret'; File = 'program.c'; Last = $stopped
        Line = 'second news of the fault: a report came instead'
        Change = @(, @("    if (NtCurrentTeb() != first_thread || now == NOBODY)`n        return EXCEPTION_CONTINUE_SEARCH;", "    if (NtCurrentTeb() != first_thread)`n        return EXCEPTION_CONTINUE_SEARCH;`n    if (now == NOBODY) {`n        repair(pointers->ContextRecord);`n        return EXCEPTION_CONTINUE_EXECUTION;`n    }")) }
    @{ Name = 'does-not-handle-itself'; File = 'program.c'; Last = $stopped
        Line = 'a fault that the program handles itself: the server was asked to handle it'
        Change = @(, @("        by_itself++;`n        repair(pointers->ContextRecord);", "        by_itself++;`n        return EXCEPTION_CONTINUE_SEARCH;")) }
    @{ Name = 'hides-own-handler'; File = 'program.c'; Last = $lines
        Line = 'a fault that the program handles itself: the server is told first: yes, and asked to handle it: no, handled for the server: 0, by itself: 0, then memory: right, registers: right'
        Change = @(, @('        by_itself++;', '')) }
    # Not a defect: the handler in the program is the last one, after all others. Then the one of ntdll.dll with the breakpoint does not run.
    @{ Name = 'own-last-handler'; File = 'program.c'; Last = 'PASSED'; Line = 'done'; Change = $last }
    # The same with a defect. An earlier form of this list accepted it in the copy above.
    @{ Name = 'own-last-handler-one-wrong-record'; File = 'program.c'; Last = $lines; Line = '59 of 60 more with the same findings', '60 of 60 more with the same findings', 'done'
        Change = $last + , @('        write_report(&report, 2);', "        { static int asked; report.fault.ExceptionCode ^= ++asked == 40; }`n        write_report(&report, 2);") }
    # Not a defect of the test: the program passes the fault on itself, without the last handler of ntdll.dll. Then rbx, rsi and rdi are not those of the fault.
    @{ Name = 'no-breakpoint'; File = 'program.c'; Last = 'PASSED'; Line = 'done'; Change = $given_back }
    # The same with one more error. An earlier form of the test accepted it, because it did not say what was wrong after the fault.
    $hidden
    @{ Name = 'server-gives-other-code'; File = 'faulttest.c'; Last = $lines
        Line = 'no handler for the signal: the server knows the fault: yes, it ends the program with code 11: NO, the program went on: no'
        Change = @(, @('TerminateProcess(program, 11)', 'TerminateProcess(program, 12)')) }
    @{ Name = 'server-does-not-end-it'; File = 'faulttest.c'; Last = $stopped
        Line = 'the program did not end: nothing came in time, requested exit code 0xB, present exit code 0x103', 'it did not end later'
        Change = @(, @('if (!TerminateProcess(program, 11))', 'if (!program)')) }
    @{ Name = 'breakpoint-in-place'; File = 'fault.asm'; Last = $lines
        Line = (Get-Line 'illegal instruction' 2 @{ Knows = 'NO' }), (Get-Line 'illegal instruction' 3 @{ Knows = 'NO' }), (Get-Line 'bad memory access' 3)
        Change = @(, @("    ud2`n", "    int     3`n    nop`n")) }
    @{ Name = 'stack-not-broken'; File = 'fault.asm'; Last = $stopped
        Line = 'a handler in the program: the server is ASKED'
        Change = @(, @("    mov     rsp, 1000h                  ; nothing is there`n", '')) }
    @{ Name = 'other-broken-stack'; File = 'fault.asm'; Last = $lines
        Line = (Get-Line 'the server is the debugger' 3 @{ Stop = 'without'; At = 'WRONG rsp' })
        Change = @(, @('rsp, 1000h ', 'rsp, 2000h ')) }
    @{ Name = 'other-register-at-fault'; File = 'fault.asm'; Last = $lines
        Line = (Get-Line 'division by zero' 3 @{ At = 'WRONG r9'; Then = 'WRONG r9' })
        Change = @(, @("start_of fail_divide`n", "start_of fail_divide`n    inc     r9`n")) }
    @{ Name = 'other-vector-at-fault'; File = 'fault.asm'; Last = $lines
        Line = (Get-Line 'division by zero' 3 @{ At = 'WRONG xmm7'; Then = 'WRONG xmm7' })
        Change = @(, @("start_of fail_divide`n", "start_of fail_divide`n    paddb   xmm7, xmm7`n")) }
    # The next two are right again when the program goes on. An earlier form of the test accepted the first.
    @{ Name = 'other-stack-at-fault'; File = 'fault.asm'; Last = $lines
        Line = (Get-Line 'illegal instruction' 3 @{ At = 'WRONG rsp' })
        Change = @("    xor     ecx, ecx`ninstruction_at::", "    xor     ecx, ecx`n    lea     rsp, [rsp - 10h]`ninstruction_at::"), @("instruction_after::`n", "instruction_after::`n    lea     rsp, [rsp + 10h]`n") }
    @{ Name = 'other-rcx-at-fault'; File = 'fault.asm'; Last = $lines
        Line = (Get-Line 'illegal instruction' 3 @{ At = 'WRONG rcx' })
        Change = @(, @("    xor     ecx, ecx`ninstruction_at::", "    mov     ecx, 1`ninstruction_at::")) }
    @{ Name = 'late-end'; File = 'program.c'; Last = $stopped; Line = 'it has 1 thread(s)', 'it ended later'
        Change = @('        if (request.kind == END)', "        if (request.kind == END) { LARGE_INTEGER time = { .QuadPart = -70000000 }; NtDelayExecution(FALSE, &time); }`n        if (request.kind == END)"),
            @('void destroy_volatile(void);', "void destroy_volatile(void);`nNTSYSAPI NTSTATUS NTAPI NtDelayExecution(BOOLEAN alertable, LARGE_INTEGER *time);") }
    @{ Name = 'other-exit-code'; File = 'program.c'; Last = $lines
        Line = 'exit code of the program: WRONG'
        Change = @(, @('NtTerminateProcess(THIS_PROCESS, request.exit_code);', 'NtTerminateProcess(THIS_PROCESS, request.exit_code ^ 0x200);')) }
    @{ Name = 'other-subsystem'; File = 'Invoke-FaultTest.ps1'; Last = $lines
        Line = '0 processes with subsystem 7 created, 0 left besides the test'
        Change = @(, @('/SUBSYSTEM:POSIX', '/SUBSYSTEM:NATIVE,6.0')) }
    @{ Name = 'missing-line'; File = 'expected.txt'; Last = $lines
        Line = 'exit code of the program: right'
        Change = @(, @("exit code of the program: right`n", '')) }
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
    $output = @(& "$using:work\$($_.Name)\Invoke-FaultTest.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $output | Set-Content -LiteralPath "$using:work\$($_.Name).txt"
    $missing = @($_.Line | Where-Object { $output -cnotcontains $_ })
    $faults = @($output -cmatch ', changed since the fault')
    $unfit = @(if ($_.ContainsKey('Fits')) { $faults -cnotmatch $_.Fits })
    $right = $code -eq [int]($_.Last -ne 'PASSED') -and $output[-1] -ceq $_.Last -and $missing.Count -eq 0 -and
        (-not $_.ContainsKey('Fits') -or $faults.Count -ge 4 -and $(if ($_.ContainsKey('Except')) { $unfit.Count -eq 1 -and $unfit[0] -cmatch $_.Except } else { $unfit.Count -eq 0 }))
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
