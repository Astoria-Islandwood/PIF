#!/bin/ksh
# usage: run.sh WORK   (WORK must not exist yet; use an NTFS directory; runner.sh must be next to this script)
#
# It makes one build and runs the five controls. Only with a file "all-cases" next to it, it also makes an optimized build and
# runs all cases. A file "stop", which the job writes at its end, ends it before the next build, run or case.
# The exception model is the one that cc gives to every C++ program, /EHsc. A program that does not show it is not started.
PATH=/bin:/usr/bin; export PATH # psxrun.exe starts the shell without a path
here=$(cd "$(dirname "$0")" && pwd) || exit 1
PROGRAM=ehstate
SOURCE=ehstate.cpp
. "$here/runner.sh" || exit 1

# The compiler reads options from CL. Nothing may come from outside. C89_ECHO makes cc print the commands it starts.
unset CL _CL_
C89_ECHO=1; STOP_FILE=$here/stop; export C89_ECHO STOP_FILE

go_on() { [ ! -f "$STOP_FILE" ] || give_up "stopped by the job"; }

build_listed() # name, options...; the same call of the compiler also writes a listing, name.asm
{
    go_on
    CL="-Fa$1.asm"; export CL # "-", so that it does not look like a path
    name=$1; shift
    build $name amd64 "$@"
    built=$?
    unset CL
    return $built
}

commands_of() { tr -d '\r' < "$1.log" | egrep -i 'cl\.exe|link\.exe'; }

# The exception model of a build, or "UNKNOWN" and a reason. Two sources have to agree: the tables in the listing, and the
# options in the command of cc. The log has to name the compiler exactly once, in any spelling, and a line has to start with the
# path by which cc starts it. So "echo" with the whole command is not one. What follows the path, up to the end of this command,
# has to have /c and the option. An option somewhere else confirms nothing, but must not contradict either.
# Quotes and tabs mean nothing, and options in another file (@) cannot be seen. Messages of the compiler start with "cl : ".
# A listing that cannot be read is reported first, because nothing can be compared with it.
# Each function that is looked at has to have its table exactly once. In a table, bit 0 of the ninth number after the first
# line is set if only C++ exceptions are handled. Functions that only have an object with a destructor get a table only if
# unwinding is on.
model_of() # name
{
    [ -s "$1.asm" ] || { echo "UNKNOWN, no listing"; return; }
    # no echo here: the paths have "\"
    tr -d '\r"' < "$1.log" | egrep -v '^cl : ' | tr '\t;&|()' ' \n\n\n  ' > "$1.command"
    tr ' ' '\n' < "$1.command" | egrep '^([-/](EH|GX)|@)' > "$1.options"
    tr -d '\r"' < "$1.log" | tr '\t' ' ' | awk -v compiler="$VC/VC/bin/x86_amd64/cl.exe " '
        index($0, compiler) == 1 {
            rest = substr($0, length(compiler) + 1); sub(/[;&|].*/, "", rest)
            count = split(rest, argument, " "); for (i = 1; i <= count; i++) print argument[i]
        }' > "$1.arguments"
    [ "$(tr ' ' '\n' < "$1.command" | egrep -ic '(^|[\/])cl(\.exe)?$')" = 1 ] && egrep '^[-/]c$' "$1.arguments" > /dev/null ||
        { echo "UNKNOWN, not exactly one command of the compiler"; return; }
    listed=$(tr -d '\r' < "$1.asm" | awk '
        /^[$]cppxdata[$]/ {
            if (inside || $2 != "DD" || $3 != "019930522H") odd = 1
            if (names[$1]++) odd = 1
            split($1, part, /[?@]/); functions[part[2]]++
            entry = 0; inside = 1; tables++; next
        }
        inside && $1 == "DD" {
            if (++entry < 9) next
            inside = 0
            if ($2 ~ /^0[1357]H$/) only_cpp++; else if ($2 ~ /^0[0246]H$/) all++; else odd = 1
            next
        }
        inside { odd = 1 }
        END {
            one = functions["call_with_guard"] + 0; two = functions["call_with_two_guards"] + 0; bomb = functions["call_with_bomb"] + 0
            if (functions["catch_int"] != 1 || functions["catch_all"] != 1 || one > 1 || one != two || one != bomb) odd = 1
            if (odd || inside) print "UNKNOWN, the listing has unexpected tables"
            else if (one == 1 && only_cpp == tables) print "EHsc"
            else if (one == 1 && all == tables) print "EHa"
            else if (one == 0 && all == tables) print "none"
            else print "UNKNOWN, the tables do not agree with each other"
        }')
    case $listed in UNKNOWN*) echo "$listed"; return ;; esac
    for option in $(cat "$1.options"); do
        case $option in
            [-/]$listed) ;;
            *) echo "UNKNOWN, the command has $option, but the listing says: $listed"; return ;;
        esac
    done
    [ $listed = none ] || egrep "^[-/]$listed\$" "$1.arguments" > /dev/null ||
        { echo "UNKNOWN, the command has no /$listed, but the listing says: $listed"; return; }
    echo "$listed"
}

