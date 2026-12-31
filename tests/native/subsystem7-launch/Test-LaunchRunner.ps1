<#
.SYNOPSIS
  Checks Invoke-LaunchTest.ps1: it has to pass as it is, and to reject broken copies of the test for the right reason.
.DESCRIPTION
  Each copy gets one change. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-LaunchRunner.ps1 -WorkDirectory $env:TEMP\pif-subsystem7-runner
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
# A link command that runs after the right one and replaces its program.
$place = 'link $link child.obj /SUBSYSTEM:POSIX /OUT:posix-default.exe'
$headers = 'FAILED: the headers differ from expected-headers.txt'
$lines = 'FAILED: exit code 0, or the lines differ from expected.txt'
$loop = "    while (header->OptionalHeader.Subsystem == 7) YieldProcessor();`n"
$cases = @(
    @{ Name = 'unchanged'; Last = 'PASSED'; Line = 'done' }
    @{ Name = 'wrong-version'; File = 'Invoke-LaunchTest.ps1'; Old = $place; Last = $headers
        New = "link `$link cookie.obj /SUBSYSTEM:POSIX,6.2 /OUT:posix-6.3-cookie.exe || exit /b 1`n$place"
        Line = 'posix-6.3-cookie: subsystem 7, version 6.2, cookie set' }
    @{ Name = 'wrong-subsystem'; File = 'Invoke-LaunchTest.ps1'; Old = $place; Last = $headers
        New = "link `$link cookie.obj /SUBSYSTEM:NATIVE,6.3 /OUT:posix-6.3-cookie.exe || exit /b 1`n$place"
        Line = 'posix-6.3-cookie: subsystem 1, version 6.3, cookie set' }
    @{ Name = 'no-cookie'; File = 'Invoke-LaunchTest.ps1'; Old = $place; Last = $headers
        New = "link `$link child.obj /SUBSYSTEM:POSIX,6.2 /OUT:posix-6.2-cookie.exe || exit /b 1`n$place"
        Line = 'posix-6.2-cookie: subsystem 7, version 6.2, cookie none' }
    @{ Name = 'wrong-cookie'; File = 'child.c'; Old = '0x00002B992DDFA232'; New = '0x00002B992DDFA231'; Last = $headers
        Line = 'posix-6.2-cookie: subsystem 7, version 6.2, cookie wrong' }
    @{ Name = 'wrong-mark'; File = 'child.c'; Old = '#define MARK 0x50'; New = '#define MARK 0x51'
        Last = $lines; Line = 'posix, native call: 1 created, subsystem 7, exit code 0x510700' }
    @{ Name = 'missing-line'; File = 'expected.txt'; Old = "posix, CreateProcess: 1 created, error 129`n"; New = ''; Last = $lines
        Line = 'posix, CreateProcess: 1 created, error 129' }
    @{ Name = 'no-end'; File = 'child.c'; Old = '    code |= is_loaded'; New = "$loop    code |= is_loaded"; Last = $lines
        Line = 'posix, native call: 1 created, subsystem 7, no end after 5000 ms' }
)
foreach ($case in $cases) {
    $folder = New-Item -ItemType Directory -Path "$work\$($case.Name)"
    Get-ChildItem -LiteralPath $PSScriptRoot -File | Copy-Item -Destination $folder
    if ($case.Contains('File')) {
        $path = "$folder\$($case.File)"
        $text = [IO.File]::ReadAllText($path).Replace("`r`n", "`n")
        if ($text.Split($case.Old).Count -ne 2) { throw "$($case.Name): the text to change is not there exactly once" }
        [IO.File]::WriteAllText($path, $text.Replace($case.Old, $case.New))
    }
}

$bad = @($cases | ForEach-Object -ThrottleLimit 2 -Parallel {
    $output = @(& "$using:work\$($_.Name)\Invoke-LaunchTest.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $output | Set-Content -LiteralPath "$using:work\$($_.Name).txt"
    $right = $code -eq [int]($_.Last -ne 'PASSED') -and $output[-1] -ceq $_.Last -and $output -ccontains $_.Line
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
