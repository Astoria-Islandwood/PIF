<#
.SYNOPSIS
  Compiles C++ code with an 8-byte long, links it with stubs, and reads the tables for exceptions from the finished files.
.DESCRIPTION
  Stage 1 of group T2. No program that is built here is started, and none of them could work: the functions of the exception
  library are stubs. The results have to match expected.txt, without and with optimization. Changes no setting of Windows.
  Everything is written to -WorkDirectory, which must not exist yet and stays afterwards. Only "PASSED" and exit code 0 are a
  pass.
.EXAMPLE
  .\Read-ExceptionTables.ps1 -WorkDirectory $env:TEMP\pif-lp64-exceptions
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

$features = 'throw_int', 'throw_class', 'catch_int', 'catch_class', 'catch_all', 'catch_order', 'catch_virtual', 'catch_pointer',
    'cleanup', 'rethrow', 'no_throw', 'local_static', 'plain'
$inline = 'inline_one', 'inline_two'
$target = '--target=x86_64-pc-windows-cygnus -fasynchronous-unwind-tables -Wall -Wextra -Werror'
$model = '-fseh-exceptions'

# --- Build. First all objects and their missing names, then the links with the stubs. The linker of MSVC gets each object
# alone, because it does not accept all of them. The application is linked by the linker of LLVM, once without the option
# for objects in the style of GNU, which should go wrong, and once with it.
$linked = '/SUBSYSTEM:CONSOLE /ENTRY:never_started /OPT:NOREF,NOICF ' + (($features + $inline + 'helpers', 'start', 'application_layout', 'default_layout', 'stubs' | ForEach-Object { "$_.obj" }) -join ' ')
$build = foreach ($level in 'O0', 'O2') {
    @"
mkdir "%~dp0$level" && cd /d "%~dp0$level" || exit 1
"@
    foreach ($feature in $features) {
        "`"$llvm\clang++.exe`" $target $model -ffreestanding -std=c++17 -$level -DFEATURE_$feature -c `"$PSScriptRoot\features.cpp`" -o $feature.obj || exit 1"
    }
    @"
"$llvm\clang++.exe" $target $model -ffreestanding -std=c++17 -$level -c "$PSScriptRoot\helpers.cpp" -o helpers.obj || exit 1
"$llvm\clang++.exe" $target $model -std=c++17 -$level -c "$PSScriptRoot\start.cpp" -o start.obj || exit 1
"$llvm\clang++.exe" $target $model -ffreestanding -std=c++17 -$level -c "$PSScriptRoot\start.cpp" -o start_freestanding.obj || exit 1
"$llvm\clang++.exe" $target $model -ffreestanding -std=c++17 -$level -DFILE_NUMBER=1 -c "$PSScriptRoot\types.cpp" -o first.obj || exit 1
"$llvm\clang++.exe" $target $model -ffreestanding -std=c++17 -$level -DFILE_NUMBER=2 -c "$PSScriptRoot\types.cpp" -o second.obj || exit 1
"$llvm\clang.exe" $target $model -ffreestanding -std=c17 -$level -DLAYOUT=application_layout -c "$PSScriptRoot\layout.c" -o application_layout.obj || exit 1
"$llvm\clang.exe" $target -ffreestanding -std=c17 -$level -DLAYOUT=default_layout -c "$PSScriptRoot\layout.c" -o default_layout.obj || exit 1
"$llvm\clang++.exe" $target $model -ffreestanding -std=c++17 -$level -DFILE_NUMBER=1 -c "$PSScriptRoot\inline.cpp" -o inline_one.obj || exit 1
"$llvm\clang++.exe" $target $model -ffreestanding -std=c++17 -$level -DFILE_NUMBER=2 -c "$PSScriptRoot\inline.cpp" -o inline_two.obj || exit 1
"$llvm\llvm-nm.exe" -A *.obj > names.txt || exit 1
"$llvm\llvm-objdump.exe" -dr $(($features + $inline + 'helpers', 'start', 'first', 'second' | ForEach-Object { "$_.obj" }) -join ' ') > code.txt || exit 1
"$llvm\llvm-readobj.exe" --sections --section-relocations --section-symbols --section-data $(($features + $inline + 'helpers', 'start', 'application_layout', 'default_layout', 'first', 'second' | ForEach-Object { "$_.obj" }) -join ' ') > data.txt || exit 1
"$llvm\llvm-readobj.exe" --sections --symbols start.obj start_freestanding.obj first.obj second.obj > objects.txt || exit 1
cl /nologo /std:c17 /W4 /WX /GS- /DLAYOUT=backend_layout /c "$PSScriptRoot\layout.c" /Fobackend_layout.obj || exit 1
cl /nologo /std:c17 /W4 /WX /c "$PSScriptRoot\thread.c" || exit 1
cl /nologo /std:c17 /W4 /WX /GS- /Zl /c "$PSScriptRoot\stubs.c" || exit 1
link /nologo /WX /MAP /DLL /OPT:NOREF,NOICF /OUT:windows.dll backend_layout.obj thread.obj || exit 1
for %%f in ($($features + $inline)) do link /nologo /DLL /NOENTRY /OPT:NOREF,NOICF /OUT:%%f.dll %%f.obj helpers.obj stubs.obj > alone_%%f.txt 2>&1 & if errorlevel 1 (echo refused >> alone_%%f.txt) else echo accepted >> alone_%%f.txt
"$llvm\lld-link.exe" /WX $linked /MAP:silent.map /OUT:silent.exe || exit 1
"$llvm\lld-link.exe" -lldmingw /WX $linked /MAP:tables.map /OUT:tables.exe || exit 1
"$llvm\lld-link.exe" -lldmingw /WX /DLL /NOENTRY /OPT:NOREF,NOICF /EXPORT:types /MAP:first.map /OUT:first.dll first.obj helpers.obj stubs.obj || exit 1
"$llvm\lld-link.exe" -lldmingw /WX /DLL /NOENTRY /OPT:NOREF,NOICF /EXPORT:types /MAP:second.map /OUT:second.dll second.obj helpers.obj stubs.obj || exit 1
"@
}
# These compilers are allowed to fail. Their words are read below.
$refused = [ordered] @{
    'C++, no option' = 'clang++.exe', '-std=c++17', 'c++'; 'C++, -femulated-tls' = 'clang++.exe', '-std=c++17 -femulated-tls', 'c++'
    'C, no option' = 'clang.exe', '-std=c17', 'c'; 'C, -femulated-tls' = 'clang.exe', '-std=c17 -femulated-tls', 'c'
}
$number = 0
$try = foreach ($case in $refused.Keys) {
    $program, $options, $language = $refused[$case]
    $number++
    "`"$llvm\$program`" $target $model -ffreestanding $options -x $language -c `"$PSScriptRoot\threadlocal.cpp`" -o refused$number.obj > refused$number.txt 2>&1"
    "echo exit code %errorlevel% >> refused$number.txt"
}
$number = 0
$models = [ordered] @{ 'none' = ''; '-fseh-exceptions' = '-fseh-exceptions' }
$choose = foreach ($option in $models.Keys) {
    $number++
    "`"$llvm\clang++.exe`" $target $($models[$option]) -ffreestanding -std=c++17 -dM -E -DFEATURE_catch_int `"$PSScriptRoot\features.cpp`" > macros$number.txt || exit 1"
    "`"$llvm\clang++.exe`" $target $($models[$option]) -ffreestanding -std=c++17 -DFEATURE_catch_int -c `"$PSScriptRoot\features.cpp`" -o model$number.obj || exit 1"
    "`"$llvm\llvm-readobj.exe`" --unwind model$number.obj > model$number.txt || exit 1"
}
Set-Content -LiteralPath "$work\build.cmd" -Encoding Ascii -Value @"
@echo off
if not "%VSCMD_ARG_TGT_ARCH%"=="x64" call "$vcvars" x64 >nul 2>nul || exit 1
cd /d "%~dp0"
"$llvm\clang.exe" --version
$($choose -join "`n")
$($try -join "`n")
$($build -join "`n")
"@
& "$work\build.cmd" 2>&1 | Tee-Object -FilePath "$work\build.log"
if ($LASTEXITCODE -ne 0) { 'FAILED: build'; exit 1 }

# --- Reading of finished files. The formats are those of the public PE documents and of the public description of the tables.
# Names come from the map of the linker.
function Read-Image([string] $Path) {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    if ([BitConverter]::ToUInt32($bytes, $pe) -ne 0x4550 -or [BitConverter]::ToUInt16($bytes, $pe + 24) -ne 0x20B) { throw "$Path is not a 64-bit PE file" }
    $optional = $pe + 24
    # Without the table of addresses to correct, Windows could load the file only at one place.
    if ([BitConverter]::ToUInt16($bytes, $pe + 22) -band 1) { throw "$Path cannot be loaded at another place" }
    $image = @{ Bytes = $bytes; Base = [BitConverter]::ToUInt64($bytes, $optional + 24); Size = [BitConverter]::ToUInt32($bytes, $optional + 56); Sections = @(); Directories = @(); Names = @{}; Addresses = @{}; Twice = @{}; Constructors = $null }
    $image.Entry = [BitConverter]::ToInt32($bytes, $optional + 16)
    $image.Subsystem = [BitConverter]::ToUInt16($bytes, $optional + 68)
    for ($i = 0; $i -lt 16; $i++) {
        $image.Directories += , @([BitConverter]::ToInt32($bytes, $optional + 112 + 8 * $i), [BitConverter]::ToInt32($bytes, $optional + 116 + 8 * $i))
    }
    $table = $optional + [BitConverter]::ToUInt16($bytes, $pe + 20)
    for ($i = 0; $i -lt [BitConverter]::ToUInt16($bytes, $pe + 6); $i++) {
        $at = $table + 40 * $i
        $image.Sections += @{ Start = [BitConverter]::ToInt32($bytes, $at + 12); Size = [BitConverter]::ToInt32($bytes, $at + 16); File = [BitConverter]::ToInt32($bytes, $at + 20); Code = [BitConverter]::ToUInt32($bytes, $at + 36) -band 0x20000000 }
    }
    foreach ($line in Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($Path, '.map'))) {
        if ($line -match '^ ([0-9a-f]{4}):([0-9a-f]{8}) ([0-9a-f]{8})H \.ctors ') {
            $image.Constructors = ($image.Sections[[Convert]::ToInt32($Matches[1], 16) - 1].Start + [Convert]::ToInt32($Matches[2], 16)), [Convert]::ToInt32($Matches[3], 16)
        }
        if ($line -match '^ [0-9a-f]{4}:[0-9a-f]{8}\s+(\S+)\s+([0-9a-f]{16}) ') {
            # Names of plain numbers are in the map too. They are below the file.
            if ([Convert]::ToUInt64($Matches[2], 16) -lt $image.Base) { continue }
            $address = [int]([Convert]::ToUInt64($Matches[2], 16) - $image.Base)
            # Two objects can each have a private name that is spelled the same.
            if ($image.Addresses.ContainsKey($Matches[1]) -and $image.Addresses[$Matches[1]] -ne $address) { $image.Twice[$Matches[1]] = $true }
            $image.Addresses[$Matches[1]] = $address
            $image.Names[$address] = $Matches[1]
        }
    }
    # The addresses that Windows corrects when the file is loaded at another place. It adds the same number to 8 bytes at each
    # place, without a look at them. So each place has to be there once, and has to hold an address of this file.
    $image.Corrected = New-Object 'System.Collections.Generic.HashSet[int]'
    $at, $size = $image.Directories[5]
    $end = $at + $size
    $last = -1; $places = @()
    while ($at -lt $end) {
        $offset = Get-Offset $image $at
        $page = [BitConverter]::ToInt32($bytes, $offset)
        $length = [BitConverter]::ToInt32($bytes, $offset + 4)
        # A wrong length could keep this loop at one place.
        if ($length -lt 8 -or $length % 4 -or $length -gt $end - $at) { throw "a block of corrected addresses has the length $length" }
        # The linkers write one block for each page that needs one, in the order of the pages.
        if ($page % 4096 -or $page -le $last) { throw ('a block of corrected addresses is for the place 0x{0:X}' -f $page) }
        $last = $page
        for ($i = 8; $i -lt $length; $i += 2) {
            $entry = [BitConverter]::ToUInt16($bytes, $offset + $i)
            if (-not ($entry -shr 12)) { continue }
            if (($entry -shr 12) -ne 10) { throw "a corrected address of kind $($entry -shr 12)" }
            $places += $page + ($entry -band 0xFFF)
        }
        $at += $length
    }
    $last = -8
    foreach ($place in $places | Sort-Object) {
        if ($place -eq $last) { throw ('the address at 0x{0:X} is corrected twice' -f $place) }
        if ($place - $last -lt 8) { throw ('the corrected addresses at 0x{0:X} and 0x{1:X} overlap' -f $last, $place) }
        $value = [BitConverter]::ToUInt64($bytes, (Get-Offset $image $place))
        if ($value -lt $image.Base -or $value -ge $image.Base + $image.Size) { throw ('no address to correct at 0x{0:X}' -f $place) }
        [void] $image.Corrected.Add($place)
        $last = $place
    }
    $image
}
function Get-Offset($Image, [int] $Address) {
    foreach ($section in $Image.Sections) {
        if ($Address -ge $section.Start -and $Address -lt $section.Start + $section.Size) { return $Address - $section.Start + $section.File }
    }
    throw "no data at 0x$('{0:X}' -f $Address)"
}
function Test-Code($Image, [int] $Address) { [bool] ($Image.Sections | Where-Object { $_.Code -and $Address -ge $_.Start -and $Address -lt $_.Start + $_.Size }) }
function Get-Name($Image, [int] $Address) { if ($Image.Names.ContainsKey($Address)) { $Image.Names[$Address] } else { 'unknown 0x{0:X}' -f $Address } }
# The other way round: what looks like an address of this file has to be corrected. The code is compared with the objects, which
# have no such address in it. This is only for files without code of Microsoft, where an exception code followed by the number 1
# looks like an address too.
function Test-Corrected($Image) {
    foreach ($section in $Image.Sections) {
        if ($section.Code) { continue }
        for ($i = 0; $i -le $section.Size - 8; $i += 4) {
            $value = [BitConverter]::ToUInt64($Image.Bytes, $section.File + $i)
            if ($value -ge $Image.Base -and $value -lt $Image.Base + $Image.Size -and -not $Image.Corrected.Contains($section.Start + $i)) { $script:wrong += 'the address at 0x{0:X} is not corrected' -f ($section.Start + $i) }
        }
    }
}
# The name of what the 8 bytes at a place in the file point to, or to a place behind it.
function Get-Target($Image, [int] $Offset, [int] $Behind = 0) {
    $value = [BitConverter]::ToUInt64($Image.Bytes, $Offset)
    if ($value -lt $Image.Base -or $value - $Image.Base -ge 0x7FFFFFFF) { return 'no address' }
    Get-Name $Image ([int]($value - $Image.Base) - $Behind)
}
function Get-Text($Image, [string] $Name) {
    $from = Get-Offset $Image $Image.Addresses[$Name]
    $text = [System.Text.Encoding]::ASCII.GetString($Image.Bytes, $from, [Array]::IndexOf($Image.Bytes, [byte]0, $from) - $from)
    if ($text -cnotmatch '\A[!-~]+\z') { throw "the text of $Name has a character that no name can have" }
    $text
}
# A number of variable length, unsigned or signed. $script:at is the place in the file and moves on.
function Read-Number($Bytes, [switch] $Signed) {
    $value = [long]0; $shift = 0
    do { if ($shift -gt 56) { throw 'a number in a table is too long' }; $byte = $Bytes[$script:at++]; $value = $value -bor ([long]($byte -band 0x7F) -shl $shift); $shift += 7 } while ($byte -band 0x80)
    if ($Signed -and ($byte -band 0x40)) { $value = $value -bor ([long]-1 -shl $shift) }
    $value
}