confirm_model() # name; a program is only started after this has succeeded
{
    found=$(model_of "$1")
    [ "$found" = EHsc ] && egrep 'D9[0-9][0-9][0-9]' "$1.log" > /dev/null && found="UNKNOWN, the compiler complained about an option"
    [ "$found" = EHsc ] || { echo "MODEL NOT CONFIRMED $1: found $found"; return 1; }
    echo "model of $1: EHsc"
}

# Compares the cases one by one. Each has to be there exactly once, as a control or a question as predicted. A wrong control
# makes the whole run invalid. A case only makes itself invalid if it could not be set up, ran into a time limit, or did not
# reach what it is about: its first event, or for a throw on the way back the second throw.
compare_cases() # name, expected record
{
    awk -v run="$1" '
        function whole(reason) { print "NOT VALID " run ": " reason }
        function readable(names, ended,    part, i, n) { # only what the program can print
            n = split(names, part, "+")
            for (i = 1; i <= n; i++) if (part[i] !~ word) return 0
            if (ended ~ /^exit:(handler|fault-handler)-ran$/) return ended == "exit:" part[n]
            return ended ~ /^(exit:returned|exit:[0-9]+|signal:[1-9][0-9]*|unknown-status:-?[0-9]+|hung)$/
        }
        BEGIN {
            word = "^(nothing|calling|reading|was-readable|thrown|thrown-again|destroyed|went-on|caught|caught-wrong-value|" \
                "handler-ran|fault-handler-ran|cannot-(start|set-handler|create-thread|join-thread))$"
        }
        NR == FNR {
            want[$3] = $0; kind[$3] = $2; order[++count] = $3
            split($4, event, "+"); start[$3] = $4 ~ /[+]thrown-again[+]/ ? "thrown+thrown-again+" : event[1] "+"
            next
        }
        NF != 5 || $1 != "OBS" || !($3 in want) || $2 != kind[$3] || !readable($4, $5) { whole("unexpected line: " $0); next }
        { lines[$3]++; got[$3] = $0; end[$3] = $5; events[$3] = $4 "+" }
        END {
            for (i = 1; i <= count; i++) {
                c = order[i]; reason = ""
                if (lines[c] != 1) { whole((lines[c] ? "more than one line" : "no line") " for " c); continue }
                if (end[c] == "hung" || end[c] == "signal:14") reason = "ran into its time limit"
                else if (end[c] == "exit:99" || end[c] ~ /^unknown/) reason = "could not be set up"
                else if (index(events[c], start[c]) != 1) reason = "did not reach what it is about"
                else if (got[c] == want[c]) continue
                if (kind[c] == "control") whole("the control " c (reason ? " " reason : " is wrong") ": " got[c])
                else if (reason) print "NOT VALID " run " " c ": " reason ": " got[c]
                else print "NOT AS PREDICTED " run ": " got[c]
            }
        }' "$2" "$1.obs"
}

judge() # name, expected record; prints the verdict and succeeds only if everything is as predicted
{
    reason=$(check "$1" 64 "$2") && same=yes || same=no
    case $same,$reason in
        yes,*|*"observations differ"*) ;;
        *) echo "NOT VALID $1: $reason"; return 1 ;;
    esac
    [ "$(sed -n 2p "$1.out")" = "PROBE long-bits 64" ] || { echo "NOT VALID $1: long does not have 64 bits"; return 1; }
    [ "$(sed -n 3p "$1.out")" = "PROBE unwinding on" ] || { echo "NOT VALID $1: unwinding is not on"; return 1; }
    cases=$(compare_cases "$1" "$2")
    case $cases in
        *"NOT VALID $1: "*) echo "$cases" | grep "^NOT VALID"; echo "NOT VALID $1: no finding"; return 1 ;;
    esac
    [ -z "$cases" ] || { echo "$cases"; return 1; }
    [ $same = yes ] || { echo "NOT VALID $1: $reason"; return 1; }
    echo "pass $1: $OBSERVATIONS observations as predicted"
}

