<#
.SYNOPSIS
  Builds the test programs with MSVC for x64, checks their headers, starts them and checks the result.
.DESCRIPTION
  The headers are read from the finished files and have to match expected-headers.txt. The lines of launch.exe have to
  match expected.txt. Changes no setting of Windows. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Invoke-LaunchTest.ps1 -WorkDirectory $env:TEMP\pif-subsystem7
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $WorkDirectory
)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

# One line on what the header of an x64 program says. Offsets are those of the PE format and of
# IMAGE_LOAD_CONFIG_DIRECTORY64. "cookie set" means that the header names a cookie with the start value of MSVC.
function Get-HeaderLine([IO.FileInfo] $File) {
    $bytes = [IO.File]::ReadAllBytes($File.FullName)
    $pe = [BitConverter]::ToInt32($bytes, 60)
    $optional = $pe + 24
    if ([BitConverter]::ToUInt32($bytes, $pe) -ne 0x4550 -or [BitConverter]::ToUInt16($bytes, $pe + 4) -ne 0x8664 -or
        [BitConverter]::ToUInt16($bytes, $optional) -ne 0x20B) { return "$($File.BaseName): not an x64 program" }
    $sections = $optional + [BitConverter]::ToUInt16($bytes, $pe + 20)
    $count = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $toOffset = {
        param([long] $Address)
        for ($i = $sections; $i -lt $sections + 40 * $count; $i += 40) {
            $start = [BitConverter]::ToUInt32($bytes, $i + 12)
            if ($Address -ge $start -and $Address -lt $start + [BitConverter]::ToUInt32($bytes, $i + 16)) {
                return $Address - $start + [BitConverter]::ToUInt32($bytes, $i + 20)
            }
        }
        throw "$($File.Name): address outside the file"
    }
    $cookie = 'none'
    $entry = [BitConverter]::ToUInt32($bytes, $optional + 112 + 8 * 10)
    if ($entry) {
        $pointer = [BitConverter]::ToInt64($bytes, (& $toOffset $entry) + 88)
        $cookie = 'empty'
        if ($pointer) {
            $offset = & $toOffset ($pointer - [BitConverter]::ToInt64($bytes, $optional + 24))
            $cookie = if ([BitConverter]::ToInt64($bytes, $offset) -eq 0x2B992DDFA232) { 'set' } else { 'wrong' }
        }
    }
    '{0}: subsystem {1}, version {2}.{3}, cookie {4}' -f $File.BaseName, [BitConverter]::ToUInt16($bytes, $optional + 68),
        [BitConverter]::ToUInt16($bytes, $optional + 48), [BitConverter]::ToUInt16($bytes, $optional + 50), $cookie
}

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vcvars = Join-Path (& $vswhere -latest -property installationPath) 'VC\Auxiliary\Build\vcvarsall.bat'

$link = '/nologo /NODEFAULTLIB /ENTRY:entry ntdll.lib'
Set-Content -LiteralPath "$work\build.cmd" -Encoding Ascii -Value @"
@echo off
call "$vcvars" x64 >nul 2>nul || exit /b 1
cd /d "%~dp0" || exit /b 1
cl /nologo /W4 /WX /O1 /GS- /c "$PSScriptRoot\child.c" || exit /b 1
cl /nologo /W4 /WX /O1 /GS- /DCOOKIE=1 /Focookie.obj /c "$PSScriptRoot\child.c" || exit /b 1
cl /nologo /W4 /WX /O1 /GS- /DCOOKIE=0 /Foempty.obj /c "$PSScriptRoot\child.c" || exit /b 1
link $link child.obj /SUBSYSTEM:CONSOLE,6.0 /OUT:console.exe || exit /b 1
link $link child.obj /SUBSYSTEM:CONSOLE,10.0 /OUT:console-10.0.exe || exit /b 1
link $link child.obj /SUBSYSTEM:NATIVE,6.0 /OUT:native.exe || exit /b 1
link $link child.obj /SUBSYSTEM:POSIX,6.0 /OUT:posix.exe || exit /b 1
for %%v in (6.2 6.3) do (
    link $link child.obj /SUBSYSTEM:POSIX,%%v /OUT:posix-%%v.exe || exit /b 1
    link $link empty.obj /SUBSYSTEM:POSIX,%%v /OUT:posix-%%v-empty.exe || exit /b 1
    link $link cookie.obj /SUBSYSTEM:POSIX,%%v /OUT:posix-%%v-cookie.exe || exit /b 1
)
link $link child.obj /SUBSYSTEM:POSIX /OUT:posix-default.exe || exit /b 1
link $link cookie.obj /SUBSYSTEM:POSIX /OUT:posix-default-cookie.exe || exit /b 1
cl /nologo /W4 /WX /O1 "$PSScriptRoot\launch.c" ntdll.lib || exit /b 1
"@
& "$work\build.cmd" 2>&1 | Tee-Object -FilePath "$work\build.log"
if ($LASTEXITCODE -ne 0) { 'FAILED: build'; exit 1 }

# Every program that was built, so a missing or an extra one is found too.
$headers = @(Get-ChildItem -LiteralPath $work -Filter *.exe | Where-Object Name -ne 'launch.exe' | ForEach-Object { Get-HeaderLine $_ })
$headers
$expected = @(Get-Content -LiteralPath "$PSScriptRoot\expected-headers.txt")
if (Compare-Object $expected $headers -CaseSensitive) { 'FAILED: the headers differ from expected-headers.txt'; exit 1 }

$process = Start-Process -FilePath "$work\launch.exe" -NoNewWindow -PassThru -RedirectStandardOutput "$work\result.txt"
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
