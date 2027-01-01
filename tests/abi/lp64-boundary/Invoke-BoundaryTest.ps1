<#
.SYNOPSIS
  Builds an application side with Clang, where long has 8 bytes, and a backend side with MSVC, and lets them exchange data.
.DESCRIPTION
  Builds both sides without and with optimization. In each, the application is once linked into the test and once in a DLL of
  its own. The lines of all four runs have to match expected.txt. The variadic calls are a diagnostic: their lines are shown,
  and do not count. Changes no setting of Windows. Everything is written to -WorkDirectory, which must not exist yet and stays
  afterwards. Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Invoke-BoundaryTest.ps1 -WorkDirectory $env:TEMP\pif-lp64
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $WorkDirectory
)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$studio = & $vswhere -latest -property installationPath
$vcvars = Join-Path $studio 'VC\Auxiliary\Build\vcvarsall.bat'
$llvm = Join-Path $studio 'VC\Tools\Llvm\x64\bin'
if (-not (Test-Path -LiteralPath "$llvm\clang.exe")) { "FAILED: no $llvm\clang.exe"; exit 1 }
$clang = '--target=x86_64-pc-windows-cygnus -ffreestanding -fasynchronous-unwind-tables -std=c17 -Wall -Wextra -Werror -g -gcodeview'

# Each level: the options of Clang, then those of MSVC.
$levels = [ordered] @{ O0 = '-O0', '/Od'; O2 = '-O2', '/O2' }
$build = foreach ($level in $levels.Keys) {
    $for_clang, $for_msvc = $levels[$level]
    @"
mkdir "%~dp0$level" && cd /d "%~dp0$level" || exit 1
"$llvm\clang.exe" $clang $for_clang -c "$PSScriptRoot\application.c" -o application.obj || exit 1
"$llvm\clang.exe" $clang $for_clang -DCALLS=application_calls -c "$PSScriptRoot\both.c" -o application_calls.obj || exit 1
"$llvm\clang.exe" $clang $for_clang -c "$PSScriptRoot\library.c" -o library.obj || exit 1
"$llvm\llvm-objdump.exe" -dr --no-show-raw-insn application.obj application_calls.obj > application.listing || exit 1
ml64 /nologo /c "$PSScriptRoot\probe.asm" "$PSScriptRoot\registers.asm" || exit 1
link /nologo /DLL /NOENTRY /NODEFAULTLIB /DEBUG /EXPORT:application_open /OUT:application.dll application.obj application_calls.obj library.obj probe.obj || exit 1
cl /nologo /std:c17 /W4 /WX $for_msvc /Zi /DCALLS=backend_calls /c "$PSScriptRoot\both.c" /Fobackend_calls.obj || exit 1
cl /nologo /std:c17 /W4 /WX $for_msvc /Zi /c "$PSScriptRoot\boundarytest.c" || exit 1
link /nologo /DEBUG boundarytest.obj backend_calls.obj application.obj application_calls.obj probe.obj registers.obj bcrypt.lib dbghelp.lib || exit 1
"@
}
Set-Content -LiteralPath "$work\build.cmd" -Encoding Ascii -Value @"
@echo off
if not "%VSCMD_ARG_TGT_ARCH%"=="x64" call "$vcvars" x64 >nul 2>nul || exit 1
"$llvm\clang.exe" --version
$($build -join "`n")
"@
& "$work\build.cmd" 2>&1 | Tee-Object -FilePath "$work\build.log"
if ($LASTEXITCODE -ne 0) { 'FAILED: build'; exit 1 }

# Runs the test program and returns its exit code. The lines are in the file. Start-Process does the same, but needs more
# than a second for each start.
function Invoke-Program([string] $Folder, [string] $Arguments, [string] $Output) {
    $start = New-Object System.Diagnostics.ProcessStartInfo "$Folder\boundarytest.exe", $Arguments
    $start.WorkingDirectory = $Folder
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $process = [System.Diagnostics.Process]::Start($start)
    $lines = $process.StandardOutput.ReadToEndAsync()
    $ended = $process.WaitForExit(60000)
    if (-not $ended) { $process.Kill() }
    $process.WaitForExit()
    [System.IO.File]::WriteAllText($Output, $lines.Result)
    if ($ended) { '0x{0:X}' -f $process.ExitCode } else { 'none after 60 seconds' }
}

$failures = 0
foreach ($level in $levels.Keys) {
    $folder = "$work\$level"
    # Two cases mean something only if the compiler has really built what they need, in the function that the case calls.
    $functions = @{}
    foreach ($part in (Get-Content -LiteralPath "$folder\application.listing" -Raw) -split '(?m)^(?=[0-9a-f]+ <)') {
        if ($part -match '^[0-9a-f]+ <(\w+)>:') { $functions[$Matches[1]] = $part }
    }
    $kept = @([regex]::Matches([string]$functions['hold'], 'push\w*\s+%(rbp|rbx|rsi|rdi|r12|r13|r14|r15)|movap\w\s+%(xmm(?:[6-9]|1[0-5])),') |
        ForEach-Object { $_.Groups[1].Value + $_.Groups[2].Value } | Select-Object -Unique)
    if ($level -eq 'O2' -and $kept.Count -ne 18) { "FAILED: ${level}: hold in the application saves only $($kept.Count) of the 18 registers"; $failures++ }
    if ([string]$functions['large_frame'] -cnotmatch '___chkstk_ms') { "FAILED: ${level}: the application has no large frame"; $failures++ }
    # Windows can use the memory below the stack pointer at any time, so a function must not keep anything there.
    $below = @(Get-Content -LiteralPath "$folder\application.listing" | Where-Object { $_ -cmatch '-0x[0-9a-f]+\(%rsp' })
    if ($below) { $below; "FAILED: ${level}: the application uses memory below the stack pointer"; $failures++ }
    foreach ($module in 'boundarytest.exe', 'application.dll') {
        $arguments = if ($module -eq 'application.dll') { 'application.dll' } else { '' }
        $code = Invoke-Program $folder $arguments "$folder\$module.txt"
        $result = @(Get-Content -LiteralPath "$folder\$module.txt")
        $expected = @(Get-Content -LiteralPath "$PSScriptRoot\expected.txt") -creplace '\{module\}', $module
        ''
        "--- $level, the application in $module"
        if ($code -ne '0x0' -or ($result -join "`n") -cne ($expected -join "`n")) {
            $result
            "FAILED: $level, ${module}: exit code $code, or the lines differ from expected.txt"
            $failures++
        } elseif ($level -eq 'O0' -and $module -eq 'boundarytest.exe') { $result } else { 'the same lines' }

        $code = Invoke-Program $folder "-variadic $arguments" "$folder\$module.variadic.txt"
        "diagnostic, does not count: exit code $code"
        Get-Content -LiteralPath "$folder\$module.variadic.txt"
    }
}
''
if ($failures) { "FAILED: $failures"; exit 1 }
'PASSED'
exit 0