# A short program that only differs in noexcept and throw(). The second one has to compile.
ask_noexcept()
{
    cat > noexcept.cpp << 'END'
#ifdef WITH_NOEXCEPT
void promise() noexcept;
#else
void promise() throw();
#endif
END
    SOURCE=noexcept.cpp
    go_on
    if ! build throws.o amd64 -c; then
        cat throws.o.log; fail "noexcept: NOT VALID, the same program with throw() does not compile"
    elif go_on; build knows.o amd64 -c -DWITH_NOEXCEPT; then
        fail "noexcept: NOT AS PREDICTED, the compiler knows it"
    elif unknown_noexcept knows.o.log; then
        echo "pass noexcept: unknown to the compiler"
    else
        cat knows.o.log; fail "noexcept: NOT VALID, the build failed for another reason"
    fi
    SOURCE=ehstate.cpp
}

unknown_noexcept() # log; every error has to be in line 2 of noexcept.cpp, and one has to name the word
{
    tr -d '\r' < "$1" | egrep '(^|[ :])(fatal )?error ' > errors
    grep "'noexcept'" errors > /dev/null && [ -z "$(egrep -v '(^|[\\/])noexcept\.cpp\(2\) ?: error C[0-9]+: ?' errors)" ]
}

start "$1"
sed -n 's/^EHsc OBS /OBS /p' expected.txt > test.expected
all= OBSERVATIONS=5 kind='control ' builds=EHsc
[ ! -f "$here/all-cases" ] || { all=all OBSERVATIONS=13 kind= builds='EHsc EHsc-O'; }
grep "^OBS $kind" test.expected > run.expected
for name in $builds; do
    [ $name = EHsc ] && option='' || option=-O
    build_listed $name $option
    built=$?
    commands_of $name
    [ $built -eq 0 ] || { cat $name.log; fail "$name: build"; continue; }
    confirm_model $name || { fail "$name: not started"; continue; }
    go_on
    run $name $all
    echo "=== $name"; cat $name.out
    judge $name run.expected || fail "$name: see above"
done
[ -z "$all" ] || ask_noexcept

# Every damaged run starts as a copy of a perfect one: the predicted record, with the log and the listing of the real build.
# The carriage returns are taken out, because sed of SUA keeps them, and "$" in a command for it would then not match.
echo "=== self-tests"
go_on
confirm_model EHsc > /dev/null || give_up "self-tests skipped"
OBSERVATIONS=13
{
    echo "PROBE pointer-bits 64"; echo "PROBE long-bits 64"; echo "PROBE unwinding on"; cat test.expected; echo "PROBE finished"
} > perfect.out
echo 0 > perfect.status
for type in log asm; do tr -d '\r' < EHsc.$type > perfect.$type || give_up "cannot copy the build"; done
confirm_model perfect && judge perfect test.expected || fail "self-test: a perfect run was rejected"

damage() # command for sed, file type
{
    for type in out status log asm; do cp perfect.$type bad.$type || give_up "cannot copy"; done
    sed "$1" perfect.$2 > bad.$2
    cmp -s perfect.$2 bad.$2 && fail "self-test: nothing was damaged by $1"
}

reject() # beginning of the verdict; the check that has to give it
{
    if answer=$(${2:-judge} bad test.expected); then
        fail "self-test: accepted, expected '$1'"
    else
        case $answer in
            "$1"*) echo "pass self-test: $1" ;;
            *) fail "self-test: expected '$1', got '$answer'" ;;
        esac
    fi
}

no_model() { reject "MODEL NOT CONFIRMED bad: found UNKNOWN, $1" confirm_model; } # reason

twice=$(grep ' uncaught-default ' test.expected)
damage '/ throw-spec /d' out;                       reject "NOT VALID bad: no line for throw-spec"
damage "s/^OBS .* throw-spec .*/$twice/" out;       reject "NOT VALID bad: more than one line for uncaught-default"
damage 's/ fault reading.*/ fault reading signal:7/' out;    reject "NOT VALID bad: the control fault is wrong"
damage 's/ fault reading.*/ fault reading signal:7/; s/ uncaught-default .*/ uncaught-default thrown signal:6/' out
case $(judge bad test.expected) in
    *"NOT AS PREDICTED"*) fail "self-test: a finding in a run with a wrong control" ;;
    *) echo "pass self-test: no finding in a run with a wrong control" ;;
