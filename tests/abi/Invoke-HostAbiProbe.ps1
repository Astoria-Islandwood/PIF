<#
.SYNOPSIS
  Builds and runs the ABI programs with MSVC on Windows and compares them with expected/.
.DESCRIPTION
  Uses the Visual Studio toolsets named by -Toolsets, for x64 and x86, without and with optimization.
  It also asks Clang's front end, through clang-tidy, for the data model of three Windows targets and
  one conventional UNIX target. That step generates no code.
  The last line counts failures, which include missing evidence, and steps skipped because a tool is
  not installed. Only "failures=0 skipped=0" is a complete pass.
  Everything is written to -WorkDirectory, which must not exist yet. With -CheckOnly nothing is built:
  the MSVC evidence that an earlier run left in -WorkDirectory is checked again. That is never a
  complete pass, so its last line starts with "checked" instead of "finished".
.EXAMPLE
  .\Invoke-HostAbiProbe.ps1 -WorkDirectory $env:TEMP\pif-abi
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $WorkDirectory,
    [string[]] $Toolsets = @('14.51'),
    [switch] $CheckOnly
)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

# Whether an instruction has all its operands. Enough for the instructions of abi_calls.c: one that is not named
# here needs two operands.
function Test-Instruction([string] $Mnemonic, [string] $Operands) {
    $wanted = switch -CaseSensitive -Regex ($Mnemonic) {
        '^(ret|nop|leave|cdq|cqo|cwde)$' { 0; break }
        '^(call|push|pop|neg|not|inc|dec|j[a-z]+|set[a-z]+)$' { 1; break }
        default { 2 }
    }
    $parts = @(if ($Operands) { $Operands.Split(',') })
    $bad = @($parts | Where-Object { $_ -notmatch '[\]@\w]$' -or $_.Split('[').Count -ne $_.Split(']').Count })
    $parts.Count -eq $wanted -and $bad.Count -eq 0
}