# The instructions of all functions, from the listing of the objects: object, function, and then the place of each instruction
# from the start of the function. They say what has to be in the tables, and they do not come from the tables.
function Read-Listing([string] $Path) {
    $objects = @{}
    foreach ($part in (Get-Content -LiteralPath $Path -Raw) -split '(?m)^(?=\w+\.obj:)') {
        if ($part -notmatch '^(\w+)\.obj:') { continue }
        $functions = $objects[$Matches[1]] = @{}
        foreach ($text in $part -split '(?m)^(?=[0-9a-f]+ <)') {
            if ($text -notmatch '^([0-9a-f]+) <([^.>]\S*)>:') { continue }
            $name = $Matches[2]
            $first = [Convert]::ToInt32($Matches[1], 16)
            $function = $functions[$name] = @{ Name = $name; Places = @(); At = @{}; Jumps = @() }
            foreach ($line in [regex]::Matches($text, '(?m)^ *([0-9a-f]+): ([0-9a-f]{2}(?: [0-9a-f]{2})*)[ \t]+([a-z]\S*)[ \t]*([^\r\n]*)(?:\r?\n\s+([0-9a-f]+):\s+(IMAGE_REL_\w+)\s+(\S+))?')) {
                $place = [Convert]::ToInt32($line.Groups[1].Value, 16) - $first
                $bytes = [byte[]] @($line.Groups[2].Value -split ' ' | ForEach-Object { [Convert]::ToByte($_, 16) })
                $one = @{ Bytes = $bytes; Next = $place + $bytes.Length; Word = $line.Groups[3].Value; Rest = $line.Groups[4].Value; Symbol = $line.Groups[7].Value; Hole = -1; Behind = 0; Jump = -1 }
                if ($one.Symbol) {
                    if ($line.Groups[6].Value -cnotmatch '^IMAGE_REL_AMD64_REL32(_([1-5]))?$') { throw "code.txt: $($line.Groups[6].Value) in $name" }
                    $one.Hole = [Convert]::ToInt32($line.Groups[5].Value, 16) - $first - $place
                    # The processor counts from the next instruction, the linker from the end of the 4 bytes or from a place behind
                    # it, and the 4 bytes of the object are added. This is how far from the name the instruction reaches.
                    $one.Behind = [BitConverter]::ToInt32($bytes, $one.Hole) + $bytes.Length - $one.Hole - 4 - [int]"0$($Matches[2])"
                } elseif ($one.Word -cmatch '^j' -and $one.Rest -match '^0x([0-9a-f]+)') {
                    $one.Jump = [Convert]::ToInt32($Matches[1], 16) - $first
                    $function.Jumps += $one.Jump
                }
                # Nothing may be left out, or a part of the code would not be checked.
                if ($place -ne $(if ($function.Places.Count) { $function.At[$function.Places[-1]].Next } else { 0 })) { throw "code.txt: a gap in $name" }
                $function.Places += $place
                $function.At[$place] = $one
            }
            if (-not $function.Places.Count) { throw "code.txt: no instructions of $name" }
            $function.Calls = @($function.Places | Where-Object { $function.At[$_].Word -cmatch '^call' })
            # Jumps to another function at the end. They have left this function, so they have no use for a landing pad.
            $function.Tails = @($function.Places | Where-Object { $function.At[$_].Word -cmatch '^j' -and $function.At[$_].Symbol })
            # Without the instructions at the end that only fill the gap to the next function.
            $i = $function.Places.Count - 1
            $function.Longest = $function.At[$function.Places[$i]].Next
            while ($i -gt 0 -and $function.At[$function.Places[$i]].Word -cmatch '^(nop\w?|int3)$') { $i-- }
            $function.Shortest = $function.At[$function.Places[$i]].Next
            # The address after a call has to be in the range too: Windows looks for it.
            if ($function.At[$function.Places[$i]].Word -cmatch '^call') { $function.Shortest++ }
            # By the rules of Windows, a function needs an entry if it calls another one, changes the stack pointer or saves a register.
            $function.NeedsEntry = [bool] ($function.Places | Where-Object { "$($function.At[$_].Word) $($function.At[$_].Rest)" -cmatch '^call|^push|^pop|,\s*%rsp\b|^mov\w*\s+%(rbx|rbp|rsi|rdi|r1[2-5]|xmm([6-9]|1[0-5])),.*\(' })
        }
    }
    $objects
}
# The same function can be in several objects. Copies is the number of them.
function Join-Listing($Objects, [string[]] $Names) {
    $all = @{}
    foreach ($name in $Names) { foreach ($function in $Objects[$name].Keys) { if ($all.ContainsKey($function)) { $all[$function].Copies++ } else { $all[$function] = $Objects[$name][$function]; $all[$function].Copies = 1 } } }
    $all
}