esac
damage 's/ fault reading.*/ fault reading hung/' out;        reject "NOT VALID bad: the control fault ran into its time limit"
damage 's/ uncaught-thread .*/ uncaught-thread cannot-create-thread exit:99/' out
reject "NOT VALID bad uncaught-thread: could not be set up"
damage 's/\( uncaught-default .*\) .*/\1 hung/' out;         reject "NOT VALID bad uncaught-default: ran into its time limit"
damage 's/\( uncaught-default .*\) .*/\1 signal:14/' out;    reject "NOT VALID bad uncaught-default: ran into its time limit"
damage 's/\( uncaught-default .*\) .*/\1 signal:6/' out;     reject "NOT AS PREDICTED bad: OBS question uncaught-default"
damage 's/\( uncaught-thread \)thrown/\1nothing/' out
reject "NOT VALID bad uncaught-thread: did not reach what it is about"
damage 's/thrown+thrown-again+handler-ran exit:handler-ran/thrown signal:7/' out
reject "NOT VALID bad throw-in-destructor: did not reach what it is about"
damage 's/question uncaught-thread/control uncaught-thread/' out
reject "NOT VALID bad: unexpected line: OBS control uncaught-thread"
damage 's/\( uncaught-default .*\) .*/\1 signal:bogus/' out
reject "NOT VALID bad: unexpected line: OBS question uncaught-default"
damage 's/ uncaught-default .*/ uncaught-default thrown exit:handler-ran/' out
reject "NOT VALID bad: unexpected line: OBS question uncaught-default"
damage '$d' out;                                    reject "NOT VALID bad: bad: did not finish"
damage 's/0/2/' status;                             reject "NOT VALID bad: bad: exit status 2"
damage 's/long-bits 64/long-bits 32/' out;          reject "NOT VALID bad: long does not have 64 bits"
damage 's/unwinding on/unwinding off/' out;         reject "NOT VALID bad: unwinding is not on"
damage 's/.*//' asm;                                no_model "the listing has unexpected tables"
damage 's/019930522H/019930521H/' asm;              no_model "the listing has unexpected tables"
damage 's/0[1357]H$/00H/' asm;                      no_model "the command has /EHsc, but the listing says: EHa"
damage 's/^\(.cppxdata.?\)catch_all@/\1catch_int@/' asm;             no_model "the listing has unexpected tables"
damage 's/^\(.cppxdata.?\)call_with_bomb@/\1call_with_guard@/' asm;  no_model "the listing has unexpected tables"
missing="the command has no /EHsc, but the listing says: EHsc"
damage 's/ \/EHsc / /' log;                                          no_model "$missing"
damage '/cl\.exe/{s/ \/EHsc / /;p;s/.*/echo \/EHsc/;}' log;           no_model "$missing"
damage 's/ \/EHsc / /; s/link\.exe /link.exe \/EHsc /' log;          no_model "$missing"
damage '/cl\.exe/{s/ \/EHsc / /;s/$/; echo \/EHsc/;}' log;           no_model "$missing"
for before in echo printf '\/bin\/echo' 'echo \/EHsc' 'CL=x'; do
    damage "/cl\\.exe/s/^/$before /" log;                            no_model "not exactly one command"
done
damage 's/^.*\/cl\.exe /echo cl.exe /' log;                         no_model "not exactly one command"
damage 's/^.*\/cl\.exe /\/other\/cl.exe /' log;                     no_model "not exactly one command"
damage 's/ \/c / \/c \/EHa /' log;                  no_model "the command has /EHa, but the listing says: EHsc"
damage 's/ \/c / \/c "\/EHa" /' log;                no_model "the command has /EHa, but the listing says: EHsc"
tab=$(echo x | tr x '\t')
damage "s/ \/c / \/c$tab\/EHa$tab/" log;             no_model "the command has /EHa, but the listing says: EHsc"
damage 's/ \/c / \/c @more /' log;                  no_model "the command has @more, but the listing says: EHsc"
damage '/cl\.exe/{p;s/cl\.exe .*/CL.EXE \/c \/EHa ehstate.cpp/;}' log;  no_model "not exactly one command"
damage '/cl\.exe/{p;s/cl\.exe .*/CL.EXE \/EHa ehstate.cpp/;}' log;      no_model "not exactly one command"
damage "\$s/\$/ D9025 : overriding/" log;           no_model "the compiler complained about an option"

good_vc=$VC; VC=/nonexistent
if build broken amd64; then fail "self-test: a build without a compiler succeeded"; else echo "pass self-test: failed build"; fi
VC=$good_vc
if [ "$all" ]; then
    echo "other.h(2) : error C2146: syntax error : missing ';' before identifier 'noexcept'" > other.log
    unknown_noexcept other.log && fail "self-test: an error in another file was accepted" || echo "pass self-test: error in another file"
    build_listed wrong -DWRONG_RECORD && confirm_model wrong && go_on && run wrong all || give_up "self-test: no program with a wrong record"
    case $(judge wrong test.expected) in
        "NOT VALID wrong: the control catch-int is wrong"*) echo "pass self-test: a program with a wrong record" ;;
        *) fail "self-test: a program with a wrong record" ;;
    esac
fi
finish