# Problems that make a listing of abi_calls.c unusable as evidence. Same rules as check_listing.awk: every byte
# of the five functions, an instruction for all bytes, the same instructions as the listing without bytes in
# $Text, all operands, and the two studied calls.
function Get-ListingProblem([string[]] $Symbols, [string[]] $Text, [string[]] $Listing, [string] $Prefix) {
    $wanted = 'receive_fixed', 'call_fixed', 'call_variadic', 'return_eight', 'return_sixteen' |
        ForEach-Object { "$Prefix$_" }
    $target = @{ "${Prefix}call_fixed" = "${Prefix}fixed"; "${Prefix}call_variadic" = "${Prefix}variadic" }
    $sectionLength = @{}; $size = @{}; $listed = @{}; $calls = @{}; $expected = @{}; $found = @{}; $instructions = @{}
    foreach ($line in $Symbols) {
        if ($line -cmatch '^[0-9A-F]+ ([0-9A-F]{8}) (SECT[0-9A-F]+) +(.*)$') {
            $section = $Matches[2]
            if ($Matches[1] -eq '00000000' -and $Matches[3] -cmatch '^notype \(\) +External +\| (\S+)$') {
                $size[$Matches[1]] = $sectionLength[$section]
                if ($wanted -cnotcontains $Matches[1]) { "$($Matches[1]): unexpected function in the object" }
            }
        } elseif ($line -cmatch '^ +Section length +([0-9A-F]+),') {
            $sectionLength[$section] = [Convert]::ToInt32($Matches[1], 16)
        }
    }
    foreach ($part in 'text', 'bytes') {
        $name = ''; $position = 0; $row = 0
        foreach ($line in @(if ($part -eq 'text') { $Text } else { $Listing }) + '') {
            $isLabel = $line -cmatch '^([^ ].*):$'
            if ($isLabel -or $line -notmatch '\S') {
                if ($name -and $part -eq 'bytes' -and $position -ne $size[$name]) {
                    "${name}: $position of $($size[$name]) bytes listed"
                }
                $name = ''
                if ($isLabel) {
                    $name = $Matches[1]; $position = 0; $row = 0
                    if ($wanted -cnotcontains $name) { "${name}: unexpected function in the listing" }
                    if ($listed["$part $name"]) { "${name}: listed twice" }
                    $listed["$part $name"] = $true
                }
                continue
            }
            if (-not $name) { continue }
            # $row is the number of bytes in the row above. An instruction goes on in the next row only if its
            # own row is full, with 6 bytes.
            $above = $row; $row = 0
            if ($part -eq 'bytes' -and $line -cmatch '^ +([0-9A-F]{2}(?: [0-9A-F]{2})*) *$') {
                $row = ($Matches[1].Length + 1) / 3
                if ($above -ne 6) { "${name}: bytes without an instruction: $line" }
                $position += $row
            } elseif ($line -cmatch '^ +([0-9A-F]+):((?: [0-9A-F]{2})*) +([a-z]\S*) *(.*)$' -and
                ($part -eq 'bytes') -eq ($Matches[2] -ne '')) {
                $address = [Convert]::ToInt64($Matches[1], 16); $row = $Matches[2].Length / 3
                $mnemonic = $Matches[3]; $operands = $Matches[4].Trim()
                if (-not (Test-Instruction $mnemonic $operands)) { "${name}: incomplete instruction: $line" }
                if ($part -eq 'text') {
                    $instructions["$name $address"] = "$mnemonic $operands"
                    $expected[$name] = 1 + $expected[$name]
                    continue
                }
                if ($address -ne $position) { "${name}: gap or overlap at byte $position" }
                $position = $address + $row
                if ($instructions["$name $address"] -cne "$mnemonic $operands") {
                    "${name}: differs from the listing without bytes: $line"
                }
                $found[$name] = 1 + $found[$name]
                if ($mnemonic -ceq 'call') {
                    $calls[$name] = 1 + $calls[$name]
                    if ($operands -cne $target[$name]) { "${name}: unexpected call: $line" }
                }
            } else { "${name}: unreadable line: $line" }
        }
    }
    foreach ($name in $wanted) {
        if (-not $size[$name]) { "${name}: no length in the symbol table" }
        if (-not $listed["text $name"]) { "${name}: not in the listing without bytes" }
        if (-not $listed["bytes $name"]) { "${name}: not listed" }
        if ($found[$name] -ne $expected[$name]) {
            "${name}: $(0 + $found[$name]) of $(0 + $expected[$name]) instructions listed"
        }
        if ($target[$name] -and $calls[$name] -ne 1) {
            "${name}: expected one call of $($target[$name]), found $(0 + $calls[$name])"
        }
    }
}

function Read-Evidence([string] $Path) { if (Test-Path -LiteralPath $Path) { Get-Content -LiteralPath $Path } }

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not $CheckOnly) {
    $studio = & $vswhere -latest -property installationPath
    $vcvars = Join-Path $studio 'VC\Auxiliary\Build\vcvarsall.bat'
}
$work = if ($CheckOnly) { (Get-Item $WorkDirectory).FullName } else { (New-Item -ItemType Directory $WorkDirectory).FullName }
$failures = 0
$skipped = 0
function Write-Failure([string] $Text) { "FAIL $Text"; $script:failures++ }