# Compares the code in the finished file with the listing. Only the addresses that the linker fills in may differ, and each of them
# has to lead to the name in the object: a function, the type or the destructor of a thrown object, or a variable.
function Test-Listing($Image, $Code) {
    $from = Get-Offset $Image $Image.Addresses[$Code.Name]
    foreach ($place in $Code.Places) {
        $one = $Code.At[$place]
        for ($i = 0; $i -lt $one.Bytes.Length; $i++) {
            if ($one.Hole -ge 0 -and $i -ge $one.Hole -and $i -lt $one.Hole + 4) { continue }
            if ($Image.Bytes[$from + $place + $i] -ne $one.Bytes[$i]) { $script:wrong += "other code in $($Code.Name)"; return }
        }
        if ($one.Hole -lt 0) { continue }
        if ($Image.Twice.ContainsKey($one.Symbol)) { $script:wrong += "$($Code.Name) uses $($one.Symbol), and there are two of them"; continue }
        $target = $Image.Addresses[$Code.Name] + $one.Next + [BitConverter]::ToInt32($Image.Bytes, $from + $place + $one.Hole) - $one.Behind
        if (-not $Image.Addresses.ContainsKey($one.Symbol) -or $target -ne $Image.Addresses[$one.Symbol]) { $script:wrong += "$($Code.Name) uses $(Get-Name $Image $target) instead of $($one.Symbol)" }
    }
}

