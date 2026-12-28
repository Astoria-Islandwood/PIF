<#
.SYNOPSIS
  Checks that Invoke-HostAbiProbe.ps1 notices missing or wrong evidence.
.DESCRIPTION
  Makes one genuine run, which must pass. Then damages one thing at a time, in copies of its evidence or of
  the source files, for x64 and x86 alike. Each time the runner must report exactly the given failures.
  Everything is written to -WorkDirectory, which must not exist yet. The last line counts failures.
.EXAMPLE
  .\Test-HostAbiRunner.ps1 -WorkDirectory $env:TEMP\pif-abi-check
#>
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory $WorkDirectory).FullName
$machines = 'x64', 'x86'
$failures = 0
$genuine = Join-Path $work 'genuine'
$output = @(& "$PSScriptRoot\Invoke-HostAbiProbe.ps1" -WorkDirectory $genuine)
if ($output[-1] -notlike 'finished failures=0 skipped=*') { $output; throw 'the genuine run did not pass' }
"pass genuine run: $($output[-1])"
$toolset = (Get-ChildItem $genuine -Directory | Select-Object -First 1).Name -replace '^msvc-|-x\d+$'

# The runner's output must contain the text once per machine and count nothing else.
function Test-Output([string] $Case, [string[]] $Output, [string] $Text, [int] $PerMachine) {
    $found = @($Output | Where-Object { $_ -match "^FAIL msvc-\S+.*: $Text" }).Count
    $wanted = 2 * $PerMachine
    if ($found -eq $wanted -and $Output[-1] -match "^(checked|finished) failures=$wanted( |$)") { return $true }
    Write-Host "FAIL ${Case}: expected $wanted times '$Text'"
    $Output | Out-Host
    $script:failures++
    $false
}

# Damages one file of the genuine evidence. $Change gets the lines and returns the new ones.
$copy = Join-Path $work 'damaged'
Copy-Item $genuine $copy -Recurse
function Test-Damage([string] $Case, [string] $File, [scriptblock] $Change, [string] $Text, [int] $PerMachine = 1) {
    foreach ($machine in $machines) {
        $path = "msvc-$toolset-$machine\$File"
        $lines = @(Get-Content "$genuine\$path")
        $new = @(& $Change $lines)
        if (($new -join "`n") -ceq ($lines -join "`n")) { Write-Host "FAIL ${Case}: nothing was changed"; $script:failures++ }
        Set-Content "$copy\$path" $new -Encoding Ascii
    }
    $output = @(& "$PSScriptRoot\Invoke-HostAbiProbe.ps1" -WorkDirectory $copy -Toolsets $toolset -CheckOnly)
    foreach ($machine in $machines) { Copy-Item "$genuine\msvc-$toolset-$machine\$File" "$copy\msvc-$toolset-$machine\$File" -Force }
    Test-Output $Case $output $Text $PerMachine
}
function Test-Listing([string] $Case, [scriptblock] $Change, [string] $File = 'calls.txt') {
    if (Test-Damage $Case $File $Change 'incomplete listing') { "pass listing: $Case" }
}
function Test-Version([string] $Case, [scriptblock] $Change) {
    if (Test-Damage $Case 'probe-O2.txt' $Change 'compiler version is ') { "pass version: $Case" }
}

# --- damaged listings
$record = 'macro._MSC_VER='
Test-Listing 'empty' { }
Test-Listing 'names and returns only' { $args[0] -match '^\S.*:$| ret$' }
Test-Listing 'names and first instructions only' { $args[0] -match '^\S.*:$|^ *0+: ' }
Test-Listing 'bytes without instructions' { $args[0] -replace '^(  [0-9A-F]+: [0-9A-F ]{17}).*', '$1' }
Test-Listing 'no operands' { $args[0] -replace '^(  [0-9A-F]+: [0-9A-F ]{17}  \w+).*', '$1' }
Test-Listing 'no operands of xor only' { $args[0] -replace '( xor) .*', '$1' }
Test-Listing 'operands cut in the middle' { $args[0] -replace 'ptr \[.*', 'ptr [' }
Test-Listing 'other call target' { $args[0] -replace '(call +_?)fixed', '$1other' }
Test-Listing 'one function twice' { $args[0]; $args[0] | Select-Object -Skip 5 | Select-Object -First 15 }
Test-Listing 'empty symbol table' { } 'calls.symbols'
Test-Listing 'symbol table without lengths' { $args[0] -notmatch 'Section length' } 'calls.symbols'

