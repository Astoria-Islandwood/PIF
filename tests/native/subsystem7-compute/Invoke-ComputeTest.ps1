<#
.SYNOPSIS
  Builds the test programs with MSVC for x64, interrupts a computing thread and checks the result.
.DESCRIPTION
  The lines of computetest.exe have to match expected.txt. Changes no setting of Windows. Everything is written to
  -WorkDirectory, which must not exist yet and stays afterwards. Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Invoke-ComputeTest.ps1 -WorkDirectory $env:TEMP\pif-compute
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $WorkDirectory
)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vcvars = Join-Path (& $vswhere -latest -property installationPath) 'VC\Auxiliary\Build\vcvarsall.bat'

Set-Content -LiteralPath "$work\build.cmd" -Encoding Ascii -Value @"
@echo off
call "$vcvars" x64 >nul 2>nul || exit /b 1
cd /d "%~dp0" || exit /b 1
cl /nologo /W4 /WX /wd4702 /O1 /GS- /c "$PSScriptRoot\program.c" || exit /b 1
ml64 /nologo /c "$PSScriptRoot\compute.asm" || exit /b 1
link /nologo /NODEFAULTLIB /ENTRY:entry /SUBSYSTEM:POSIX program.obj compute.obj ntdll.lib /OUT:program.exe || exit /b 1
cl /nologo /W4 /WX /O1 "$PSScriptRoot\computetest.c" ntdll.lib bcrypt.lib || exit /b 1
"@
& "$work\build.cmd" 2>&1 | Tee-Object -FilePath "$work\build.log"
if ($LASTEXITCODE -ne 0) { 'FAILED: build'; exit 1 }

$process = Start-Process -FilePath "$work\computetest.exe" -NoNewWindow -PassThru -RedirectStandardOutput "$work\result.txt" `
    -RedirectStandardError "$work\counts.txt"
$null = $process.Handle
if (-not $process.WaitForExit(60000)) { $process.Kill(); 'FAILED: no end after 60 seconds'; exit 1 }
$process.WaitForExit()

$result = @(Get-Content -LiteralPath "$work\result.txt")
$result
$expected = @(Get-Content -LiteralPath "$PSScriptRoot\expected.txt")
if ($process.ExitCode -ne 0 -or ($result -join "`n") -cne ($expected -join "`n")) {
    "FAILED: exit code $($process.ExitCode), or the lines differ from expected.txt"
    exit 1
}
'PASSED'
exit 0
