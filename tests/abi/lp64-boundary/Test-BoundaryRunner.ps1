<#
.SYNOPSIS
  Checks Invoke-BoundaryTest.ps1: it has to pass as it is, and to reject broken copies of the test for the right reason.
.DESCRIPTION
  Each copy has one defect. Everything is written to -WorkDirectory, which must not exist yet and stays afterwards.
  Only "PASSED" and exit code 0 are a pass.
.EXAMPLE
  .\Test-BoundaryRunner.ps1 -WorkDirectory $env:TEMP\pif-lp64-runner
#>
#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory = $true)] [string] $WorkDirectory)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$work = (New-Item -ItemType Directory -Path $WorkDirectory).FullName
$allFour = 'FAILED: 4'
# Line: all of these lines have to be there. Change: pairs of the text to replace, which has to be there exactly once, and the new text.
$cases = @(
    @{ Name = 'unchanged'; File = ''; Change = @(); Last = 'PASSED'; Line = '--- O2, the application in application.dll' }
    # This target of Clang is the same in all but the size of long.
    @{ Name = 'long-of-4-bytes'; File = 'Invoke-BoundaryTest.ps1'; Last = $allFour
        Line = 'application: long 4, pointer 8, size_t 8, time 4, file size 4',
            'struct application_time: 8 bytes, seconds 4 at 0, nanoseconds 4 at 4',
            '4294967297 bytes, -1 s 1 ns, 2147483648 s 999999999 ns: to the backend WRONG, to the application WRONG'
        Change = @(, @('x86_64-pc-windows-cygnus', 'x86_64-pc-windows-gnu')) }
    @{ Name = 'arguments-exchanged'; File = 'both.c'; Last = $allFour
        Line = 'numbers in another order: to the application WRONG, to the backend WRONG'
        Change = @(, @('in->u16, in->i32, in->u32);
    other->structures(', 'in->u16, in->i32, in->u32 ^ 1);
    other->structures(')) }
    @{ Name = 'trusts-upper-bits'; File = 'both.c'; Last = $allFour
        Line = 'narrow values under other upper bits: widened by the application WRONG, by the backend WRONG'
        Change = @(@('static void widen(int64_t *wide, int8_t i8,', 'static void widen(int64_t *wide, int64_t i8,'),
            @('.widen = widen,', '.widen = (__typeof__(((struct calls *)0)->widen))(void (*)(void))widen,')) }
    @{ Name = 'trusts-upper-bits-of-results'; File = 'both.c'; Last = $allFour
        Line = 'narrow values under other upper bits: widened by the application WRONG, by the backend WRONG'
        Change = @(, @('from->u16(filled)', '((int64_t (*)(const uint64_t *))(void (*)(void))from->u16)(filled)')) }
    @{ Name = 'calls-itself'; File = 'both.c'; Last = $allFour; Line = 'number of calls that arrive: to the application right, to the backend WRONG'
        Change = @(@('static void send(const', 'extern const struct calls CALLS;
static void send(const'), @('    other->numbers(&out[0]', '#ifdef __clang__
    other = &CALLS;
#endif
    other->numbers(&out[0]')) }
    @{ Name = 'nested-calls-itself'; File = 'both.c'; Last = $allFour; Line = 'calls that go back and forth: 31 in the application, 0 in the backend, right'
        Change = @(, @('other->nest(other, self,', 'self->nest(self, other,')) }
    @{ Name = 'shared-calls-of-msvc'; File = 'Invoke-BoundaryTest.ps1'; Last = $allFour
        Line = 'shared calls: long 4, MSVC in the application; long 4, MSVC in the backend'
        Change = @(@('"$llvm\clang.exe" $clang $for_clang -DCALLS=application_calls -c "$PSScriptRoot\both.c" -o application_calls.obj',
            'cl /nologo /std:c17 /GS- $for_msvc /DCALLS=application_calls /c "$PSScriptRoot\both.c" /Foapplication_calls.obj'),
            # Code of MSVC with floating-point numbers needs this name.
            @('/NODEFAULTLIB /DEBUG', '/NODEFAULTLIB /ALTERNATENAME:_fltused=application_open /DEBUG')) }
    @{ Name = 'callback-not-called'; File = 'both.c'; Last = 'FAILED: 5'
        Line = 'registers that a callee keeps: 0x0 lost by the application. Its values after a call that destroys the others: WRONG'
        Change = @(, @('    callback();
', '    (void)callback;
')) }
    @{ Name = 'floating-point-result-missing'; File = 'both.c'; Last = $allFour
        Line = 'registers that a callee keeps: 0x0 lost by the backend. Its values after a call that destroys the others: WRONG'
        Change = @(, @('    *sum = ', '#ifndef __clang__
    if (sum == NULL)
#endif
    *sum = ')) }
    @{ Name = 'second-time-ignored'; File = 'both.c'; Last = $allFour
        Line = 'structures in another order: to the application WRONG, to the backend WRONG'
        Change = @(, @('struct triple triple2, struct pair pair)
{
    entries++;', 'struct triple triple2, struct pair pair)
{
    entries++;
    time2.nanoseconds = time.nanoseconds;')) }
    @{ Name = 'register-not-kept'; File = 'both.c'; Last = $allFour
        Line = 'registers that a callee keeps: 0x40 lost by the application. Its values after a call that destroys the others: WRONG'
        Change = @(, @('    callback();', '    callback();
#ifdef __clang__
    __asm__("xorl %r14d, %r14d");
#endif')) }
    # These two copies give the right lines, but do not test what they say.
    @{ Name = 'combined-before-the-call'; File = 'both.c'; Last = 'FAILED: 1'; Line = 'FAILED: O2: hold in the application saves only 1 of the 18 registers'
        Change = @(@('    callback();
    m = n[10];
    o = f[11];', '    m = n[10];
    o = f[11];'), @('    return ((((((((a * m', '    a = ((((((((a * m'), @('^ j) * m ^ k;', '^ j) * m ^ k;
    callback();
    return a;')) }
    # Another function uses the registers, and hold does not.
    @{ Name = 'registers-in-another-function'; File = 'both.c'; Last = 'FAILED: 1'; Line = 'FAILED: O2: hold in the application saves only 3 of the 18 registers'
        Change = @(@('static uint64_t hold(', '#ifdef __clang__
__attribute__((used))
#else
#pragma warning(disable: 4505)
#endif
static uint64_t unused('), @('static void variadic(', 'static uint64_t hold(const uint64_t *n, const double *f, void (*callback)(void), double *sum)
{
    callback();
    *sum = f[0];
    for (int i = 1; i < 11; i++)
        *sum = *sum * f[11] + f[i];
    uint64_t result = 0;
    for (int i = 0; i < 10; i++)
        result = result * n[10] ^ n[i];
    return result;
}

static void variadic(')) }
    @{ Name = 'frame-removed'; File = 'application.c'; Last = 'FAILED: 1'; Line = 'FAILED: O2: the application has no large frame'
        Change = @(, @('    volatile uint32_t frame[50000];', '    volatile uint32_t frame[50000];
    index = 0;')) }
    @{ Name = 'no-unwind-tables'; File = 'Invoke-BoundaryTest.ps1'; Last = $allFour; Line = 'frame 1: application_trace in application.c: right'
        Change = @(, @(' -fasynchronous-unwind-tables', '')) }
    @{ Name = 'no-debug-information'; File = 'Invoke-BoundaryTest.ps1'; Last = $allFour
        Line = 'frame 1: WRONG, no name and line', 'struct application_time: 0 bytes'
        Change = @(, @(' -g -gcodeview', '')) }
    @{ Name = 'no-stack-probe'; File = 'probe.asm'; Last = $allFour; Line = 'FAILED: O2, application.dll: exit code 0xC0000005, or the lines differ from expected.txt'
        Change = @(, @('    push    rax
    .pushreg rax', '    ret
    push    rax
    .pushreg rax')) }
    @{ Name = 'below-the-stack-pointer'; File = 'application.c'; Last = 'FAILED: 2'
        Line = 'FAILED: O0: the application uses memory below the stack pointer', 'FAILED: O2: the application uses memory below the stack pointer'
        Change = @(, @('    volatile int32_t line = __LINE__ + 1;', '    __asm__("movq %rax, -8(%rsp)"); volatile int32_t line = __LINE__ + 1;')) }
    @{ Name = 'seconds-in-32-bits'; File = 'application.c'; Last = $allFour
        Line = '4294967297 bytes, -1 s 1 ns, 2147483648 s 999999999 ns: to the backend WRONG, to the application right'
        Change = @(, @('    to->seconds = from->seconds;
    to->nanoseconds = (int32_t)', '    to->seconds = (int)from->seconds;
    to->nanoseconds = (int32_t)')) }
    @{ Name = 'nanoseconds-cut'; File = 'application.c'; Last = $allFour
        Line = '  4294967297 ns in the first time: NOT REFUSED, refused by the receiver, CHANGED'
        Change = @(, @('{
    if (from->nanoseconds < 0 || from->nanoseconds > 999999999)', '{
    if ((int)from->nanoseconds < 0 || (int)from->nanoseconds > 999999999)')) }
    # A bit that no value uses can get lost without a sign.
    @{ Name = 'backend-sends-mode-without-a-bit'; File = 'boundarytest.c'; Last = $allFour
        Line = '1000 statuses of random values: to the backend right, to the application WRONG',
            '4294967297 bytes, -1 s 1 ns, 2147483648 s 999999999 ns: to the backend right, to the application WRONG'
        Change = @(, @('.mode = status->mode,', '.mode = status->mode & 0x7FFFFFFF,')) }
    @{ Name = 'application-receives-mode-without-a-bit'; File = 'application.c'; Last = $allFour
        Line = '1000 statuses of random values: to the backend right, to the application WRONG',
            '4294967297 bytes, -1 s 1 ns, 2147483648 s 999999999 ns: to the backend right, to the application WRONG'
        Change = @(, @('status.mode = wire->mode;', 'status.mode = wire->mode & 0x7FFFFFFF;')) }
    @{ Name = 'nanoseconds-in-16-bits'; File = 'application.c'; Last = $allFour
        Line = '1000 statuses of random values: to the backend right, to the application WRONG'
        Change = @(, @('(result = time_from_wire(&wire->accessed, &status.accessed))', '(result = time_from_wire(&wire->accessed, &status.accessed)) || (status.accessed.nanoseconds &= 0xFFFF, 0)')) }
    @{ Name = 'version-in-16-bits'; File = 'application.c'; Last = $allFour; Line = '  each wrong bit in a version, a reserved member or the nanoseconds: WRONG'
        Change = @(, @('    if (wire->version != BOUNDARY_VERSION)', '    if ((uint16_t)wire->version != BOUNDARY_VERSION)')) }
    @{ Name = 'opened-with-version-in-16-bits'; File = 'application.c'; Last = $allFour; Line = '  each wrong bit in a version or in the size of the table: WRONG'
        Change = @(, @('    if (version != BOUNDARY_VERSION ||', '    if ((uint16_t)version != BOUNDARY_VERSION ||')) }
    @{ Name = 'reserved-in-16-bits'; File = 'boundarytest.c'; Last = $allFour; Line = '  each wrong bit in a version, a reserved member or the nanoseconds: WRONG'
        Change = @(, @('    if (from->reserved)', '    if (from->reserved & 0x8000FFFF)')) }
    @{ Name = 'application-changes-first'; File = 'application.c'; Last = $allFour
        Line = '  -1 ns in the first time: value, refused by the receiver, CHANGED', '  version 2: unknown version, refused by the receiver, nothing changed'
        Change = @(, @('    status.mode = wire->mode;', '    status.mode = state.status.mode = wire->mode;')) }
    @{ Name = 'backend-changes-first-time-first'; File = 'boundarytest.c'; Last = $allFour
        Line = '  2147483648 s in the second time: value, refused by the receiver, CHANGED', '  2147483648 s in the first time: value, refused by the receiver, CHANGED'
        Change = @(, @('    if (wire->accessed.seconds !=', '    state.old.accessed = (__int32)wire->accessed.seconds;
    if (wire->accessed.seconds !=')) }
    @{ Name = 'backend-changes-first'; File = 'boundarytest.c'; Last = $allFour
        Line = '  2147483648 s in the second time: value, refused by the receiver, CHANGED'
        Change = @(, @('    if (wire->accessed.seconds !=', '    state.old.modified = (__int32)wire->modified.seconds;
    if (wire->accessed.seconds !=')) }
    @{ Name = 'old-seconds-with-a-bit'; File = 'boundarytest.c'; Last = $allFour; Line = '  42 s and 43 s: WRONG', '  2147483647 s and -2147483648 s: right'
        Change = @(, @('state.old.accessed = (__int32)wire->accessed.seconds;', 'state.old.accessed = (__int32)wire->accessed.seconds | 1;')) }
    @{ Name = 'old-seconds-without-a-bit'; File = 'boundarytest.c'; Last = $allFour
        Line = '  1000 pairs of random times in 32 bits: WRONG', '  2147483647 s and -2147483648 s: right', '  42 s and 43 s: right'
        Change = @(, @('state.old.modified = (__int32)wire->modified.seconds;', 'state.old.modified = (__int32)wire->modified.seconds & ~0x10000;')) }
    @{ Name = 'old-seconds-checked-in-40-bits'; File = 'boundarytest.c'; Last = $allFour
        Line = '  each wrong bit from 31 to 63 in one of the times: WRONG', '  -2147483649 s in the second time: value, refused by the receiver, nothing changed'
        Change = @(, @('wire->modified.seconds != (__int32)wire->modified.seconds)', '(wire->modified.seconds << 24 >> 24) != (__int32)wire->modified.seconds)')) }
    @{ Name = 'old-seconds-exchanged'; File = 'boundarytest.c'; Last = $allFour; Line = '  -2147483648 s and 2147483647 s: WRONG', '  42 s and 43 s: WRONG'
        Change = @(@('state.old.accessed = (__int32)wire->accessed.seconds;', 'state.old.accessed = (__int32)wire->modified.seconds;'),
            @('state.old.modified = (__int32)wire->modified.seconds;', 'state.old.modified = (__int32)wire->accessed.seconds;')) }
    @{ Name = 'version-not-checked'; File = 'application.c'; Last = $allFour
        Line = '  version 2: NOT REFUSED, refused by the receiver, CHANGED'
        Change = @(, @('    if (wire->version != BOUNDARY_VERSION)', '    if (!wire->version)')) }
    @{ Name = 'opened-before-the-check'; File = 'application.c'; Last = $allFour
        Line = '  version 0: unknown version, stopped by the sender, CHANGED'
        Change = @(, @('    if (version != BOUNDARY_VERSION ||', '    state.backend = from;
    if (version != BOUNDARY_VERSION ||')) }
    @{ Name = 'backend-takes-large-sizes'; File = 'boundarytest.c'; Last = $allFour
        Line = '  size 9223372036854775808: NOT REFUSED, refused by the receiver, CHANGED',
            '0 bytes, 0 s 0 ns, 1 s 0 ns: to the backend WRONG, to the application right'
        Change = @(, @('wire->size > INT64_MAX', 'wire->size == 0')) }
    @{ Name = 'backend-reserved-not-checked'; File = 'boundarytest.c'; Last = $allFour
        Line = '  a reserved member of the first time: NOT REFUSED, refused by the receiver, CHANGED'
        Change = @(, @('    if (from->reserved)', '    if (from->reserved > 1)')) }
    @{ Name = 'name-without-length'; File = 'application.c'; Last = $allFour
        Line = 'a name with letters beyond ASCII: to the backend right, to the application WRONG'
        Change = @(, @('state.name_length = length;', 'state.name_length = 0;')) }
    @{ Name = 'name-with-one-byte-more'; File = 'application.c'; Last = $allFour
        Line = 'a name with letters beyond ASCII: to the backend right, to the application WRONG'
        Change = @(, @('i < length; i++)
        state.name', 'i <= length; i++)
        state.name')) }
    @{ Name = 'zero-after-the-name'; File = 'application.c'; Last = $allFour
        Line = 'a name with letters beyond ASCII: to the backend right, to the application WRONG'
        Change = @(, @('    state.name_length = length;', '    if (length < sizeof state.name) state.name[length] = 0;
    state.name_length = length;')) }
    @{ Name = 'zero-after-the-name-in-the-backend'; File = 'boundarytest.c'; Last = $allFour
        Line = 'a name with letters beyond ASCII: to the backend WRONG, to the application right'
        Change = @(, @('    state.name_length = count;', '    if (count < 64) state.name[count] = 0;
    state.name_length = count;')) }
    @{ Name = 'name-length-in-40-bits'; File = 'application.c'; Last = $allFour
        Line = '  names of 2 bytes with one more bit in the length: WRONG'
        Change = @(, @('    if (length > sizeof state.name)', '    length &= 0xFFFFFFFFFF;
    if (length > sizeof state.name)')) }
    @{ Name = 'name-length-in-32-bits'; File = 'application.c'; Last = $allFour
        Line = '  a name of 4294967298 bytes: NOT REFUSED, refused by the receiver, CHANGED'
        Change = @(, @('    if (length > sizeof state.name)', '    length = (unsigned int)length;
    if (length > sizeof state.name)')) }
    @{ Name = 'reserved-not-checked'; File = 'application.c'; Last = $allFour
        Line = '  a reserved member of the first time: NOT REFUSED, refused by the receiver, CHANGED'
        Change = @(, @('    if (from->reserved)', '    if (from->reserved > 1)')) }
    @{ Name = 'zero-byte-not-checked'; File = 'application.c'; Last = $allFour
        Line = '  a name with a zero byte: NOT REFUSED, refused by the receiver, CHANGED'
        Change = @(, @('        if (!text[i])', '        if (text[i] == 1)')) }
    @{ Name = 'padding-of-zeros'; File = 'boundarytest.c'; Last = $allFour
        Line = 'the 16 bytes of the time -1 s 1 ns copied without conversion: -1 s 0x1 ns'
        Change = @(, @('    memset(&time, 0xA5, sizeof time);', '    memset(&time, 0, sizeof time);')) }
    @{ Name = 'refused-value-already-there'; File = 'boundarytest.c'; Last = $allFour; Line = 'stopped: a value that has to be refused is already there, so a change of it could not be seen'
        Change = @(, @('stopped_by_sender(send_from_application, of_backend, 21);', 'stopped_by_sender(send_from_application, of_backend, 12);')) }
    @{ Name = 'dll-not-used'; File = 'Invoke-BoundaryTest.ps1'; Last = 'FAILED: 2'
        Line = 'the application is in boundarytest.exe', 'FAILED: O0, application.dll: exit code 0x0, or the lines differ from expected.txt'
        Change = @(, @("{ 'application.dll' } else", "{ '' } else")) }
    @{ Name = 'missing-line'; File = 'expected.txt'; Last = $allFour; Line = 'calls that go back and forth: 16 in the application, 15 in the backend, right'
        Change = @(, @("calls that go back and forth: 16 in the application, 15 in the backend, right`n", '')) }
    @{ Name = 'does-not-compile'; File = 'library.c'; Last = 'FAILED: build'; Line = 'FAILED: build'; Change = @(, @('return to;
}

void *memcpy', 'return too;
}

void *memcpy')) }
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

$bad = @($cases | ForEach-Object -ThrottleLimit 4 -Parallel {
    $output = @(& "$using:work\$($_.Name)\Invoke-BoundaryTest.ps1" -WorkDirectory "$using:work\$($_.Name)\out" 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $output | Set-Content -LiteralPath "$using:work\$($_.Name).txt"
    $missing = @($_.Line | Where-Object { $output -cnotcontains $_ })
    $right = $code -eq [int]($_.Last -ne 'PASSED') -and $output[-1] -ceq $_.Last -and $missing.Count -eq 0
    [pscustomobject]@{ Name = $_.Name; Right = $right; Code = $code; Last = $output[-1]; Missing = $missing }
} | ForEach-Object {
    [Console]::Out.WriteLine(('{0}: {1}, exit code {2}, {3}' -f $_.Name, $(if ($_.Right) { 'as expected' } else { 'WRONG' }), $_.Code, $_.Last))
    $_.Missing | ForEach-Object { [Console]::Out.WriteLine("    missing: $_") }
    if (-not $_.Right) { $_ }
})
$left = @(Get-Process | Where-Object { $_.Path -like "$work\*" })
"$($cases.Count) copies, $($bad.Count) wrong, $($left.Count) processes left"
if ($bad.Count -or $left.Count) { 'FAILED'; exit 1 }
'PASSED'
exit 0