# The data of the objects, from another listing: for each object its sections, each with the bytes, the names and the addresses that
# the linker fills in. Code and the tables for exceptions are compared in other ways.
function Read-Data([string] $Path) {
    $objects = @{}
    foreach ($part in (Get-Content -LiteralPath $Path -Raw) -split '(?m)^(?=File: )') {
        if ($part -notmatch '^File: (\w+)\.obj') { continue }
        $object = $Matches[1]
        $objects[$object] = @(foreach ($text in $part -split '(?m)^(?=  Section \{)') {
            if ($text -notmatch '(?m)^    Name: (\S+)' -or $Matches[1] -cmatch '^\.(text|pdata|xdata|drectve|llvm_addrsig)') { continue }
            $section = @{ Name = $Matches[1]; Bytes = [byte[]] @(); Names = @{}; Holes = @{} }
            $digits = -join ([regex]::Matches($text, '(?m)^      [0-9A-F]{4,}: ([0-9A-F ]+?) *\|') | ForEach-Object { $_.Groups[1].Value -replace ' ' })
            if (-not $digits) { continue }
            $section.Bytes = [byte[]] @(for ($i = 0; $i -lt $digits.Length; $i += 2) { [Convert]::ToByte($digits.Substring($i, 2), 16) })
            if ($text -notmatch '(?m)^    RawDataSize: (\d+)' -or [int]$Matches[1] -ne $section.Bytes.Length) { throw "data.txt: the length of $($section.Name) in $object" }
            foreach ($symbol in [regex]::Matches($text, '(?m)^        Name: (\S+)\r?\n +Value: (\d+)')) {
                if ($symbol.Groups[1].Value -cne $section.Name) { $section.Names[$symbol.Groups[1].Value] = [int]$symbol.Groups[2].Value }
            }
            foreach ($hole in [regex]::Matches($text, '(?m)^      0x([0-9A-F]+) (IMAGE_REL_\w+) (\S+)')) {
                if ($hole.Groups[2].Value -cne 'IMAGE_REL_AMD64_ADDR64') { throw "data.txt: $($hole.Groups[2].Value) in $object" }
                $section.Holes[[Convert]::ToInt32($hole.Groups[1].Value, 16)] = $hole.Groups[3].Value
            }
            $section
        })
    }
    $objects
}
# Compares the data in the finished file with the objects, in the same way as the code.
function Test-Data($Image, $Sections) {
    $bytes = $Image.Bytes
    [string[]] $constructors = @()
    foreach ($section in $Sections) {
        if ($section.Name -ceq '.ctors') { $constructors += @($section.Holes.Values); continue }
        $name = @($section.Names.Keys | Where-Object { $Image.Addresses.ContainsKey($_) -and -not $Image.Twice.ContainsKey($_) } | Sort-Object)[0]
        if (-not $name) { $script:wrong += "no name to find a section $($section.Name)"; continue }
        $from = Get-Offset $Image ($Image.Addresses[$name] - $section.Names[$name])
        for ($i = 0; $i -lt $section.Bytes.Length; $i++) {
            if (-not $section.Holes.ContainsKey($i)) {
                if ($bytes[$from + $i] -ne $section.Bytes[$i]) { $script:wrong += "other data in $name"; break }
                continue
            }
            $symbol = $section.Holes[$i]
            $behind = [BitConverter]::ToInt64($section.Bytes, $i)
            if ($Image.Twice.ContainsKey($symbol)) { $script:wrong += "$name uses $symbol, and there are two of them" }
            elseif (-not $Image.Addresses.ContainsKey($symbol) -or [BitConverter]::ToUInt64($bytes, $from + $i) -ne $Image.Base + $Image.Addresses[$symbol] + $behind) { $script:wrong += "$name uses $(Get-Target $Image ($from + $i) $behind) instead of $symbol" }
            $i += 7
        }
    }
    # The start code calls each function in this list, between the numbers -1 and 0. The order of two objects is not fixed.
    [string[]] $found = @()
    if ($Image.Constructors) {
        $from = Get-Offset $Image $Image.Constructors[0]
        $length = $Image.Constructors[1]
        $found = @(for ($i = 0; $i -lt $length; $i += 8) { Get-Target $Image ($from + $i) })
        if ([BitConverter]::ToInt64($bytes, $from - 8) -ne -1 -or [BitConverter]::ToInt64($bytes, $from + $length) -ne 0) { $script:wrong += 'the ends of the list of constructors' }
    }
    [Array]::Sort($found, [StringComparer]::Ordinal)
    [Array]::Sort($constructors, [StringComparer]::Ordinal)
    if ("$found" -cne "$constructors") { $script:wrong += "the constructors $found instead of $constructors" }
}