# Cutting the listing after, or removing, any line between the first function and the last return. A blank
# line carries no evidence, so removing one is left out.
$last = 0
foreach ($machine in $machines) {
    $lines = @(Get-Content "$genuine\msvc-$toolset-$machine\calls.txt")
    $ends = @(0..($lines.Count - 1) | Where-Object { $lines[$_] -match ' ret$' })
    $last = [Math]::Max($last, $ends[-1])
}
$cuts = 0; $removals = 0
foreach ($index in 5..$last) {
    # The listings differ in length, so each has its own line number at the same distance from the end.
    $line = { param($all) [Math]::Max(5, @(0..($all.Count - 1) | Where-Object { $all[$_] -match ' ret$' })[-1] - $last + $index) }
    if (Test-Damage "cut before line $index" 'calls.txt' { $args[0][0..((& $line $args[0]) - 1)] } 'incomplete listing') { $cuts++ }
    $blank = foreach ($machine in $machines) {
        $all = @(Get-Content "$genuine\msvc-$toolset-$machine\calls.txt"); $all[(& $line $all)] -notmatch '\S'
    }
    if ($blank -contains $true) { continue }
    if (Test-Damage "line $index removed" 'calls.txt' {
            $all = $args[0]; $gone = & $line $all; $all[0..($gone - 1)]; $all[($gone + 1)..($all.Count - 1)] } 'incomplete listing') { $removals++ }
}
"pass listing: $cuts cuts and $removals removed lines"

# --- damaged compiler versions
Test-Version 'missing' { $args[0] -notlike "$record*" }
Test-Version 'empty' { $args[0] -replace "^$record.*", $record }
Test-Version 'malformed' { $args[0] -replace "^$record.*", "${record}invalid" }
Test-Version 'number with a suffix' { $args[0] -replace "^($record.*)", '$1x' }
Test-Version 'incorrect' { $args[0] -replace "^$record.*", "${record}1700" }
Test-Version 'duplicate' { $args[0]; $args[0] -like "$record*" }
Test-Version 'duplicate and malformed' { ($args[0] -replace "^$record.*", "${record}invalid"); "${record}invalid" }
Test-Version 'correct and incorrect' { $args[0]; "${record}1700" }
if (Test-Damage 'other toolset' 'compiler.txt' { $args[0] -replace '\\MSVC\\[^\\]+', '\MSVC\14.00.1' } '' 3) { 'pass version: compiler from another toolset' }
if (Test-Damage 'unknown compiler' 'compiler.txt' { } '' 3) { 'pass version: compiler not recorded' }

# --- complete runs with damaged sources, as in the review
function Test-Run([string] $Case, [string] $File, [string] $Old, [string] $New, [string] $Text, [int] $PerMachine) {
    $source = Join-Path $work "$Case-source"
    Copy-Item $PSScriptRoot $source -Recurse
    $before = [IO.File]::ReadAllText("$source\$File")
    $after = $before.Replace($Old, $New)
    if ($after -ceq $before) { Write-Host "FAIL ${Case}: nothing was changed"; $script:failures++ }
    [IO.File]::WriteAllText("$source\$File", $after)
    $output = @(& "$source\Invoke-HostAbiProbe.ps1" -WorkDirectory "$work\$Case" 2>$null)
    if (Test-Output $Case $output $Text $PerMachine) { "pass complete run: $Case" }
}
Test-Run 'invalid-version' 'abi_probe.c' 'PUT_MACRO(_MSC_VER);' `
    'puts("macro._MSC_VER=invalid"); puts("macro._MSC_VER=invalid");' 'compiler version is ' 2
Test-Run 'partial-listing' 'Invoke-HostAbiProbe.ps1' 'abi_calls.obj > calls.txt' `
    'abi_calls.obj | findstr /r /c:"^[a-z_A-Z].*:$" /c:"^ *00*:" > calls.txt' 'incomplete listing' 1

"finished failures=$failures"
exit $failures
