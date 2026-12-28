#!/bin/ksh
# Builds and runs the ABI programs with the SUA compilers and compares the
# records with expected/.
#
# usage: /bin/ksh run_abi_probe.sh WORK_DIRECTORY
#
# WORK_DIRECTORY must not exist yet and must be on NTFS. The run is over when
# the last line of its result.txt starts with "finished". "failures" counts
# failed checks and missing evidence. "changed_observations" counts deliberately
# mismatched builds that no longer behave as recorded.

PATH=/bin:/usr/bin
export PATH
VC=${VC:-"/dev/fs/C/Program Files (x86)/Microsoft Visual Studio 11.0"}

if [ $# -ne 1 ]; then
    echo "usage: run_abi_probe.sh WORK_DIRECTORY" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd) || exit 1
mkdir "$1" || exit 1
cd "$1" || exit 1
exec > result.txt 2>&1

failures=0
changed=0
fail()
{
    echo "FAIL $*"
    failures=$((failures + 1))
}

use_compiler() # directory
{
    export PATH="$1:$VC/VC/bin:$VC/Common7/IDE:/bin:/usr/bin"
    export C89_COMPILER="$1/cl.exe"
}

header_field() # file, field name
{
    dumpbin.exe /headers "$1" < /dev/null | tr -d '\r' | sed -n "s/^ *\([0-9A-F]*\) $2 (.*/\1/p"
}

check_image() # file, expected machine and subsystem
{
    found="$(header_field "$1" machine) $(header_field "$1" subsystem)"
    [ "$found" = "$2" ] || fail "$1: machine and subsystem are '$found', expected '$2'"
}

expected_records() # name, fixture
{
    case $1 in
    *-c89*) # c89 leaves out one macro. Everything else must be the same.
        tr -d '\r' < "$here/expected/sua-6.2-$2.txt" | sed 's/^macro\.unix=1$/macro.unix=not defined/' ;;
    *)
        tr -d '\r' < "$here/expected/sua-6.2-$2.txt" ;;
    esac
}

run_variant() # name, fixture, machine, front end, options...
{
    name=$1
    fixture=$2
    machine=$3
    front_end=$4
    shift 4
    rm -f ./*.o
    for unit in abi_probe abi_receiver abi_library; do
        $front_end "$@" -c $unit.c && [ -f $unit.o ] || { fail "$name: $unit.c did not compile"; return; }
    done
    $front_end "$@" -o "$name.exe" abi_probe.o abi_receiver.o && [ -f "$name.exe" ] &&
        $front_end "$@" -o "$name-library.exe" abi_library.o && [ -f "$name-library.exe" ] ||
        { fail "$name: did not link"; return; }

    before=$failures
    for program in "" -library; do
        check_image "$name$program.exe" "$machine 7"
        ./"$name$program.exe" > "$name$program.txt" || fail "$name$program: exit status"
        expected_records "$name" "$fixture$program" > "$name$program.expected"
        cmp "$name$program.txt" "$name$program.expected" && continue
        if [ "$name$program" = amd64-nol2ll-library ]; then
            echo "CHANGED $name$program: this mismatched build behaves differently from the record"
            changed=$((changed + 1))
        else
            fail "$name$program: records differ"
        fi
    done
    [ $failures -eq $before ] && echo "pass $name: machine $machine, $(wc -l < "$name.txt") records"
}

compile_calls() # x86 or amd64, machine, prefix of C names
{
    rm -f abi_calls.o
    cc -m $1 -O -c abi_calls.c && mv abi_calls.o "calls-$1.o" || { fail "calls-$1: did not compile"; return; }
    [ "$(header_field "calls-$1.o" machine)" = "$2" ] || fail "calls-$1: machine is not $2"
    dumpbin.exe /symbols "calls-$1.o" < /dev/null | tr -d '\r' > "calls-$1.symbols"
    dumpbin.exe /disasm "calls-$1.o" < /dev/null | tr -d '\r' > "calls-$1.txt"
    dumpbin.exe /disasm:nobytes "calls-$1.o" < /dev/null | tr -d '\r' > "calls-$1.nobytes"
    if awk -v prefix="$3" -f "$here/check_listing.awk" part=symbols "calls-$1.symbols" part=text "calls-$1.nobytes" \
        part=bytes "calls-$1.txt" > "calls-$1.problems"; then
        echo "pass calls-$1: the listing shows every byte and instruction of the five functions"
    else
        cat "calls-$1.problems"
        fail "calls-$1: incomplete listing"
    fi
}

# Which of the compiler's own types "long" and "long long" became, from the
# decorated names: J is long, _J is __int64.
check_overload_names() # object, expected names...
{
    object=$1
    shift
    dumpbin.exe /symbols "$object" < /dev/null | tr -d '\r' | sed -n 's/.*\(?which@@YAH[^ ]*\).*/\1/p' |
        sort > overloads.found
    for symbol in "$@"; do echo "$symbol"; done | sort | cmp - overloads.found ||
        { fail "$object: unexpected overload names: $(tr '\n' ' ' < overloads.found)"; return 1; }
}

for file in abi_probe.c abi_receiver.c abi_receiver.h abi_library.c abi_calls.c long_overload.cpp; do
    tr -d '\r' < "$here/$file" > "$file"
done

use_compiler "$VC/VC/bin"
run_variant x86 x86 14C cc -m x86
run_variant x86-O x86 14C cc -m x86 -O
run_variant x86-c89 x86 14C c89 -m x86 -D_ALL_SOURCE
compile_calls x86 14C _
rm -f long_overload.o
if cc -m x86 -c long_overload.cpp; then
    check_overload_names long_overload.o '?which@@YAHJ@Z' '?which@@YAH_J@Z' &&
        echo "pass x86 C++: long and long long are distinct"
else
    fail "x86 C++: did not compile"
fi

use_compiler "$VC/VC/bin/x86_amd64"
run_variant amd64 amd64 8664 cc -m amd64
run_variant amd64-O amd64 8664 cc -m amd64 -O
run_variant amd64-c89 amd64 8664 c89 -m amd64 -D_ALL_SOURCE
run_variant amd64-nol2ll amd64-nol2ll 8664 cc -m amd64 -N nol2ll
compile_calls amd64 8664 ''
rm -f long_overload.o
# The control shows that the file compiles as such, so that a failure of the
# complete file has to come from the second overload.
if cc -m amd64 -DONE_OVERLOAD -c long_overload.cpp; then
    if check_overload_names long_overload.o '?which@@YAH_J@Z'; then
        cc -m amd64 -c long_overload.cpp > overload-errors.txt 2>&1
        status=$?
        tr -d '\r' < overload-errors.txt | grep 'error' > overload-errors.only
        if [ $status -ne 0 ] && [ $(wc -l < overload-errors.only) -eq 1 ] &&
            grep 'error C2084: .*which(__int64)' overload-errors.only > /dev/null; then
            echo "pass amd64 C++: long and long long are merged"
        else
            cat overload-errors.txt
            fail "amd64 C++: expected only error C2084 for which(__int64), exit status was $status"
        fi
    fi
else
    fail "amd64 C++: the control with one overload did not compile"
fi

# Without -m the wrapper chooses the target.
case $PROCESSOR_ARCHITECTURE in
AMD64) run_variant default amd64 8664 cc ;;
*)     fail "default: no record for PROCESSOR_ARCHITECTURE=$PROCESSOR_ARCHITECTURE" ;;
esac

echo "finished failures=$failures changed_observations=$changed"
[ $failures -eq 0 ] && [ $changed -eq 0 ]
