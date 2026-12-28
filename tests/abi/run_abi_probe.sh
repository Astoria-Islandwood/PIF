#!/bin/ksh
# Builds and runs the ABI probe with the SUA compilers and compares the records
# with expected/.
#
# usage: /bin/ksh run_abi_probe.sh WORK_DIRECTORY
#
# WORK_DIRECTORY must not exist yet and must be on NTFS. The run is over when
# the last line of its result.txt starts with "finished".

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

image() # executable
{
    dumpbin.exe /headers "$1" < /dev/null | tr -d '\r' |
        grep -E 'machine \(|subsystem \(' | tr -s ' ' | tr '\n' ' '
    echo
}

run_variant() # name, front end, options...
{
    name=$1
    front_end=$2
    shift 2
    if ! $front_end "$@" -o "$name.exe" abi_probe.c || [ ! -f "$name.exe" ]; then
        fail "$name: build failed"
        return
    fi
    ./"$name.exe" > "$name.txt" || fail "$name: exit status"
    case $name in
    *-c89)
        # c89 predefines other macros than cc. Everything else must be the same.
        tr -d '\r' < "$here/expected/sua-6.2-${name%-c89}.txt" | grep -v '^macro' > "$name.expected"
        grep -v '^macro' "$name.txt" > "$name.records"
        ;;
    *)
        tr -d '\r' < "$here/expected/sua-6.2-$name.txt" > "$name.expected"
        cp "$name.txt" "$name.records"
        ;;
    esac
    if cmp "$name.records" "$name.expected"; then
        echo "pass $name:$(image "$name.exe")"
    else
        fail "$name: records differ"
    fi
}

for file in abi_probe.c abi_calls.c long_overload.cpp; do
    tr -d '\r' < "$here/$file" > "$file"
done

use_compiler "$VC/VC/bin"
run_variant x86 cc -m x86
run_variant x86-c89 c89 -m x86 -D_ALL_SOURCE
cc -m x86 -O -c abi_calls.c && mv abi_calls.o calls-x86.o || fail "x86 calls"
cc -m x86 -c long_overload.cpp && echo "pass x86: long and long long are distinct in C++" ||
    fail "x86 C++ overloads"

use_compiler "$VC/VC/bin/x86_amd64"
run_variant amd64 cc -m amd64
run_variant amd64-c89 c89 -m amd64 -D_ALL_SOURCE
run_variant amd64-nol2ll cc -m amd64 -N nol2ll
cc -m amd64 -O -c abi_calls.c && mv abi_calls.o calls-amd64.o || fail "amd64 calls"
if cc -m amd64 -c long_overload.cpp; then
    fail "amd64 C++ overloads compiled; the rewriting was expected to merge them"
else
    echo "pass amd64: long and long long are merged in C++"
fi

echo "default target, PROCESSOR_ARCHITECTURE=$PROCESSOR_ARCHITECTURE:"
cc -o default.exe abi_probe.c && image default.exe

for machine in x86 amd64; do
    dumpbin.exe /disasm calls-$machine.o < /dev/null > calls-$machine.txt
done

echo "finished failures=$failures"
[ $failures -eq 0 ]
