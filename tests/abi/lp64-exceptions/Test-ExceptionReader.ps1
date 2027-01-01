<#
.SYNOPSIS
  Checks Read-ExceptionTables.ps1: it has to pass as it is, and to reject broken copies for the right reason.
.DESCRIPTION
  Each copy has one defect, in the code, in the options or in a finished file. Nothing that is built is started. Everything is
  written to -WorkDirectory, which must not exist yet and stays afterwards. Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-ExceptionReader.ps1 -WorkDirectory $env:TEMP\pif-lp64-exceptions-check
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$reader = 'Read-ExceptionTables.ps1'
$both = 'FAILED: the results of 2 of 2 levels differ from expected.txt'
$found = 'found:    '
$good = 'table sorted, all functions that need an entry, places and unwind codes agree with the code'
# These change a finished file after it was read from the disk. The commands can use $bytes, $entry (the entry of the function in
# the function table), $data (its unwind data) and $at (behind the unwind codes: the handler, and then the data for exceptions).
$program = '    $image = Read-Image "$folder\tables.exe"
'
$library = '        $library = Read-Image "$folder\$module.dll"
'
$windows = '    $windows = Read-Image "$folder\windows.dll"
'
$block = '    $end = $at + $size
'
# The first instruction of a function that uses one name uses another one instead.
function Get-NameDamage([string] $Function, [string] $From, [string] $To, [string] $Read = $program, [string] $If = '$true') {
    $file = [regex]::Match($Read, '\$\w+').Value
    Get-Damage $Read $Function ('$from = FILE.Addresses["FUNCTION"]; $place = Get-Offset FILE $from; $from -= $place
        while ($place + 4 + $from + [BitConverter]::ToInt32($bytes, $place) -ne FILE.Addresses["FROM"]) { $place++ }
        [BitConverter]::GetBytes([int](FILE.Addresses["TO"] - $from - $place - 4)).CopyTo($bytes, $place)'.Replace('FILE', $file).Replace('FUNCTION', $Function).Replace('FROM', $From).Replace('TO', $To)) $If
}
# This one changes tables.exe before the addresses to correct are read. $fix is the first block of them, $types the address of the
# last entry in the list of types of the function.
$addresses = "    `$image.Corrected = New-Object 'System.Collections.Generic.HashSet[int]'
"
function Get-Damage([string] $Read, [string] $Function, [string] $Commands, [string] $If = '$true') {
    $file = [regex]::Match($Read, '\$\w+').Value
    $change = @($Read, ($Read + @"
    if ($If) {
        `$bytes = $file.Bytes; `$entry = Get-Offset $file $file.Directories[3][0]
        while ([BitConverter]::ToInt32(`$bytes, `$entry) -ne $file.Addresses['$Function']) { `$entry += 12 }
        `$data = Get-Offset $file ([BitConverter]::ToInt32(`$bytes, `$entry + 8)); `$at = `$data + 4 + 2 * ((`$bytes[`$data + 2] + 1) -band -2)
        $Commands
    }

"@))
    # A list with this one pair in it.
    , (, $change)
}
function Get-TableDamage([string] $File, [string] $Commands) { $Commands.Replace('$first', "(Get-Offset $File $File.Directories[3][0])") }
function Get-AddressDamage([string] $Function, [string] $Commands) {
    Get-Damage $addresses $Function ('$fix = Get-Offset $image $image.Directories[5][0]; $types = [BitConverter]::ToInt32($bytes, $entry + 8) + $at - $data + $bytes[$at + 6] - 1; ' + $Commands) '$Path -like "*tables.exe"'
}
# One more address to correct, behind the last one.
$add = '$long = [BitConverter]::ToInt32($bytes, $fix + 4); [BitConverter]::GetBytes([int]($long + 4)).CopyTo($bytes, $fix + 4); $image.Directories[5][1] += 4
        [BitConverter]::GetBytes([uint16](0xA000 + $place - [BitConverter]::ToInt32($bytes, $fix))).CopyTo($bytes, $fix + $long); '
# Last: the last line, where * stands for anything. Line: all of these lines have to be there. Count: and the first of them, or the
# line of Like, so many times. Change: pairs of the text to replace, which has to be there exactly once, and the new text.
$cases = @(
    @{ Name = 'unchanged'; File = ''; Change = @(); Last = 'PASSED'; Line = 'the same lines' }

    # The options.
    @{ Name = 'long-of-4-bytes'; File = $reader; Last = $both; Line = "${found}A7 LP64 side: 4 64 16 0 8 144 16 40 80 16 8 8"
        Change = @(, @('x86_64-pc-windows-cygnus', 'x86_64-pc-windows-gnu')) }
    @{ Name = 'default-model'; File = $reader; Last = 'FAILED: build'; Line = 'lld-link: error: undefined symbol: __gxx_personality_v0'
        Change = @(, @("`$model = '-fseh-exceptions'", "`$model = ''")) }
    @{ Name = 'no-unwind-tables'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: without tables: __clang_call_terminate, 1 entry for a removed function", "${found}A6 first.dll: without tables: __clang_call_terminate, 0 entries for a removed function"
        Change = @(, @(' -fasynchronous-unwind-tables', '')) }
    @{ Name = 'linked-without-the-option'; File = $reader; Last = $both
        Count = 2; Line = "${found}A6 tables.exe: the ends of the list of constructors; without tables: _Z6in_onei _Z6in_twoi _Z7in_bothi __clang_call_terminate, 0 entries for a removed function"
        Change = @(, @('lld-link.exe" -lldmingw /WX $linked', 'lld-link.exe" /WX $linked')) }

    # The code.
    @{ Name = 'another-type'; File = 'features.cpp'; Last = $both; Like = "${found}A6 catch_pointer: __gxx_personality_seh0: outside > catch _ZTIP4Base _ZTIPKc (*"
        Change = @(, @('catch (const Base *base)', 'catch (Base *base)')) }
    @{ Name = 'another-order'; File = 'features.cpp'; Last = $both; Like = "${found}A6 catch_order: __gxx_personality_seh0: outside > catch _ZTIi _ZTI6Single _ZTI4Base any (*"
        Change = @(@('    catch (int value) { return value; }
    catch (...)', '    catch (...)'), @('    catch (Single &single)', '    catch (int value) { return value; }
    catch (Single &single)')) }
    @{ Name = 'no-destructor'; File = 'features.cpp'; Last = $both; Line = "${found}A6 cleanup: no handler", "${found}A5 cleanup: nothing"
        Change = @(, @('    Guard guard;
    outside(9);', '    outside(9);')) }
    @{ Name = 'without-noexcept'; File = 'features.cpp'; Last = $both; Line = "${found}A6 no_throw: no handler", "${found}A6 link.exe refuses with LNK1143: rethrow inline_one inline_two"
        Change = @(, @('no_throw() noexcept', 'no_throw()')) }
    @{ Name = 'no-constructor'; File = 'start.cpp'; Last = $both; Line = "${found}A4 main: section none, calls __main"
        Change = @(@('Guard global_guard;', ''), @('global_guard.n', '0')) }
    @{ Name = 'no-copy-to-remove'; File = 'inline.cpp'; Last = $both; Line = "${found}A6 tables.exe: $good, 0 entries for a removed function"
        Change = @(, @('{ in_both, in_two }', '{ in_two }')) }
    # Then the entry for the removed copy covers code of other functions.
    @{ Name = 'large-copy-to-remove'; File = 'inline.cpp'; Last = $both; Line = "${found}A6 tables.exe: the entry at address 0 covers code, 0 entries for a removed function"
        Change = @(, @('    try { outside(value); } catch (int caught)', "    try { $('outside(value); outside(value + 1); ' * 400)} catch (int caught)")) }
    @{ Name = 'accepted-thread-local'; File = 'threadlocal.cpp'; Last = $both; Line = "${found}A3 C++, no option: accepted"
        Change = @(, @('
thread_local int', '
int')) }
    @{ Name = 'private-type-is-common'; File = 'types.cpp'; Last = $both
        Line = "${found}A9 first.dll: Shared 6Shared common, Private 7Private common, Local ZL6hiddenvE5Local private"
        Change = @(, @('namespace {
struct Private { long n[FILE_NUMBER]; };
}', 'struct Private { long n[FILE_NUMBER]; };')) }
    @{ Name = 'another-layout'; File = 'layout.c'; Last = $both; Line = "${found}A7 Windows side: 4 32 16 0 8 112 16 40 80 16 8 8"
        Change = @(, @('uint64_t private_[6]', 'uint64_t private_[2]')) }
    @{ Name = 'no-thread-storage'; File = 'thread.c'; Last = $both; Line = "${found}A8 thread-local storage: no directory"
        Change = @(, @('static __declspec(thread) struct', 'static struct')) }

    # The handler of each call in the finished file. The first one moves the catch of catch_int from the call in the try block to
    # the calls behind it.
    @{ Name = 'catch-at-another-call'; File = $reader; Last = $both; Like = "${found}A6 catch_int: __gxx_personality_seh0: outside passes, __cxa_begin_catch > catch _ZTIi (*"
        Change = Get-Damage $program 'catch_int' '$bytes[$at + 15], $bytes[$at + 16] = $bytes[$at + 11], $bytes[$at + 12]; $bytes[$at + 11] = $bytes[$at + 12] = 0' }
    @{ Name = 'call-without-its-destructor'; File = $reader; Last = $both; Like = "${found}A6 cleanup: __gxx_personality_seh0: _ZN5GuardC1Ev passes, outside passes, *"
        Change = Get-Damage $program 'cleanup' '$at += 8; while ($bytes[$at + 2] -eq 0) { $at += 4 }; $bytes[$at + 2] = 0' }
    @{ Name = 'landing-pads-exchanged'; File = $reader; Last = $both
        Like = "${found}A6 rethrow: __gxx_personality_seh0: outside > catch any (__cxa_end_catch), __cxa_begin_catch passes, __cxa_rethrow > cleanup (__cxa_begin_catch), *"
        Change = Get-Damage $program 'rethrow' '$bytes[$at + 11], $bytes[$at + 19] = $bytes[$at + 19], $bytes[$at + 11]' }
    @{ Name = 'landing-pad-too-late'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: a landing pad of catch_int, 1 entry for a removed function"
        Change = Get-Damage $program 'catch_int' '$bytes[$at + 11] += 3' }
    @{ Name = 'range-ends-in-an-instruction'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: a range of calls of catch_int; a range of calls of catch_int, 1 entry for a removed function"
        Change = Get-Damage $program 'catch_int' '$bytes[$at + 10]++; $bytes[$at + 13]++; $bytes[$at + 14]--' }
    @{ Name = 'endless-list-of-types'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: an endless list of types in catch_int, 1 entry for a removed function"
        Change = Get-Damage $program 'catch_int' '$bytes[$at + 9 + $bytes[$at + 8] + 1] = 0x7F' }
    @{ Name = 'list-behind-the-lists'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the place of the lists of types of rethrow, 1 entry for a removed function"
        Change = Get-Damage $program 'rethrow' '$bytes[$at + 20] = 8' }
    @{ Name = 'types-one-byte-off'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the place of the types of catch_all, 1 entry for a removed function"
        Change = Get-Damage $program 'catch_all' '$bytes[$at + 6]--' }
    @{ Name = 'another-handler'; File = $reader; Last = $both; Like = "${found}A6 catch_int: _Unwind_Resume: outside > catch _ZTIi (*"
        Change = Get-Damage $program 'catch_int' '[BitConverter]::GetBytes([int]$image.Addresses["_Unwind_Resume"]).CopyTo($bytes, $at)' }
    @{ Name = 'type-not-corrected'; File = $reader; Last = $both; Line = "${found}A6 type addresses: not all are corrected"
        Change = Get-Damage $program 'catch_int' '$from = [BitConverter]::ToInt32($bytes, $entry + 8); [void] $image.Corrected.RemoveWhere({ $args[0] -gt $from -and $args[0] -lt $from + 64 })' }
    @{ Name = 'another-encoding'; File = $reader; Last = $both; Like = "${found}A6 encodings: *landing pads 0xFF, types 0x1B, calls 0x01*"
        Change = Get-Damage $program 'catch_int' '$bytes[$at + 5] = 0x1B' }

    # The function table and the unwind codes.
    @{ Name = 'table-not-sorted'; File = $reader; Last = $both; Like = "${found}A6 tables.exe: *the order of the entry of *"
        Change = Get-Damage $program 'catch_int' '$copy = $bytes[$entry..($entry + 11)]; [Array]::Copy($bytes, $entry + 12, $bytes, $entry, 12); $copy.CopyTo($bytes, $entry + 12)' }
    @{ Name = 'entry-of-one-byte'; File = $reader; Last = $both; Like = "${found}A6 tables.exe: the entry of plain covers 1 bytes, its code has *, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' '[BitConverter]::GetBytes([int]($image.Addresses["plain"] + 1)).CopyTo($bytes, $entry + 4)' }
    # The last instruction is a call, and Windows would look for the address behind it.
    @{ Name = 'entry-ends-with-the-last-call'; File = $reader; Last = $both; Like = "${found}A6 tables.exe: the entry of throw_int covers *, 1 entry for a removed function"
        Change = Get-Damage $program 'throw_int' '$bytes[$entry + 4]--' }
    @{ Name = 'removed-entry-ends-before-0'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the entry at address 0 ends before it starts, 0 entries for a removed function"
        Change = Get-Damage $program 'plain' (Get-TableDamage '$image' '[BitConverter]::GetBytes([int]-5).CopyTo($bytes, $first + 4)') }
    @{ Name = 'removed-entry-of-another-length'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the entry at address 0 with 2000 bytes fits no function that had two copies, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' (Get-TableDamage '$image' '[BitConverter]::GetBytes([int]2000).CopyTo($bytes, $first + 4)') }
    @{ Name = 'removed-entry-without-data'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the address of the unwind data in the entry at address 0, 0 entries for a removed function"
        Change = Get-Damage $program 'plain' (Get-TableDamage '$image' '[BitConverter]::GetBytes([int]0).CopyTo($bytes, $first + 8)') }
    @{ Name = 'removed-entry-behind-a-function'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the order of the entry at address 0, 0 entries for a removed function"
        Change = Get-Damage $program 'plain' (Get-TableDamage '$image' '$entry = $first; $copy = $bytes[$entry..($entry + 11)]; [Array]::Copy($bytes, $entry + 12, $bytes, $entry, 12); $copy.CopyTo($bytes, $entry + 12)') }
    @{ Name = 'removed-entry-with-other-data'; File = $reader; Last = $both; Like = "${found}A6 tables.exe: the entry at address 0 with * bytes fits no function that had two copies, 1 entry for a removed function"
        Change = Get-Damage $program 'throw_int' (Get-TableDamage '$image' '[Array]::Copy($bytes, $entry + 8, $bytes, $first + 8, 4)') }
    # A function with the same start and the same length, but with another type.
    @{ Name = 'removed-entry-with-another-type'; File = $reader; Last = $both; Like = "${found}A6 tables.exe: *the entry at address 0 with * bytes fits no function that had two copies*"
        Change = Get-Damage $program '_Z6in_twoi' (Get-TableDamage '$image' '[Array]::Copy($bytes, $entry + 8, $bytes, $first + 8, 4)') }
    @{ Name = 'another-stack-size'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the unwind codes of plain: 4 allocate 48, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' '$bytes[$data + 5] += 16' }
    @{ Name = 'another-saved-register'; File = $reader; Last = $both; Like = "${found}A6 tables.exe: the unwind codes of main: 1 push rbx, 5 allocate *"
        Change = Get-Damage $program 'main' '$codes = $bytes[$data + 2]; $bytes[$data + 4 + 2 * $codes - 1] = 0x30' }
    @{ Name = 'other-code-in-the-file'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: other code in plain, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' '$bytes[(Get-Offset $image $image.Addresses["plain"]) + 3]++' }

    # The addresses in the code, which the linker fills in. The first two throw a right object and call it a long.
    @{ Name = 'throws-int-as-long'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: throw_int uses _ZTIl instead of _ZTIi, 1 entry for a removed function"
        Change = Get-NameDamage 'throw_int' '_ZTIi' '_ZTIl' }
    @{ Name = 'throws-class-as-long'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: throw_class uses _ZTIl instead of _ZTI6Thrown, 1 entry for a removed function"
        Change = Get-NameDamage 'throw_class' '_ZTI6Thrown' '_ZTIl' }
    @{ Name = 'throws-with-another-destructor'; File = $reader; Last = $both; Count = 2; Like = "${found}A6 tables.exe: throw_class uses _ZN5GuardD?Ev instead of _ZN6ThrownD1Ev, 1 entry for a removed function"
        Change = Get-NameDamage 'throw_class' '_ZN6ThrownD1Ev' '_ZN5GuardD1Ev' }
    @{ Name = 'another-guard'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: local_static uses _ZL7counter instead of _ZZ12local_staticE5guard, 1 entry for a removed function"
        Change = Get-NameDamage 'local_static' '_ZZ12local_staticE5guard' '_ZL7counter' }
    @{ Name = 'calls-another-function'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: throw_int uses __cxa_rethrow instead of __cxa_throw, 1 entry for a removed function"
        Change = Get-NameDamage 'throw_int' '__cxa_throw' '__cxa_rethrow' }
    @{ Name = 'second-dll-calls-another-function'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 second.dll: types uses __cxa_end_catch instead of __cxa_begin_catch, 0 entries for a removed function", "A6 first.dll: $good, 0 entries for a removed function"
        Change = Get-NameDamage 'types' '__cxa_begin_catch' '__cxa_end_catch' $library '$module -eq "second"' }

    # Two objects have a private variable with this name. Then the map does not say which one is meant.
    @{ Name = 'two-private-variables'; File = 'start.cpp'; Last = $both; Count = 2; Like = "${found}A6 tables.exe: *uses _ZL7counter, and there are two of them*"
        Change = @(, @('Guard global_guard;', 'Guard global_guard; static volatile int counter; extern "C" void count() { counter = 1; }')) }

    # The data, the start and the exports.
    @{ Name = 'another-constructor'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: the constructors __dtor_global_guard instead of _GLOBAL__sub_I_start.cpp, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' '[BitConverter]::GetBytes([uint64]($image.Base + $image.Addresses["__dtor_global_guard"])).CopyTo($bytes, (Get-Offset $image $image.Constructors[0]))' }
    @{ Name = 'constructors-without-an-end'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: the ends of the list of constructors, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' '$bytes[(Get-Offset $image $image.Constructors[0]) + 8] = 1' }
    @{ Name = 'another-function-in-the-data'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: inline_one uses _Z6in_onei instead of _Z7in_bothi, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' '[Array]::Copy($bytes, (Get-Offset $image $image.Addresses["inline_one"]), $bytes, (Get-Offset $image $image.Addresses["inline_one"]) + 8, 8)' }
    @{ Name = 'other-data-in-the-file'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe: other data in application_layout, 1 entry for a removed function"
        Change = Get-Damage $program 'plain' '$bytes[(Get-Offset $image $image.Addresses["application_layout"]) + 4]++' }
    @{ Name = 'another-start'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 tables.exe starts at __main, subsystem 3, exports nothing"
        Change = @(, @('    $optional = $pe + 24
', '    $optional = $pe + 24; if ($Path -like "*tables.exe") { $bytes[$pe + 40] = $bytes[$pe + 40] + 16 }
')) }
    @{ Name = 'first-dll-exports-another-function'; File = $reader; Last = $both; Count = 2; Line = "${found}A6 first.dll starts at nothing, subsystem 2, exports types for outside", 'A6 second.dll starts at nothing, subsystem 2, exports types'
        Change = Get-Damage $library 'types' 'if ($module -eq "first") { [BitConverter]::GetBytes([int]$library.Addresses["outside"]).CopyTo($bytes, (Get-Offset $library ([BitConverter]::ToInt32($bytes, (Get-Offset $library $library.Directories[0][0]) + 28)))) }' }

    # The DLLs. In each of these, only one of them is changed.
    @{ Name = 'first-dll-without-a-table'; File = $reader; Last = $both; Line = "A6 second.dll: $good, 0 entries for a removed function"; Like = "${found}A6 first.dll: without tables: *types*, 0 entries for a removed function"
        Change = Get-Damage $library 'types' 'if ($module -eq "first") { $library.Directories[3] = @(0, 0) }' }
    @{ Name = 'second-dll-with-another-handler'; File = $reader; Last = $both; Line = "A6 second.dll: $good, 0 entries for a removed function"; Like = "${found}A6 second.dll types: _Unwind_Resume: *"
        Change = Get-Damage $library 'types' 'if ($module -eq "second") { [BitConverter]::GetBytes([int]$library.Addresses["_Unwind_Resume"]).CopyTo($bytes, $at) }' }
    @{ Name = 'windows-dll-not-sorted'; File = $reader; Last = $both; Like = "${found}A6 windows.dll: the order of the entry of *"
        Change = @(, @($windows, ($windows + '    $bytes = $windows.Bytes; $entry = Get-Offset $windows $windows.Directories[3][0]
    $copy = $bytes[$entry..($entry + 11)]; [Array]::Copy($bytes, $entry + 12, $bytes, $entry, 12); $copy.CopyTo($bytes, $entry + 12)
'))) }

    # The types.
    @{ Name = 'another-base-of-a-type'; File = $reader; Last = $both; Line = "${found}A6 type _ZTI6Single: one base, named 6Single, base _ZTI6Thrown"
        Change = Get-Damage $program 'plain' '[BitConverter]::GetBytes([uint64]($image.Base + $image.Addresses["_ZTI6Thrown"])).CopyTo($bytes, (Get-Offset $image $image.Addresses["_ZTI6Single"]) + 16)' }
    @{ Name = 'another-place-of-a-base'; File = $reader; Last = $both; Line = "${found}A6 type _ZTI7Virtual: bases, named 7Virtual, flags 0, base _ZTI4Base public 0"
        Change = Get-Damage $program 'plain' '[BitConverter]::GetBytes([int64]2).CopyTo($bytes, (Get-Offset $image $image.Addresses["_ZTI7Virtual"]) + 32)' }
    @{ Name = 'another-name-of-a-type'; File = $reader; Last = $both; Line = "${found}A6 type _ZTI6Thrown: class, named _ZTS4Base"
        Change = Get-Damage $program 'plain' '[BitConverter]::GetBytes([uint64]($image.Base + $image.Addresses["_ZTS4Base"])).CopyTo($bytes, (Get-Offset $image $image.Addresses["_ZTI6Thrown"]) + 8)' }
    # The operators of PowerShell 7 would take the longer name for the same one.
    @{ Name = 'name-without-its-end'; File = $reader; Last = 'FAILED: O0: the text of _ZTS4Base has a character that no name can have'
        Change = Get-Damage $program 'plain' '$bytes[(Get-Offset $image $image.Addresses["_ZTS4Base"]) + 5] = 1' }
    @{ Name = 'control-character-in-a-line'; File = 'expected.txt'; Last = $both; Line = "${found}A6 imported DLLs: none"; Change = @(, @('A6 imported DLLs: none', "A6 imported DLLs: none$([char]1)")) }
    @{ Name = 'second-dll-with-another-kind-of-type'; File = $reader; Last = $both; Line = 'A6 first.dll type _ZTI6Shared: class, named 6Shared'; Like = "${found}A6 second.dll type _ZTI6Shared: pointer, named 6Shared, *"
        Change = Get-Damage $library 'types' 'if ($module -eq "second") { [BitConverter]::GetBytes([uint64]($library.Base + 16 + $library.Addresses["_ZTVN10__cxxabiv119__pointer_type_infoE"])).CopyTo($bytes, (Get-Offset $library $library.Addresses["_ZTI6Shared"])) }' }

    # The addresses that Windows corrects when it loads the file at another place.
    @{ Name = 'catch-all-corrected'; File = $reader; Last = 'FAILED: O0: no address to correct at 0x*'; Change = Get-AddressDamage 'catch_all' ('$place = $types; ' + $add) }
    @{ Name = 'type-corrected-twice'; File = $reader; Last = 'FAILED: O0: the address at 0x* is corrected twice'; Change = Get-AddressDamage 'catch_int' ('$place = $types; ' + $add) }
    @{ Name = 'corrected-addresses-overlap'; File = $reader; Last = 'FAILED: O0: the corrected addresses at 0x* and 0x* overlap'; Change = Get-AddressDamage 'catch_int' ('$place = $types + 7; ' + $add) }
    @{ Name = 'type-record-not-corrected'; File = $reader; Last = $both; Line = "${found}A6 tables.exe: the address at 0x2000 is not corrected, 1 entry for a removed function"
        Change = Get-AddressDamage 'catch_int' '$bytes[$fix + 9] = 0' }
    @{ Name = 'corrected-address-of-4-bytes'; File = $reader; Last = 'FAILED: O0: a corrected address of kind 3'; Change = Get-AddressDamage 'catch_int' '$bytes[$fix + 9] = 0x30' }
    @{ Name = 'block-inside-a-page'; File = $reader; Last = 'FAILED: O0: a block of corrected addresses is for the place 0x2001'; Change = Get-AddressDamage 'catch_int' '$bytes[$fix]++' }
    @{ Name = 'only-at-one-place'; File = $reader; Last = 'FAILED: O0: * cannot be loaded at another place'
        Change = @(, @('    $optional = $pe + 24
', '    $optional = $pe + 24; $bytes[$pe + 22] = $bytes[$pe + 22] -bor 1
')) }

    # A wrong length of a block must not stop the reader at one place.
    @{ Name = 'block-of-length-0'; File = $reader; Last = 'FAILED: O0: a block of corrected addresses has the length 0'; Line = 'FAILED: O0: a block of corrected addresses has the length 0'
        Change = @(, @($block, ($block + '    if ($size) { [BitConverter]::GetBytes([int]0).CopyTo($bytes, (Get-Offset $image $at) + 4) }
'))) }
    @{ Name = 'block-longer-than-its-table'; File = $reader; Last = 'FAILED: O0: a block of corrected addresses has the length 4096'; Line = 'FAILED: O0: a block of corrected addresses has the length 4096'
        Change = @(, @($block, ($block + '    if ($size) { [BitConverter]::GetBytes([int]4096).CopyTo($bytes, (Get-Offset $image $at) + 4) }
'))) }

    # The expected lines and the build.
    @{ Name = 'missing-line'; File = 'expected.txt'; Last = $both; Line = "${found}A6 imported DLLs: none"; Change = @(, @("A6 imported DLLs: none`n", '')) }
    @{ Name = 'line-for-the-other-level'; File = 'expected.txt'; Last = 'FAILED: the results of 1 of 2 levels differ from expected.txt'; Line = 'the same lines'
        Change = @(, @('[O0] A5 catch_int: _Unwind_Resume ', '[O0] A5 catch_int: ')) }
    @{ Name = 'does-not-compile'; File = 'helpers.cpp'; Last = 'FAILED: build'; Line = 'FAILED: build'; Change = @(, @('counter + value;', 'counter + valu;')) }
)
foreach ($case in $cases) {
    $folder = New-Item -ItemType Directory -Path "$work\$($case.Name)"
    Get-ChildItem -LiteralPath $PSScriptRoot -File | Copy-Item -Destination $folder
    foreach ($pair in $case.Change) {
        $path = "$folder\$($case.File)"
        $old, $new = $pair -creplace "`r`n", "`n"
        $text = [IO.File]::ReadAllText($path).Replace("`r`n", "`n")
        if ($text.Split([string]$old).Count -ne 2) { throw "$($case.Name): the text to change is not there exactly once" }
        [IO.File]::WriteAllText($path, $text.Replace($old, $new))
    }
}

# The compiler environment is the same for all copies, so it is set up once.
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vcvars = Join-Path (& $vswhere -latest -property installationPath) 'VC\Auxiliary\Build\vcvarsall.bat'
cmd /d /c "`"$vcvars`" x64 >nul 2>nul && set" | ForEach-Object {
    $name, $value = $_ -split '=', 2
    if ($name) { Set-Item -LiteralPath "env:$name" -Value $value }
}
if ($env:VSCMD_ARG_TGT_ARCH -ne 'x64') { 'FAILED: no compiler environment'; exit 1 }

$bad = @($cases | ForEach-Object -ThrottleLimit 5 -Parallel {
    $output = @(& "$using:work\$($_.Name)\Read-ExceptionTables.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $output | Set-Content -LiteralPath "$using:work\$($_.Name).txt"
    $missing = @(if ($_.ContainsKey('Line')) { $_.Line | Where-Object { $output -cnotcontains $_ } })
    if ($_.ContainsKey('Like') -and -not ($output -clike $_.Like)) { $missing += $_.Like }
    if ($_.ContainsKey('Count')) {
        $text = if ($_.ContainsKey('Line')) { @($_.Line)[0] } else { $_.Like }
        if (@($output -clike $text).Count -ne $_.Count) { $missing += "$($_.Count) times $text" }
    }
    $right = $code -eq [int]($_.Last -ne 'PASSED') -and $output[-1] -clike $_.Last -and $missing.Count -eq 0
    [pscustomobject]@{ Name = $_.Name; Right = $right; Code = $code; Last = $output[-1]; Missing = $missing }
} | ForEach-Object {
    [Console]::Out.WriteLine(('{0}: {1}, exit code {2}, {3}' -f $_.Name, $(if ($_.Right) { 'as expected' } else { 'WRONG' }), $_.Code, $_.Last))
    $_.Missing | ForEach-Object { [Console]::Out.WriteLine("    missing: $_") }
    if (-not $_.Right) { $_ }
})
"$($cases.Count) copies, $($bad.Count) wrong"
if ($bad.Count) { 'FAILED'; exit 1 }
'PASSED'
exit 0
