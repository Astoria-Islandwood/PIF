<#
.SYNOPSIS
  Checks Invoke-InterruptTest.ps1: it has to pass as it is, and to reject broken copies of the test for the right reason.
.DESCRIPTION
  Each copy has one defect. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-InterruptRunner.ps1 -WorkDirectory $env:TEMP\pif-interrupt-runner
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$lines = 'FAILED: exit code 0, or the lines differ from expected.txt'
$stopped = 'FAILED: exit code 1, or the lines differ from expected.txt'
# For the copies that are only wrong when the handler runs at a later wait. "late" is 1 from the wait that was not interrupted to the end of the next one.
$late = @('static volatile ULONG handled;', "static volatile ULONG handled;`nstatic ULONG late;"),
    @("        write_report(&report, 10);`n", "        write_report(&report, 10);`n        late = !request.alertable && handled == 0;`n")
# Line: all of these lines have to be there. Change: pairs of the text to replace, which has to be there exactly once, and the new text.
$cases = @(
    @{ Name = 'unchanged'; File = ''; Change = @(); Last = 'PASSED'; Line = 'done' }
    @{ Name = 'other-thread'; File = 'program.c'; Last = $lines
        Line = 'the handler ran once on the waiting thread, with the right number: NO', '0 of 50 more right, 50 with the same result of the wait'
        Change = @(, @("    report.thread = NtCurrentTeb();`n    report.helper_thread = helper_thread;",
            "    report.thread = helper_teb;`n    report.helper_thread = helper_thread;")) }
    @{ Name = 'other-number'; File = 'program.c'; Last = $lines
        Line = 'the handler ran once on the waiting thread, with the right number: NO', '0 of 50 more right, 50 with the same result of the wait'
        Change = @(, @('report.number = number;', 'report.number = number ^ 1;')) }
    @{ Name = 'no-alert'; File = 'program.c'; Last = $stopped
        Line = 'report of the handler failed: error 258, exit code of the program 0x103'
        Change = @(, @('NtAlertThread(thread) < 0', 'thread == NULL')) }
    # The registers xmm6 to xmm15 belong to the part that is left out.
    @{ Name = 'registers-not-restored'; File = 'program.c'; Last = $lines
        Line = 'registers after the wait: OTHER', '0 of 50 more right, 50 with the same result of the wait'
        Change = @(, @('saved.ContextFlags = CONTEXT_FULL;', 'saved.ContextFlags = CONTEXT_CONTROL | CONTEXT_INTEGER;')) }
    @{ Name = 'always-alertable'; File = 'program.c'; Last = $lines; Line = 'handler during the wait: YES, the thread still waits: NO'
        Change = @(, @('wait_with_registers(event, request.alertable,', 'wait_with_registers(event, TRUE,')) }
    @{ Name = 'result-repaired'; File = 'program.c'; Last = $lines; Line = 'the wait returned 0x101', 'the registers that were saved before the alert already hold this value: NO'
        Change = @(, @('    changed = saved;', "    changed = saved;`n    saved.Rax = 0x101;")) }
    @{ Name = 'late-other-number'; File = 'program.c'; Last = $lines
        Line = 'next wait: ended at once, returned 0xC0, handler: WRONG, registers: same'
        Change = $late + , @('report.number = number;', 'report.number = number ^ late;') }
    @{ Name = 'late-other-count'; File = 'program.c'; Last = $lines
        Line = 'next wait: ended at once, returned 0xC0, handler: WRONG, registers: same'
        Change = $late + , @('report.handled = handled;', 'report.handled = handled + late;') }
    @{ Name = 'late-other-register'; File = 'program.c'; Last = $lines
        Line = 'next wait: ended at once, returned 0xC0, handler: right, registers: OTHER'
        Change = $late + , @('report.handled = handled;', 'report.handled = handled; report.found.general[0] ^= late;') }
    @{ Name = 'handler-not-reported'; File = 'program.c'; Last = $lines
        Line = 'handler before the program goes on: WRONG, the wait returned 0x0, the event was taken: yes, registers: same'
        Change = @(, @('report.handled = handled;', 'report.handled = handled + (!request.alertable && handled == 0);')) }
    @{ Name = 'other-exit-code'; File = 'program.c'; Last = $lines; Line = 'exit code of the program: WRONG, a report that nobody read: none'
        Change = @(, @('NtTerminateProcess(THIS_PROCESS, request.exit_code);', 'NtTerminateProcess(THIS_PROCESS, request.exit_code ^ 0x200);')) }
    @{ Name = 'other-subsystem'; File = 'Invoke-InterruptTest.ps1'; Last = $lines
        Line = 'program: Windows says subsystem 1. The program says subsystem 1, version 6.0, and has a second thread: yes'
        Change = @(, @('/SUBSYSTEM:POSIX', '/SUBSYSTEM:NATIVE,6.0')) }
    @{ Name = 'missing-line'; File = 'expected.txt'; Last = $lines; Line = 'exit code of the program: right, a report that nobody read: none'
        Change = @(, @("exit code of the program: right, a report that nobody read: none`n", '')) }
)
foreach ($case in $cases) {
    $folder = New-Item -ItemType Directory -Path "$work\$($case.Name)"
    Get-ChildItem -LiteralPath $PSScriptRoot -File | Copy-Item -Destination $folder
    foreach ($pair in $case.Change) {
        $path = "$folder\$($case.File)"
        $text = [IO.File]::ReadAllText($path).Replace("`r`n", "`n")
        if ($text.Split([string]$pair[0]).Count -ne 2) { throw "$($case.Name): the text to change is not there exactly once" }
        [IO.File]::WriteAllText($path, $text.Replace($pair[0], $pair[1]))
    }
}

$bad = @($cases | ForEach-Object -ThrottleLimit 2 -Parallel {
    $output = @(& "$using:work\$($_.Name)\Invoke-InterruptTest.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $output | Set-Content -LiteralPath "$using:work\$($_.Name).txt"
    $missing = @($_.Line | Where-Object { $output -cnotcontains $_ })
    $right = $code -eq [int]($_.Last -ne 'PASSED') -and $output[-1] -ceq $_.Last -and $missing.Count -eq 0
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