# What the start of a function does to the stack and to the registers that it has to restore, and where each step ends.
function Get-Prologue($Code) {
    foreach ($place in $Code.Places) {
        $one = $Code.At[$place]
        $text = "$($one.Word) $($one.Rest)"
        $step = if ($text -cmatch '^(call|j|ret)') { break }
        elseif ($text -cmatch '^pushq %(rbx|rbp|rsi|rdi|r1[2-5])$') { "push $($Matches[1])" }
        elseif ($text -cmatch '^pushq ') { 'allocate 8' }
        elseif ($text -cmatch '^subq \$0x([0-9a-f]+), %rsp$') { "allocate $([Convert]::ToInt32($Matches[1], 16))" }
        elseif ($text -cmatch '^leaq 0x([0-9a-f]+)\(%rsp\), %(rbp)$') { "frame $($Matches[2]) $([Convert]::ToInt32($Matches[1], 16))" }
        elseif ($text -cmatch '^movq %rsp, %(rbp)$') { "frame $($Matches[1]) 0" }
        elseif ($text -cmatch '^movq %(rbx|rbp|rsi|rdi|r1[2-5]), (?:0x([0-9a-f]+))?\(%rsp\)') { "save $($Matches[1]) $([Convert]::ToInt32("0$($Matches[2])", 16))" }
        elseif ($text -cmatch '^mov[au]p[sd] %(xmm(?:[6-9]|1[0-5])), (?:0x([0-9a-f]+))?\(%rsp\)') { "save $($Matches[1]) $([Convert]::ToInt32("0$($Matches[2])", 16))" }
        else { continue }
        "$($one.Next) $step"
    }
}
# The same steps, as the unwind data at a place in the file describes them. Windows undoes them from the last to the first.
function Get-UnwindSteps($Bytes, [int] $At) {
    $registers = 'rax', 'rcx', 'rdx', 'rbx', 'rsp', 'rbp', 'rsi', 'rdi', 'r8', 'r9', 'r10', 'r11', 'r12', 'r13', 'r14', 'r15'
    $count, $frame = $Bytes[$At + 2], $Bytes[$At + 3]
    $steps = @(); $uses_frame = $false
    for ($i = 0; $i -lt $count; $i++) {
        $slot = $At + 4 + 2 * $i
        $place, $what, $info = $Bytes[$slot], ($Bytes[$slot + 1] -band 15), ($Bytes[$slot + 1] -shr 4)
        $steps += switch ($what) {
            0 { "$place push $($registers[$info])" }
            1 { if ($info -eq 0) { "$place allocate $(8 * [BitConverter]::ToUInt16($Bytes, $slot + 2))"; $i++ } else { "$place allocate $([BitConverter]::ToUInt32($Bytes, $slot + 2)), kind $info"; $i += 2 } }
            2 { "$place allocate $(8 * $info + 8)" }
            3 { "$place frame $($registers[$frame -band 15]) $(16 * ($frame -shr 4))$(if ($info) { ", info $info" })"; $uses_frame = $true }
            4 { "$place save $($registers[$info]) $(8 * [BitConverter]::ToUInt16($Bytes, $slot + 2))"; $i++ }
            8 { "$place save xmm$info $(16 * [BitConverter]::ToUInt16($Bytes, $slot + 2))"; $i++ }
            default { "$place unknown code $what" }
        }
    }
    if ($i -ne $count) { $steps += 'a code is cut off' }
    if ($frame -and -not $uses_frame) { $steps += "a frame register without a code" }
    [Array]::Reverse($steps)
    $steps
}

# The first functions that can be called from a place on, on each way.
function Get-FirstCalls($Code, [int] $From) {
    $open = @($From); $found = @()
    # The list grows by each new place, and no place is in it twice.
    for ($i = 0; $i -lt $open.Count; $i++) {
        $place = $open[$i]
        if (-not $Code.At.ContainsKey($place)) { $found += 'the end'; continue }
        $one = $Code.At[$place]
        if ($one.Word -cmatch '^call' -or ($one.Word -cmatch '^j' -and $one.Symbol)) { $found += if ($one.Symbol) { $one.Symbol } else { 'unknown' }; continue }
        if ($one.Word -cmatch '^ret') { $found += 'return'; continue }
        if ($one.Jump -ge 0 -and $open -notcontains $one.Jump) { $open += $one.Jump }
        if ($one.Word -cnotmatch '^jmp' -and $open -notcontains $one.Next) { $open += $one.Next }
    }
    [string[]] $found = @($found | Select-Object -Unique)
    [Array]::Sort($found, [StringComparer]::Ordinal)
    "$found"
}
# The normal way through the code never reaches a landing pad: nothing jumps to it, and the code before it does not go on.
function Test-LandingPad($Code, [int] $Pad) {
    if (-not $Code.At.ContainsKey($Pad) -or $Code.Jumps -contains $Pad) { return $false }
    $i = [Array]::IndexOf($Code.Places, $Pad) - 1
    while ($i -ge 0 -and $Code.At[$Code.Places[$i]].Word -cmatch '^(nop\w?|int3)$') { $i-- }
    if ($i -lt 0) { return $false }
    $one = $Code.At[$Code.Places[$i]]
    $one.Word -cmatch '^(jmp|ret|ud2)' -or ($one.Word -cmatch '^call' -and '__cxa_throw', '__cxa_rethrow', '_Unwind_Resume', '__clang_call_terminate', '_ZSt9terminatev' -ccontains $one.Symbol)
}

# Reads what Windows and the personality would find for each call of one function. Errors in the tables are added to
# $script:wrong.
function Read-Function($Image, [int] $Begin, [int] $End, [int] $Unwind, $Code) {
    $bytes = $Image.Bytes
    $length = $End - $Begin
    $name = $Code.Name
    if ($length -lt $Code.Shortest -or $length -gt $Code.Longest) { $script:wrong += "the entry of $name covers $length bytes, its code has $($Code.Shortest) to $($Code.Longest)" }
    $script:at = Get-Offset $Image $Unwind
    $flags = $bytes[$script:at] -shr 3
    $is = @(Get-UnwindSteps $bytes $script:at) -join ', '
    $steps = @(Get-Prologue $Code)
    if ($is -cne ($steps -join ', ')) { $script:wrong += "the unwind codes of ${name}: $is" }
    if ($bytes[$script:at + 1] -ne $(if ($steps) { [int] ($steps[-1] -split ' ')[0] } else { 0 })) { $script:wrong += "the length of the start of $name" }
    if ($flags -eq 0) { return 'no handler' }
    if ($flags -ne 3) { $script:wrong += "flags $flags of $name" }
    $script:at += 4 + 2 * (($bytes[$script:at + 2] + 1) -band -2)
    $handler = Get-Name $Image ([BitConverter]::ToInt32($bytes, $script:at))
    $script:at += 4
    # To turn a place in the file into an address. All of this is in one section.
    $delta = $Unwind - (Get-Offset $Image $Unwind)

    $pads_encoding, $types_encoding = $bytes[$script:at], $bytes[$script:at + 1]
    $script:at += 2
    $types = 0
    if ($types_encoding -ne 0xFF) { $types = Read-Number $bytes; $types += $script:at }
    $calls_encoding = $bytes[$script:at++]
    $script:encodings += 'landing pads 0x{0:X2}, types 0x{1:X2}, calls 0x{2:X2}' -f $pads_encoding, $types_encoding, $calls_encoding
    $actions = Read-Number $bytes; $actions += $script:at
    if ($types -and ($types + $delta) % 4) { $script:wrong += "the place of the types of $name" }
    $does = @{}
    $last = 0
    # The lists of types have to end before the types, which are numbered from the last one.
    $end_of_lists = 0; $first_type = $types
    while ($script:at -lt $actions) {
        $start, $size, $pad, $action = (Read-Number $bytes), (Read-Number $bytes), (Read-Number $bytes), (Read-Number $bytes)
        if ($start -lt $last -or $start + $size -gt $length -or $pad -ge $length) { $script:wrong += "the order of the ranges of $name" }
        $last = $start + $size
        # A range starts and ends between two instructions, and has a call in it. A jump to another function is enough if there is
        # no landing pad.
        $inside = @($Code.Calls | Where-Object { $_ -ge $start -and $Code.At[$_].Next -le $last })
        $tails = @($Code.Tails | Where-Object { $_ -ge $start -and $Code.At[$_].Next -le $last })
        if (-not $Code.At.ContainsKey([int]$start) -or -not ($Code.At.ContainsKey([int]$last) -or $last -eq $length) -or -not ($inside.Count + $tails.Count) -or ($pad -and $tails.Count)) { $script:wrong += "a range of calls of $name" }
        if ($pad -eq 0) {
            if ($action -ne 0) { $script:wrong += "a list of types without a landing pad in $name" }
            foreach ($call in $inside) { $does[$call] = 'passes' }
            continue
        }
        if (-not (Test-LandingPad $Code $pad)) { $script:wrong += "a landing pad of $name" }
        $found = @()
        $next = $script:at
        if ($action -eq 0) { $found += 'cleanup' }
        $at_action = $actions + $action - 1
        while ($action -ne 0) {
            # A wrong chain can lead back to itself.
            if ($found.Count -eq 20) { $script:wrong += "an endless list of types in $name"; break }
            $script:at = $at_action
            $filter = Read-Number $bytes -Signed
            $from = $script:at
            $action = Read-Number $bytes -Signed
            $at_action = $from + $action
            $end_of_lists = [Math]::Max($end_of_lists, $script:at); $first_type = [Math]::Min($first_type, $types - 8 * $filter)
            if ($filter -eq 0) { $found += 'cleanup'; continue }
            if ($filter -lt 0) { $found += 'specification'; continue }
            $entry = $types - 8 * $filter
            if ($entry -lt $from) { $script:wrong += "the number of a type in $name"; break }
            if ([BitConverter]::ToUInt64($bytes, $entry) -eq 0) { $found += 'any'; continue }
            $script:types_read++
            if (-not $Image.Corrected.Contains([int]($entry + $delta))) { $script:not_corrected++ }
            $found += Get-Target $Image $entry
        }
        $script:at = $next
        foreach ($call in $inside) { $does[$call] = "> $(if ($found[0] -cne 'cleanup') { 'catch ' })$found ($(Get-FirstCalls $Code $pad))" }
    }
    if ($script:at -ne $actions) { $script:wrong += "the end of the ranges of $name" }
    if ($end_of_lists -gt $first_type) { $script:wrong += "the place of the lists of types of $name" }
    # An exception from a call in no range would end the program.
    "${handler}: $(@($Code.Calls | ForEach-Object { "$($Code.At[$_].Symbol) $(if ($does.ContainsKey($_)) { $does[$_] } else { 'no range' })" }) -join ', ')"
}

