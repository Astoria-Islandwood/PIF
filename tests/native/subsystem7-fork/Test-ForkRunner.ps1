<#
.SYNOPSIS
  Checks Invoke-ForkTest.ps1: it has to pass as it is, and to reject broken copies of the test for the right reason.
.DESCRIPTION
  Each copy has one defect. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-ForkRunner.ps1 -WorkDirectory $env:TEMP\pif-fork-runner
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$lines = 'FAILED: exit code 0, or the lines differ from expected.txt'
$stopped = 'FAILED: exit code 1, or the lines differ from expected.txt'
$parentWaits = "    if (request->kind == FORK_AND_LEAVE)`n        NtTerminateProcess(THIS_PROCESS, 0);`n",
    "    if (request->kind == FORK_AND_LEAVE) {`n        NtClose(request->write_down);`n        NtWaitForSingleObject(created.process, FALSE, NULL);`n        NtTerminateProcess(THIS_PROCESS, 0);`n    }`n"
# Line: all of these lines have to be there. Change: pairs of the text to replace, which has to be there exactly once, and the new text.
$cases = @(
    @{ Name = 'unchanged'; File = ''; Change = @(); Last = 'PASSED'; Line = 'done' }
    @{ Name = 'shares-memory'; File = 'program.c'; Last = $lines
        Line = 'pages: the child finds the change of the parent, later has both changes; the parent has both changes'
        Change = @(, @('where[PAGES] = pages;', 'where[PAGES] = (volatile ULONGLONG *)shared + 1;')) }
    @{ Name = 'child-changes-nothing'; File = 'program.c'; Last = $lines
        Line = 'stack: the child finds the old value, later has the old value; the parent has the change of the parent'
        Change = @(, @('            *where[i] ^= CHILD_MARK;', '')) }
    @{ Name = 'pipe-not-inherited'; File = 'forktest.c'; Last = $stopped
        Line = 'report of the new process failed: error 109, exit code of the program 0x10B'
        Change = @(, @('request->read_down = copy_into(caller, pipe[0]);',
            'DuplicateHandle(GetCurrentProcess(), pipe[0], caller, &request->read_down, 0, FALSE, DUPLICATE_SAME_ACCESS | DUPLICATE_CLOSE_SOURCE);')) }
    # The child waits for 0.2 seconds. Else it can end before the test looks at it, and the result differs from run to run.
    @{ Name = 'not-suspended'; File = 'program.c'; Last = $lines; Line = 'Windows says: subsystem 7, suspended 0 time'
        Change = @(
            @('CLONE_SUSPENDED | CLONE_INHERIT_HANDLES', 'CLONE_INHERIT_HANDLES'),
            @("#define THIS_PROCESS", "NTSYSAPI NTSTATUS NTAPI NtDelayExecution(BOOLEAN alertable, PLARGE_INTEGER time);`n#define THIS_PROCESS"),
            @("        NtClose(request->write_down);`n", "        LARGE_INTEGER time = { .QuadPart = -2000000 };`n        NtDelayExecution(FALSE, &time);`n        NtClose(request->write_down);`n")) }
    @{ Name = 'other-message'; File = 'program.c'; Last = $lines; Line = 'message from parent to child: WRONG'
        Change = @(, @('report.kind = FROM_CHILD;', 'report.kind = FROM_CHILD; report.message ^= 1;')) }
    @{ Name = 'other-exit-code'; File = 'program.c'; Last = $lines; Line = 'exit code of the child: WRONG for the test, right for the parent'
        Change = @(, @('NtTerminateProcess(THIS_PROCESS, request->exit_code);', 'NtTerminateProcess(THIS_PROCESS, request->exit_code ^ 0x200);')) }
    @{ Name = 'handle-left-open'; File = 'program.c'; Last = $lines
        Line = 'handles of the program: 1 more than before', '0 of 19 right, with as many handles as before the first'
        Change = @(, @("    NtClose(created.thread);`n", '')) }
    # In both, the parent closes its pipe, so the child can go on, and then waits for the end of the child.
    @{ Name = 'parent-waits-for-child'; File = 'program.c'; Last = $stopped
        Line = 'end of a process failed: error 258, exit code of the program 0x103'
        Change = @(, $parentWaits) }
    @{ Name = 'child-ends-first'; File = 'program.c'; Last = $stopped; Line = 'the parent has ended, the child is NOT RUNNING'
        Change = @($parentWaits, @("            read_all(input, &report.message, sizeof report.message, 19);`n",
            "            NtTerminateProcess(THIS_PROCESS, request->exit_code);`n")) }
    @{ Name = 'orphan-other-number'; File = 'program.c'; Last = $lines; Line = 'the child returns a number that was sent after that: WRONG'
        Change = @(, @('report.kind = FROM_ORPHAN;', 'report.kind = FROM_ORPHAN; report.message ^= 1;')) }
    @{ Name = 'other-parent'; File = 'forktest.c'; Last = $lines; Line = 'the new process is another one, its parent is WRONG'
        Change = @(, @('parent = entry.th32ParentProcessID;', 'parent = entry.th32ProcessID;')) }
    @{ Name = 'other-subsystem'; File = 'Invoke-ForkTest.ps1'; Last = $lines; Line = 'Windows says: subsystem 1, suspended 1 time'
        Change = @(, @('/SUBSYSTEM:POSIX', '/SUBSYSTEM:NATIVE,6.0')) }
    @{ Name = 'missing-line'; File = 'expected.txt'; Last = $lines; Line = 'three generations: right'
        Change = @(, @("three generations: right`n", '')) }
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
    $output = @(& "$using:work\$($_.Name)\Invoke-ForkTest.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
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
