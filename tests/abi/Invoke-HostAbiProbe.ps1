<#
.SYNOPSIS
  Builds and runs the ABI programs with MSVC on Windows and compares them with expected/.
.DESCRIPTION
  Uses the Visual Studio toolsets named by -Toolsets, for x64 and x86, without and with optimization.
  It also asks Clang's front end, through clang-tidy, for the data model of three Windows targets and
  one conventional UNIX target. That step generates no code.
  The last line counts failures, which include missing evidence, and steps skipped because a tool is
  not installed. Only "failures=0 skipped=0" is a complete pass.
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
$skipped = 0
function Write-Failure([string] $Text) { "FAIL $Text"; $script:failures++ }

$jobs = foreach ($toolset in $Toolsets) {
    foreach ($machine in 'x64', 'x86') {
        $name = "msvc-$toolset-$machine"
        $script = Join-Path $work "$name.cmd"
        @"
@echo off
call "$vcvars" $machine -vcvars_ver=$toolset >nul 2>nul || exit /b 1
mkdir "$work\$name" && cd /d "$work\$name" || exit /b 1
for %%o in (Od O2) do (
    cl /nologo /W3 /TC /%%o "$PSScriptRoot\abi_probe.c" "$PSScriptRoot\abi_receiver.c" /Fe:probe-%%o.exe || exit /b 1
    cl /nologo /W3 /TC /%%o "$PSScriptRoot\abi_library.c" /Fe:library-%%o.exe || exit /b 1
    for %%p in (probe library) do (
        .\%%p-%%o.exe > %%p-%%o.txt || exit /b 1
        dumpbin /nologo /headers %%p-%%o.exe > %%p-%%o.image
    )
)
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
        Write-Failure "$($job.Name): build or run failed"; Get-Content "$work\$($job.Name).log"; continue
    }
    $before = $failures
    $machineCode = @{ x64 = '8664'; x86 = '14C' }[$job.Machine]
    $directory = Join-Path $work $job.Name
    foreach ($program in 'probe-Od', 'probe-O2', 'library-Od', 'library-O2') {
        $image = (Get-Content "$directory\$program.image") -join "`n"
        if ($image -notmatch "(?m)^\s*$machineCode machine \(" -or $image -notmatch '(?m)^\s*3 subsystem \(') {
            Write-Failure "$($job.Name) ${program}: not a machine $machineCode, subsystem 3 image"
        }
        $actual = @(Get-Content "$directory\$program.txt" | Where-Object { $_ -notlike 'macro._MSC_VER=*' })
        $suffix = if ($program -like 'library-*') { '-library' } else { '' }
        $wanted = Join-Path $PSScriptRoot "expected\windows-msvc-$($job.Machine)$suffix.txt"
        if (-not (Test-Path $wanted)) { Write-Failure "$($job.Name) ${program}: no $wanted"; continue }
        $difference = Compare-Object @(Get-Content $wanted) $actual -SyncWindow 0 -CaseSensitive
        if ($difference) {
            Write-Failure "$($job.Name) ${program}: records differ"
            Compare-Object @(Get-Content $wanted) $actual | Out-String
        }
    }
    $listing = (Get-Content "$directory\calls.txt") -join "`n"
    foreach ($function in 'receive_fixed', 'call_fixed', 'call_variadic', 'return_eight', 'return_sixteen') {
        if ($listing -notmatch "(?m)^_?${function}:\s*\n.*[0-9A-F]{8}: ") {
            Write-Failure "$($job.Name): no listing of $function"
        }
    }
    Get-Content "$work\$($job.Name).err" | Select-Object -Unique
    if ($failures -eq $before) { "pass $($job.Name): four programs and the listing" }
}

# --- Clang front end only: each wrong guess is a compile error, so the errors name the properties.
$tidy = Join-Path $studio 'VC\Tools\Llvm\x64\bin\clang-tidy.exe'
if (-not (Test-Path $tidy)) {
    "SKIPPED clang: no $tidy"; $skipped++
} else {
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
    $properties = [ordered] @{
        'x86_64-pc-windows-msvc'   = 'long_is_4 pointer_is_8 wchar_is_2 long_double_is_8 va_list_is_8 uses_microsoft_calls defines_WIN32'
        'x86_64-pc-windows-gnu'    = 'long_is_4 pointer_is_8 wchar_is_2 long_double_is_16 va_list_is_8 uses_microsoft_calls defines_WIN32'
        'x86_64-pc-windows-cygnus' = 'long_is_8 pointer_is_8 wchar_is_2 long_double_is_16 va_list_is_24 uses_microsoft_calls defines_LP64'
        'x86_64-unknown-freebsd'   = 'long_is_8 pointer_is_8 wchar_is_4 long_double_is_16 va_list_is_24 defines_LP64'
    }
    foreach ($target in $properties.Keys) {
        $ErrorActionPreference = 'Continue'
        $text = & $tidy '--checks=-*,clang-diagnostic-*,misc-definitions-in-headers' $source '--' -target $target -std=c11 2>$null
        $ErrorActionPreference = 'Stop'
        $found = @($text | Select-String "error: '(\w+)' declared" | ForEach-Object { $_.Matches[0].Groups[1].Value }) -join ' '
        if ($found -ceq $properties[$target]) { "pass clang ${target}: $found" }
        else { Write-Failure "clang ${target}: found '$found', expected '$($properties[$target])'" }
    }
}
"finished failures=$failures skipped=$skipped"
exit $failures