# Reads the function table. An entry that starts at address 0 belongs to a copy of an inline function that the linker has
# removed. It may not cover code. Test-Removed checks the rest of it.
function Read-FunctionTable($Image) {
    $result = @{ Functions = @{}; Removed = @() }
    $table, $size = $Image.Directories[3]
    if ($size -lt 0 -or $size % 12) { $script:wrong += "$size bytes in the function table"; return $result }
    $last = 0
    for ($i = 0; $i -lt $size; $i += 12) {
        $offset = Get-Offset $Image ($table + $i)
        $begin, $end, $unwind = (0, 4, 8 | ForEach-Object { [BitConverter]::ToInt32($Image.Bytes, $offset + $_) })
        $where = if ($begin -eq 0) { 'the entry at address 0' } else { "the entry of $(Get-Name $Image $begin)" }
        # Windows looks for an address by halves, so all entries have to be in order, also those at address 0.
        if ($begin -lt $last) { $script:wrong += "the order of $where"; continue }
        if ($end -le $begin) { $script:wrong += "$where ends before it starts"; continue }
        if ($unwind -le 0 -or $unwind % 4 -or (Test-Code $Image $unwind)) { $script:wrong += "the address of the unwind data in $where"; continue }
        $header = $Image.Bytes[(Get-Offset $Image $unwind)]
        if ((1, 2) -notcontains ($header -band 7)) { $script:wrong += "the version of the unwind data of $where"; continue }
        if ($begin -eq 0) {
            if ($end -gt $Image.Sections[0].Start) { $script:wrong += "$where covers code" } else { $result.Removed += , @($end, $unwind) }
            continue
        }
        if (-not (Test-Code $Image $begin) -or -not (Test-Code $Image ($end - 1))) { $script:wrong += "no code in $where"; continue }
        $last = $end
        $result.Functions[$begin] = $end, $unwind
    }
    $result
}
# The entry of a removed copy has to be right for the copy that was kept: the same length, and unwind data that say the same about
# each call. $Lines has what Read-Function found for the kept functions.
function Test-Removed($Image, $Read, $Code, $Lines) {
    foreach ($entry in $Read.Removed) {
        $end, $unwind = $entry
        $before = $script:wrong
        $fits = foreach ($function in $Code.Values | Where-Object { $_.Copies -gt 1 }) {
            $begin = $Image.Addresses[$function.Name]
            if (-not $Read.Functions.ContainsKey($begin) -or $Read.Functions[$begin][0] - $begin -ne $end) { continue }
            $script:wrong = @()
            $line = Read-Function $Image 0 $end $unwind $function
            if (-not $script:wrong.Count -and $line -ceq $Lines[$function.Name]) { $true }
        }
        $script:wrong = $before
        if (-not $fits) { $script:wrong += "the entry at address 0 with $end bytes fits no function that had two copies" }
    }
}

# What a catch needs to know about a class or a pointer, by the public C++ ABI: its kind, its name, and its bases or what it points
# to. Without this, the right type in a list would not help.
function Read-Type($Image, [string] $Name) {
    $from = Get-Offset $Image $Image.Addresses[$Name]
    $bytes = $Image.Bytes
    # The address of a table of functions points behind its first 16 bytes.
    $kind = Get-Target $Image $from 16
    $named = Get-Target $Image ($from + 8)
    if ($named -ceq ($Name -creplace '^_ZTI', '_ZTS')) { $named = Get-Text $Image $named }
    $rest = switch -CaseSensitive ($kind) {
        '_ZTVN10__cxxabiv117__class_type_infoE' { 'class' }
        '_ZTVN10__cxxabiv120__si_class_type_infoE' { 'one base'; "base $(Get-Target $Image ($from + 16))" }
        '_ZTVN10__cxxabiv121__vmi_class_type_infoE' {
            'bases'; "flags $([BitConverter]::ToUInt32($bytes, $from + 16))"
            $count = [BitConverter]::ToUInt32($bytes, $from + 20)
            if ($count -gt 20) { "$count bases"; break }
            for ($i = 0; $i -lt $count; $i++) {
                $about = [BitConverter]::ToInt64($bytes, $from + 32 + 16 * $i)
                "base $(Get-Target $Image ($from + 24 + 16 * $i))$(if ($about -band 2) { ' public' })$(if ($about -band 1) { ' virtual' })$(if ($about -band 0xFC) { ' unknown flags' }) $($about -shr 8)"
            }
        }
        '_ZTVN10__cxxabiv119__pointer_type_infoE' { 'pointer'; "flags $([BitConverter]::ToUInt32($bytes, $from + 16))"; "to $(Get-Target $Image ($from + 24))" }
        default { "unknown kind $kind" }
    }
    $first, $others = @($rest)
    (@($first, "named $named") + @($others | Where-Object { $_ })) -join ', '
}
function Get-Missing($Image, $Functions, $Code) {
    [string[]] $names = @($Code.Values | Where-Object { $_.NeedsEntry -and -not ($Image.Addresses.ContainsKey($_.Name) -and $Functions.ContainsKey($Image.Addresses[$_.Name])) } | ForEach-Object { $_.Name })
    [Array]::Sort($names, [StringComparer]::Ordinal)
    $names
}