$jobs = foreach ($toolset in $Toolsets) {
    foreach ($machine in 'x64', 'x86') {
        $name = "msvc-$toolset-$machine"
        if ($CheckOnly) { [pscustomobject]@{ Name = $name; Machine = $machine; Toolset = $toolset; Process = $null }; continue }
        $script = Join-Path $work "$name.cmd"
        @"
@echo off
call "$vcvars" $machine -vcvars_ver=$toolset >nul 2>nul || exit /b 1
mkdir "$work\$name" && cd /d "$work\$name" || exit /b 1
where cl > compiler.txt || exit /b 1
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
dumpbin /nologo /disasm:nobytes abi_calls.obj > calls.nobytes
dumpbin /nologo /symbols abi_calls.obj > calls.symbols
"@ | Set-Content -LiteralPath $script -Encoding Ascii
        $process = Start-Process cmd.exe "/d /c `"$script`"" -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput "$work\$name.log" -RedirectStandardError "$work\$name.err"
        $null = $process.Handle      # keeps ExitCode available
        [pscustomobject]@{ Name = $name; Machine = $machine; Toolset = $toolset; Process = $process }
    }
}
foreach ($job in $jobs) {
    if ($job.Process) {
        $job.Process.WaitForExit()
        if ($job.Process.ExitCode -ne 0) {
            Write-Failure "$($job.Name): build or run failed"; Get-Content "$work\$($job.Name).log"; continue
        }
    }
    $before = $failures
    $machineCode = @{ x64 = '8664'; x86 = '14C' }[$job.Machine]
    $directory = Join-Path $work $job.Name
    # _MSC_VER is the first two parts of the compiler's version, so it differs between toolsets and is not in
    # expected/. The compiler is the first cl.exe in the build's search path.
    $compiler = Read-Evidence "$directory\compiler.txt" | Select-Object -First 1
    $version = ''
    if ($compiler -and $compiler -like "*\MSVC\$($job.Toolset)*\cl.exe" -and (Test-Path -LiteralPath $compiler)) {
        $file = (Get-Item -LiteralPath $compiler).VersionInfo
        $version = '{0}{1:00}' -f $file.FileMajorPart, $file.FileMinorPart
    } else { Write-Failure "$($job.Name): compiler '$compiler' is not from toolset $($job.Toolset)" }
    foreach ($program in 'probe-Od', 'probe-O2', 'library-Od', 'library-O2') {
        $image = @(Read-Evidence "$directory\$program.image") -join "`n"
        if ($image -notmatch "(?m)^\s*$machineCode machine \(" -or $image -notmatch '(?m)^\s*3 subsystem \(') {
            Write-Failure "$($job.Name) ${program}: not a machine $machineCode, subsystem 3 image"
        }
        $actual = @(Read-Evidence "$directory\$program.txt")
        if ($program -like 'probe-*') {
            $versions = @($actual | Where-Object { $_ -clike 'macro._MSC_VER=*' })
            if ($versions.Count -ne 1 -or $versions[0] -cnotmatch '^macro\._MSC_VER=[0-9]+$' -or $versions[0] -cne "macro._MSC_VER=$version") {
                Write-Failure "$($job.Name) ${program}: compiler version is '$($versions -join ', ')', expected one record with '$version'"
            }
            $actual = @($actual | Where-Object { $_ -cnotlike 'macro._MSC_VER=*' })
        }
        $suffix = if ($program -like 'library-*') { '-library' } else { '' }
        $wanted = Join-Path $PSScriptRoot "expected\windows-msvc-$($job.Machine)$suffix.txt"
        if (-not (Test-Path $wanted)) { Write-Failure "$($job.Name) ${program}: no $wanted"; continue }
        $difference = Compare-Object @(Get-Content $wanted) $actual -SyncWindow 0 -CaseSensitive
        if ($difference) {
            Write-Failure "$($job.Name) ${program}: records differ"
            Compare-Object @(Get-Content $wanted) $actual | Out-String
        }
    }
    $prefix = if ($job.Machine -eq 'x86') { '_' } else { '' }
    $evidence = foreach ($type in 'symbols', 'nobytes', 'txt') { , @(Read-Evidence "$directory\calls.$type") }
    $problems = @(Get-ListingProblem $evidence[0] $evidence[1] $evidence[2] $prefix)
    if ($problems) { $problems; Write-Failure "$($job.Name): incomplete listing" }
    Read-Evidence "$work\$($job.Name).err" | Select-Object -Unique
    if ($failures -eq $before) { "pass $($job.Name): four programs, compiler $version and the complete listing" }
}
if ($CheckOnly) { "checked failures=$failures"; exit $failures }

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
