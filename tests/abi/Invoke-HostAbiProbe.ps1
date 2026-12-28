<#
.SYNOPSIS
  Builds and runs the ABI probe with MSVC on Windows and compares it with expected/.
.DESCRIPTION
  Uses the Visual Studio toolsets named by -Toolsets, for x64 and x86. It also asks Clang's front
  end, through clang-tidy, for the data model of three Windows targets and one
  conventional UNIX target. That step generates no code.
  Everything is written to -WorkDirectory, which must not exist yet.
.EXAMPLE
  .\Invoke-HostAbiProbe.ps1 -WorkDirectory $env:TEMP\pif-abi
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $WorkDirectory,
    [string[]] $Toolsets = @('14.51')
)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$studio = & $vswhere -latest -property installationPath
$vcvars = Join-Path $studio 'VC\Auxiliary\Build\vcvarsall.bat'
$work = (New-Item -ItemType Directory $WorkDirectory).FullName
$failures = 0

$jobs = foreach ($toolset in $Toolsets) {
    foreach ($machine in 'x64', 'x86') {
        $name = "msvc-$toolset-$machine"
        $script = Join-Path $work "$name.cmd"
        @"
@echo off
call "$vcvars" $machine -vcvars_ver=$toolset >nul 2>nul || exit /b 1
mkdir "$work\$name" && cd /d "$work\$name" || exit /b 1
cl /nologo /W3 /TC "$PSScriptRoot\abi_probe.c" /Fe:abi_probe.exe || exit /b 1
.\abi_probe.exe > records.txt || exit /b 1
dumpbin /nologo /headers abi_probe.exe | findstr /c:"machine (" /c:"subsystem (" > image.txt
cl /nologo /W3 /TC /O2 /GS- /c "$PSScriptRoot\abi_calls.c" || exit /b 1
dumpbin /nologo /disasm abi_calls.obj > calls.txt
"@ | Set-Content -LiteralPath $script -Encoding Ascii
        $process = Start-Process cmd.exe "/d /c `"$script`"" -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput "$work\$name.log" -RedirectStandardError "$work\$name.err"
        $null = $process.Handle      # keeps ExitCode available
        [pscustomobject]@{ Name = $name; Machine = $machine; Process = $process }
    }
}
foreach ($job in $jobs) {
    $job.Process.WaitForExit()
    if ($job.Process.ExitCode -ne 0) {
        "FAIL $($job.Name): build or run failed"; Get-Content "$work\$($job.Name).log"; $failures++; continue
    }
    $actual = @(Get-Content "$work\$($job.Name)\records.txt" | Where-Object { $_ -notlike 'macro._MSC_VER=*' })
    $wanted = Join-Path $PSScriptRoot "expected\windows-msvc-$($job.Machine).txt"
    if (-not (Test-Path $wanted)) { "FAIL $($job.Name): no $wanted"; $failures++; continue }
    $difference = Compare-Object @(Get-Content $wanted) $actual -SyncWindow 0
    if ($difference) { "FAIL $($job.Name): records differ"; $difference | Out-String; $failures++ }
    else { "pass $($job.Name): $($actual.Count) records" }
}

# --- Clang front end only: each wrong guess is a compile error, so the errors name the properties.
$tidy = Join-Path $studio 'VC\Tools\Llvm\x64\bin\clang-tidy.exe'
if (Test-Path $tidy) {
    $source = Join-Path $work 'clang_model.c'
    @'
#define REPORT_IF(name, condition) int name[(condition) ? -1 : 1]
REPORT_IF(long_is_8, sizeof(long) == 8);
REPORT_IF(long_is_4, sizeof(long) == 4);
REPORT_IF(pointer_is_8, sizeof(void *) == 8);
REPORT_IF(wchar_is_2, sizeof(__WCHAR_TYPE__) == 2);
REPORT_IF(wchar_is_4, sizeof(__WCHAR_TYPE__) == 4);
REPORT_IF(long_double_is_8, sizeof(long double) == 8);
REPORT_IF(long_double_is_16, sizeof(long double) == 16);
REPORT_IF(va_list_is_8, sizeof(__builtin_va_list) == 8);
REPORT_IF(va_list_is_24, sizeof(__builtin_va_list) == 24);
REPORT_IF(uses_microsoft_calls, __builtin_types_compatible_p(void (*)(void), void (__attribute__((ms_abi)) *)(void)));
#ifdef _WIN32
REPORT_IF(defines_WIN32, 1);
#endif
#ifdef __LP64__
REPORT_IF(defines_LP64, 1);
#endif
'@ | Set-Content -LiteralPath $source -Encoding Ascii
    foreach ($target in 'x86_64-pc-windows-msvc', 'x86_64-pc-windows-gnu', 'x86_64-pc-windows-cygnus',
                        'x86_64-unknown-freebsd') {
        $ErrorActionPreference = 'Continue'
        $text = & $tidy '--checks=-*,clang-diagnostic-*,misc-definitions-in-headers' $source '--' -target $target -std=c11 2>$null
        $ErrorActionPreference = 'Stop'
        $found = $text | Select-String "error: '(\w+)' declared" | ForEach-Object { $_.Matches[0].Groups[1].Value }
        "clang ${target}: $($found -join ', ')"
    }
}
"finished failures=$failures"
exit $failures
