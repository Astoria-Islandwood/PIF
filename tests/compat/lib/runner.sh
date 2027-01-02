# Shared by the compatibility tests. A run.sh sets PATH and "here", sets PROGRAM (name of the C file without .c) and
# OBSERVATIONS (number of lines in expected.txt), sources this file and calls start with a new work directory.
# A program that is not in C also sets SOURCE, the name of its source file.
#
# Everything goes to WORK/result.txt. "finished failures=0" as its last line is the only passing result.
VC=${VC:-"/dev/fs/C/Program Files (x86)/Microsoft Visual Studio 11.0"}
SOURCE=${SOURCE:-$PROGRAM.c}
failures=0

fail()
{
    echo "FAIL $*"
    failures=$((failures + 1))
}

give_up()
{
    fail "$*"
    echo "finished failures=$failures"
    exit 1
}

start() # work directory
{
    mkdir "$1" && cd "$1" || exit 1
    exec > result.txt 2>&1
    for file in $SOURCE expected.txt; do
        tr -d '\r' < "$here/$file" > $file && [ -s $file ] || give_up "cannot prepare $file"
    done
}

build() # name, x86 or amd64, options...; succeeds only if a new program exists
{
    name=$1 machine=$2; shift 2
    case $machine in
        amd64) bin="$VC/VC/bin/x86_amd64" ;;
        *) bin="$VC/VC/bin" ;;
    esac
    (
        PATH="$bin:$VC/VC/bin:$VC/Common7/IDE:/bin:/usr/bin"; C89_COMPILER="$bin/cl.exe"; export PATH C89_COMPILER
        cc -m $machine "$@" -D_ALL_SOURCE -o "$name" $SOURCE > "$name.log" 2>&1
    )
    status=$?
    tr -d '\r' < "$name.log" | egrep -i 'error|warning|unresolved'
    echo "BUILD $name status $status"
    [ $status -eq 0 ] && [ -f "$name" ]
}

run() # name, arguments of the program...; leaves name.out and name.status
{
    program=$1; shift
    mkdir "dir-$program" || return 1
    (cd "dir-$program" && "../$program" "$@" > "../$program.out"; echo $? > "../$program.status")
}

check() # name, pointer bits, file with the expected observations; prints the reason and fails if anything is wrong
{
    [ -f "$1.out" ] && [ -f "$1.status" ] || { echo "$1: no output"; return 1; }
    [ "$(cat "$1.status")" = 0 ] || { echo "$1: exit status $(cat "$1.status")"; return 1; }
    [ "$(sed -n 1p "$1.out")" = "PROBE pointer-bits $2" ] || { echo "$1: not a $2-bit program"; return 1; }
    [ "$(sed -n '$p' "$1.out")" = "PROBE finished" ] || { echo "$1: did not finish"; return 1; }
    [ $(grep -c '^OBS ' "$3") -eq $OBSERVATIONS ] || { echo "$1: the expected record is incomplete"; return 1; }
    grep '^OBS ' "$1.out" > "$1.obs"
    cmp "$3" "$1.obs" || { echo "$1: observations differ"; return 1; }
}

build_and_check_both()
{
    for machine in amd64 x86; do
        [ $machine = amd64 ] && bits=64 || bits=32
        build $machine $machine || { fail "$machine: build"; continue; }
        run $machine
        echo "=== $machine"; cat $machine.out
        if check $machine $bits expected.txt; then
            echo "pass $machine: $OBSERVATIONS observations"
        else
            fail "$machine"
        fi
    done
}

must_reject() # reason that check has to give, then the arguments of check
{
    reason=$1; shift
    if answer=$(check "$@"); then
        fail "self-test: accepted, expected '$reason'"
    else
        case $answer in
            *"$reason"*) echo "pass self-test: rejected, $reason" ;;
            *) fail "self-test: expected '$reason', got '$answer'" ;;
        esac
    fi
}

copy_of() # source, new name: a copy of one run, to be damaged
{
    cp "$1.out" "$2.out" && cp "$1.status" "$2.status" || give_up "cannot copy the run $1"
}

test_the_checks() # gives damaged results to build and check; needs the results of build_and_check_both
{
    [ $failures -eq 0 ] || give_up "self-tests skipped"
    echo "=== self-tests"
    good_vc=$VC; VC=/nonexistent
    if build broken amd64; then
        fail "self-test: a build without a compiler succeeded"
    else
        echo "pass self-test: failed build"
    fi
    VC=$good_vc
    must_reject "no output" broken 64 expected.txt
    must_reject "not a 64-bit program" x86 64 expected.txt
    must_reject "not a 32-bit program" amd64 32 expected.txt
    copy_of amd64 empty; grep -v '^OBS ' amd64.out > empty.out; : > none.txt
    must_reject "expected record is incomplete" empty 64 none.txt
    must_reject "observations differ" empty 64 expected.txt
    copy_of amd64 cut; sed '$d' amd64.out > cut.out
    must_reject "did not finish" cut 64 expected.txt
    copy_of amd64 crashed; echo 2 > crashed.status
    must_reject "exit status 2" crashed 64 expected.txt
}

finish()
{
    echo "finished failures=$failures"
    [ $failures -eq 0 ]
}