# Where a file starts, for which subsystem it is, and what each of its exported names leads to.
function Read-Start($Image) {
    $exports = @()
    if ($Image.Directories[0][1]) {
        $table = Get-Offset $Image $Image.Directories[0][0]
        $count, $functions, $names, $numbers = (24, 28, 32, 36 | ForEach-Object { [BitConverter]::ToInt32($Image.Bytes, $table + $_) })
        for ($i = 0; $i -lt $count; $i++) {
            $from = Get-Offset $Image ([BitConverter]::ToInt32($Image.Bytes, (Get-Offset $Image ($names + 4 * $i))))
            $name = [System.Text.Encoding]::ASCII.GetString($Image.Bytes, $from, [Array]::IndexOf($Image.Bytes, [byte]0, $from) - $from)
            $number = [BitConverter]::ToUInt16($Image.Bytes, (Get-Offset $Image ($numbers + 2 * $i)))
            $target = Get-Name $Image ([BitConverter]::ToInt32($Image.Bytes, (Get-Offset $Image ($functions + 4 * $number))))
            $exports += if ($target -ceq $name) { $name } else { "$name for $target" }
        }
    }
    "starts at $(if ($Image.Entry) { Get-Name $Image $Image.Entry } else { 'nothing' }), subsystem $($Image.Subsystem), exports $(if ($exports) { $exports } else { 'nothing' })"
}

# Reads everything in one finished file with LP64 code. $Code has all its functions, apart from the stubs, $Data the sections of the
# same objects, and $Names the functions to print. All others may have no handler. $Types has the names of the types that the code
# describes.
function Read-Module($Image, $Code, $Data, [string[]] $Names, [string[]] $Types, [string] $Title, [string] $Prefix) {
    $script:wrong = @()
    Test-Corrected $Image
    Test-Data $Image $Data
    $read = Read-FunctionTable $Image
    $missing = @(Get-Missing $Image $read.Functions $Code)
    if ($missing) { $script:wrong += "without tables: $missing" }
    $known = @{}; $lines = @{}
    foreach ($function in $Code.Values) {
        if (-not $Image.Addresses.ContainsKey($function.Name)) { $script:wrong += "no address of $($function.Name)"; continue }
        $begin = $Image.Addresses[$function.Name]
        $known[$begin] = $true
        Test-Listing $Image $function
        $lines[$function.Name] = if ($read.Functions.ContainsKey($begin)) { Read-Function $Image $begin $read.Functions[$begin][0] $read.Functions[$begin][1] $function } else { 'not in the table' }
        if ($Names -cnotcontains $function.Name -and 'no handler', 'not in the table' -cnotcontains $lines[$function.Name]) { $script:wrong += "$($function.Name) has a handler" }
    }
    Test-Removed $Image $read $Code $lines
    foreach ($begin in $read.Functions.Keys) { if (-not $known.ContainsKey($begin)) { $script:wrong += "an entry for other code, $(Get-Name $Image $begin)" } }
    $state = if ($script:wrong) { ($script:wrong | Sort-Object) -join '; ' } else { 'table sorted, all functions that need an entry, places and unwind codes agree with the code' }
    "A6 ${Title}: $state, $($read.Removed.Count) $(if ($read.Removed.Count -eq 1) { 'entry' } else { 'entries' }) for a removed function"
    "A6 $Title $(Read-Start $Image)"
    foreach ($name in $Names) { "A6 $Prefix${name}: $($lines[$name])" }
    foreach ($name in $Types) { "A6 ${Prefix}type ${name}: $(Read-Type $Image $name)" }
}

# The names of the types that these objects describe.
function Get-Types($Defined, [string[]] $Names) {
    [string[]] $types = @($Names | ForEach-Object { $Defined[$_] } | Where-Object { $_ -cmatch '^_ZTI' } | Select-Object -Unique)
    [Array]::Sort($types, [StringComparer]::Ordinal)
    $types
}

