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

Test-Listing 'empty listing without bytes' { } 'calls.nobytes'
Test-Listing 'one instruction missing in the listing without bytes' { $args[0] -notmatch ' xor ' } 'calls.nobytes'

# The two cases of the fourth review: only the bytes are left before the calls, or xor has lost its second operand.
$bytesOnly = '^  ([0-9A-F]+:)((?: [0-9A-F]{2})+) .*'
function Remove-Setup([string[]] $Lines) {
    $inside = $false
    foreach ($line in $Lines) {
        if ($line -match '^_?call_\w+:$') { $inside = $true } elseif ($line -match ' call ') { $inside = $false }
        if ($inside -and $line -cmatch $bytesOnly) { ' ' * (2 + $Matches[1].Length) + $Matches[2] } else { $line }
    }
}
Test-Listing 'argument setup only as bytes' { Remove-Setup $args[0] }
Test-Listing 'last letter of a number missing' { $args[0] -replace '( add .*)h$', '$1' }
Test-Listing 'second operand of xor missing' { $args[0] -replace '( xor .*),.*', '$1' }

# The row rules alone, with the same damage in both listings, so that comparing them shows nothing.
function Test-Both([string] $Case, [scriptblock] $Bytes, [scriptblock] $Text) {
    foreach ($machine in $machines) {
        $folder = "msvc-$toolset-$machine"
        Set-Content "$copy\$folder\calls.nobytes" @(& $Text @(Get-Content "$genuine\$folder\calls.nobytes")) -Encoding Ascii
    }
    Test-Listing "$Case, in both listings" $Bytes
    foreach ($machine in $machines) {
        Copy-Item "$genuine\msvc-$toolset-$machine\calls.nobytes" "$copy\msvc-$toolset-$machine\calls.nobytes" -Force
    }
}
$noSecond = { $args[0] -replace '( (xor|movsd|mov) .*),.*', '$1' }
Test-Both 'second operands missing' $noSecond $noSecond
$noReturn = { $args[0] -notmatch ' ret$' }
Test-Both 'returns missing' $noReturn $noReturn
Test-Both 'argument setup only as bytes' { Remove-Setup $args[0] } {
    $inside = $false
    foreach ($line in $args[0]) {
        if ($line -match '^_?call_\w+:$') { $inside = $true; $line; continue }
        if ($line -match ' call ') { $inside = $false }
        if (-not $inside) { $line }
    } }

# Four kinds of damage at every line to which they apply, from the first function to the last return: the listing
# ends before the line, the line is missing, only its bytes are left, or its last operand is missing.
$listing = @{}
foreach ($machine in $machines) { $listing[$machine] = @(Get-Content "$genuine\msvc-$toolset-$machine\calls.txt") }
$kinds = [ordered] @{
    'cut'             = '', { param($all, $at) $all[0..($at - 1)] }
    'line removed'    = '\S', { param($all, $at) $all[0..($at - 1)]; $all[($at + 1)..($all.Count - 1)] }
    'only bytes left' = $bytesOnly, { param($all, $at)
        $null = $all[$at] -cmatch $bytesOnly; $all[$at] = ' ' * (2 + $Matches[1].Length) + $Matches[2]; $all }
    'operand missing' = '^ +[0-9A-F]+:.* [a-z]\w* +\S', { param($all, $at)
        $all[$at] = if ($all[$at] -match ',') { $all[$at] -replace ',[^,]*$' } else { $all[$at] -creplace '^(.*? [a-z]\w*) .*', '$1' }; $all }
}
foreach ($kind in $kinds.Keys) {
    $pattern, $edit = $kinds[$kind]
    $places = @{}
    foreach ($machine in $machines) {
        $all = $listing[$machine]
        $last = @(0..($all.Count - 1) | Where-Object { $all[$_] -match ' ret$' })[-1]
        $places[$machine] = @(5..$last | Where-Object { $all[$_] -cmatch $pattern })
    }
    $rejected = 0
    $count = [Math]::Max($places['x64'].Count, $places['x86'].Count)
    foreach ($index in 0..($count - 1)) {
        # $machine is the one that Test-Damage is working on. The shorter list repeats its last line.
        $change = { & $edit @($args[0]) $places[$machine][[Math]::Min($index, $places[$machine].Count - 1)] }
        if (Test-Damage "$kind, case $index" 'calls.txt' $change 'incomplete listing') { $rejected++ }
    }
    "pass listing: $kind, $rejected of $count cases for $($places['x64'].Count) lines on x64 and $($places['x86'].Count) on x86"
}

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
