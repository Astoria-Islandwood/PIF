<#
.SYNOPSIS
  Checks Invoke-HandoffTest.ps1: it has to pass as it is, and to reject broken copies of the test for the right reason.
.DESCRIPTION
  Each copy has one defect. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-HandoffRunner.ps1 -WorkDirectory $env:TEMP\pif-handoff-runner
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$lines = 'FAILED: exit code 0, or the lines differ from expected.txt'
$says = 'posix.exe: Windows says subsystem 7. The program says subsystem 7, version 19.90'
$ends = 'same process, same message, output'
# Line: all of these lines have to be there. Change: pairs of the text to replace, which has to be there exactly once, and the new text.
$cases = @(
    @{ Name = 'unchanged'; File = ''; Change = @(); Last = 'PASSED'; Line = 'done' }
    @{ Name = 'other-message'; File = 'child.c'; Last = $lines; Line = "$says, same process, OTHER message, output closed"
        Change = @(, @('    if (NtWriteFile(', "    reply.message[length - 1] ^= 1;`n    if (NtWriteFile(")) }
    @{ Name = 'other-exit-code'; File = 'child.c'; Last = $lines; Line = '20 rounds with new messages of 1 to 951 bytes: 0 right'
        Change = @(, @('NtTerminateProcess(THIS_PROCESS, reply.message[0]);', 'NtTerminateProcess(THIS_PROCESS, reply.message[0] ^ 0x80);')) }
    @{ Name = 'other-process'; File = 'handoff.c'; Last = $lines; Line = "$says, OTHER process, same message, output closed"
        Change = @(, @('        CloseHandle(created.thread);', "        answer->reply.process_id = GetCurrentProcessId();`n        CloseHandle(created.thread);")) }
    @{ Name = 'other-subsystem'; File = 'Invoke-HandoffTest.ps1'; Last = $lines
        Line = 'posix.exe: Windows says subsystem 1. The program says subsystem 1, version 6.0, same process, same message, output closed'
        Change = @(, @('/SUBSYSTEM:POSIX', '/SUBSYSTEM:NATIVE,6.0')) }
    @{ Name = 'handle-left-open'; File = 'handoff.c'; Last = $lines; Line = 'server: as many handles as before the first launch after 0 of 27 launches, 26 more at the end'
        Change = @(, @("        CloseHandle(created.thread);`n", '')) }
    @{ Name = 'first-handle-left-open'; File = 'handoff.c'; Last = $lines
        Line = 'server: as many handles as before the first launch after 0 of 27 launches, 1 more at the end'
        Change = @(, @("        CloseHandle(created.thread);`n", "        static BOOL later;`n        if (later)`n            CloseHandle(created.thread);`n        later = TRUE;`n")) }
    @{ Name = 'end-not-checked'; File = 'handoff.c'; Last = $lines
        Line = "$says, $ends NOT CHECKED", '20 rounds with new messages of 1 to 951 bytes: 0 right'
        Change = @(, @('            answer->length += bytes;', "            answer->length += bytes;`n            return OUTPUT_NOT_CHECKED;")) }
    @{ Name = 'end-assumed'; File = 'handoff.c'; Last = $lines; Line = '20 rounds with new messages of 1 to 951 bytes: 20 right', 'done'
        Without = "$says, $ends still open"
        Change = @(, @('            answer->length += bytes;', "            answer->length += bytes;`n            return OUTPUT_CLOSED;")) }
    @{ Name = 'output-unreadable'; File = 'handoff.c'; Last = $lines
        Line = 'silent.exe: Windows says subsystem 7, ended by itself, exit code 99, 0 bytes from the program, output unreadable'
        Change = @(, @('if (!PeekNamedPipe(from_output,', 'if (!PeekNamedPipe(NULL,')) }
    @{ Name = 'input-left-open'; File = 'handoff.c'; Last = $lines
        Line = 'posix.exe: Windows says subsystem 7, stopped by the server, exit code 1000, 0 bytes from the program, output closed'
        Change = @(@("    CloseHandle(to_input);`n", ''), @('PROGRAM_LIMIT_MS 3000', 'PROGRAM_LIMIT_MS 300')) }
    @{ Name = 'output-left-open'; File = 'handoff.c'; Last = $lines
        Line = "$says, $ends still open", '20 rounds with new messages of 1 to 951 bytes: 0 right'
        Change = @(@("    CloseHandle(output);`n", ''), @('OUTPUT_LIMIT_MS 1000', 'OUTPUT_LIMIT_MS 50')) }
    @{ Name = 'missing-line'; File = 'expected.txt'; Last = $lines; Line = 'server: ended with 0'
        Change = @(, @("server: ended with 0`n", '')) }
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
    $output = @(& "$using:work\$($_.Name)\Invoke-HandoffTest.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $output | Set-Content -LiteralPath "$using:work\$($_.Name).txt"
    $missing = @($_.Line | Where-Object { $output -cnotcontains $_ })
    $right = $code -eq [int]($_.Last -ne 'PASSED') -and $output[-1] -ceq $_.Last -and $missing.Count -eq 0 -and
        -not ($_['Without'] -and $output -ccontains $_['Without'])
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