# --- The results, in the order of expected.txt.
function Get-Results([string] $Level) {
    $folder = "$work\$Level"
    $number = 0
    foreach ($option in $models.Keys) {
        $number++
        $macros = Get-Content -LiteralPath "$work\macros$number.txt" -Raw
        $value = @{}
        foreach ($name in '__SIZEOF_LONG__', '__cpp_exceptions', '__SEH__') { $value[$name] = if ($macros -cmatch "(?m)^#define $name (\S+)") { $Matches[1] -replace 'L$' } else { 'no' } }
        $handlers = @(Select-String -LiteralPath "$work\model$number.txt" -Pattern 'Handler: (\w+)' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -Unique)
        "A1 option ${option}: long $($value['__SIZEOF_LONG__']), exceptions $($value['__cpp_exceptions']), __SEH__ $($value['__SEH__']), personality $handlers"
    }
    $number = 0
    foreach ($case in $refused.Keys) {
        $number++
        $words = Get-Content -LiteralPath "$work\refused$number.txt" -Raw
        $result = if ($words -match 'error: (.*)' -and $words -notmatch 'exit code 0') { "refused, $($Matches[1].Trim())" } else { 'accepted' }
        "A3 ${case}: $result"
    }

    $missing = @{}; $defined = @{}
    foreach ($line in Get-Content -LiteralPath "$folder\names.txt") {
        if ($line -notmatch '^(\w+)\.obj: +([0-9a-f]*) +(\w) (\S+)$') { throw "names.txt: $line" }
        $table = if ($Matches[3] -ceq 'U') { $missing } else { $defined }
        $table[$Matches[1]] = @($table[$Matches[1]]) + $Matches[4]
    }
    $objects = @{}
    foreach ($part in (Get-Content -LiteralPath "$folder\objects.txt" -Raw) -split '(?m)^(?=File: )') {
        if ($part -match '^File: (\w+)\.obj') { $objects[$Matches[1]] = $part }
    }
    $number = 0
    foreach ($case in 'start', 'start_freestanding') {
        $section = if ($objects[$case] -cmatch 'Name: (\.ctors|\.CRT\$\w+|\.init_array)') { $Matches[1] } else { 'none' }
        $main = if ($defined[$case] -ccontains 'main') { if ($missing[$case] -ccontains '__main') { 'calls __main' } else { 'does not call __main' } } else { 'no main' }
        "A4 main$(if ($case -ne 'start') { ' with -ffreestanding' }): section $section, $main"
    }
    foreach ($feature in $features) {
        # Without what the test itself defines.
        [string[]] $names = @($missing[$feature] | Where-Object { $_ -and $defined['helpers'] -cnotcontains $_ })
        [Array]::Sort($names, [StringComparer]::Ordinal)
        "A5 ${feature}: $(if ($names) { $names } else { 'nothing' })"
    }

    $refusing = @($features + $inline | Where-Object { (Get-Content -LiteralPath "$folder\alone_$_.txt" -Raw) -cmatch 'LNK1143(?s:.*)refused' })
    $other = @($features + $inline | Where-Object { $refusing -cnotcontains $_ -and (Get-Content -LiteralPath "$folder\alone_$_.txt" -Raw) -cnotmatch 'accepted' })
    "A6 link.exe refuses with LNK1143: $refusing$(if ($other) { ", and for another reason: $other" })"

    $listing = Read-Listing "$folder\code.txt"
    $code = Join-Listing $listing ($features + $inline + 'helpers', 'start')
    $contents = Read-Data "$folder\data.txt"
    $script:wrong = @()
    $silent = Read-Image "$folder\silent.exe"
    $missing = Get-Missing $silent (Read-FunctionTable $silent).Functions $code
    "A6 lld-link: no warning, but without tables: $missing$(if ($script:wrong) { "; $($script:wrong -join '; ')" })"

    $script:encodings = @(); $script:types_read = 0; $script:not_corrected = 0
    $image = Read-Image "$folder\tables.exe"
    "A6 imported DLLs: $(if ($image.Directories[1][1]) { 'some' } else { 'none' })"
    Read-Module $image $code ($features + $inline + 'helpers', 'start', 'application_layout', 'default_layout' | ForEach-Object { $contents[$_] }) ($features + '_Z7in_bothi', '_Z6in_onei', '_Z6in_twoi') (Get-Types $defined ($features + $inline + 'helpers', 'start')) 'tables.exe' ''
    $libraries = @{}
    foreach ($module in 'first', 'second') {
        $library = Read-Image "$folder\$module.dll"
        $libraries[$module] = $library
        # With optimization, one of the two is a part of the other.
        Read-Module $library (Join-Listing $listing $module, 'helpers') ($module, 'helpers' | ForEach-Object { $contents[$_] }) @('types', '_ZL6hiddenv' | Where-Object { $listing[$module].ContainsKey($_) }) (Get-Types $defined $module) "$module.dll" "$module.dll "
    }
    # This file has no C++ code of the test, so its handlers are those of Microsoft. They are not read.
    $windows = Read-Image "$folder\windows.dll"
    $script:wrong = @()
    $read = Read-FunctionTable $windows
    if (-not $read.Functions.Count) { $script:wrong += 'no function table' }
    if ($read.Removed.Count) { $script:wrong += 'an entry at address 0' }
    "A6 windows.dll: $(if ($script:wrong) { $script:wrong -join '; ' } else { 'table sorted' })"
    $kinds = @($script:encodings | Select-Object -Unique)
    $good = 'landing pads 0xFF, types 0x00, calls 0x01', 'landing pads 0xFF, types 0xFF, calls 0x01'
    "A6 encodings: $(if ($kinds.Count -and -not ($kinds | Where-Object { $good -cnotcontains $_ })) { 'landing pads omitted, types 0x00 or omitted, calls 0x01' } else { $kinds -join '; ' })"
    "A6 type addresses: $(if ($script:types_read -eq 0) { 'none read' } elseif ($script:not_corrected) { 'not all are corrected' } else { 'all are corrected when the file is loaded' })"

    $layouts = [ordered] @{ 'LP64 side' = 'application_layout'; 'Windows side' = 'backend_layout'; 'LP64 side without -fseh-exceptions' = 'default_layout' }
    foreach ($side in $layouts.Keys) {
        $file = if ($side -eq 'Windows side') { $windows } else { $image }
        $offset = Get-Offset $file $file.Addresses[$layouts[$side]]
        "A7 ${side}: $(0..11 | ForEach-Object { [BitConverter]::ToUInt32($file.Bytes, $offset + 4 * $_) })"
    }
    $directory = $windows.Directories[9][0]
    if ($directory) {
        $offset = Get-Offset $windows $directory
        $length = [BitConverter]::ToUInt64($windows.Bytes, $offset + 8) - [BitConverter]::ToUInt64($windows.Bytes, $offset) + [BitConverter]::ToUInt32($windows.Bytes, $offset + 32)
        # The start code of MSVC adds some bytes of its own.
        "A8 thread-local storage: a directory, $(if ($length -ge 16) { 'room for the 16 bytes' } else { "only $length bytes" })"
    } else { 'A8 thread-local storage: no directory' }

    foreach ($module in 'first', 'second') {
        $library = $libraries[$module]
        $found = foreach ($type in 'Shared', 'Private', 'Local') {
            $name = @($defined[$module] | Where-Object { $_ -cmatch "^_ZTS.*$type" })
            if ($name.Count -ne 1) { "$type found $($name.Count) times"; continue }
            $storage = if ($objects[$module] -cmatch "(?s)Name: $([regex]::Escape($name[0]))\r?\n.*?StorageClass: (\w+)") { $Matches[1] } else { 'unknown' }
            "$type $(Get-Text $library $name[0]) $(@{ External = 'common'; Static = 'private'; unknown = 'unknown' }[$storage])"
        }
        "A9 $module.dll: $($found -join ', ')"
    }
}

$failures = 0
foreach ($level in 'O0', 'O2') {
    # A line that starts with a level in brackets is only for this level.
    $expected = @(Get-Content -LiteralPath "$PSScriptRoot\expected.txt" | Where-Object { $_ -notmatch '^\[(O\d)\] ' -or $Matches[1] -eq $level } | ForEach-Object { $_ -replace '^\[O\d\] ' })
    try { $results = @(Get-Results $level) } catch { "FAILED: ${level}: $($_.Exception.Message)"; exit 1 }
    Set-Content -LiteralPath "$work\$level.txt" -Encoding Ascii -Value $results
    ''
    "--- $level"
    # The operators of PowerShell 7 ignore control characters, so they do not decide here.
    if ([string]::Equals($results -join "`n", $expected -join "`n")) {
        if ($level -eq 'O0') { $results } else { 'the same lines' }
        continue
    }
    $failures++
    for ($i = 0; $i -lt [Math]::Max($results.Count, $expected.Count); $i++) {
        $is = if ($i -lt $results.Count) { $results[$i] } else { '(no line)' }
        $was = if ($i -lt $expected.Count) { $expected[$i] } else { '(no line)' }
        if ([string]::Equals($is, $was)) { $is } else { "expected: $was"; "found:    $is" }
    }
}
''
if ($failures) { "FAILED: the results of $failures of 2 levels differ from expected.txt"; exit 1 }
'PASSED'
exit 0
