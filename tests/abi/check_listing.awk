# Checks that a "dumpbin /disasm" listing of abi_calls.c is complete.
#
# usage: awk -v prefix=PREFIX -f check_listing.awk SYMBOLS LISTING
#
# SYMBOLS is the output of "dumpbin /symbols" for the same object. PREFIX is
# what the compiler puts before C names: "_" for x86, nothing for x64. Each
# function has its own section, so SYMBOLS gives its length. The listing must
# show every byte of all five functions, an operand for each instruction that
# needs one, and the calls whose arguments are studied. Known gap, ABI-06: bare
# bytes in place of an instruction, and a missing second operand, still pass.
# Prints each problem and exits with 1 if there is one. Whether the arguments
# are in the right places is for the reader of the listing to decide.

function hex(text, value, i)
{
    value = 0
    for (i = 1; i <= length(text); i++)
        value = value * 16 + index("0123456789ABCDEF", substr(text, i, 1)) - 1
    return value
}

function problem(text)
{
    print text
    problems++
}

function end_function()
{
    if (name != "" && position != size[name])
        problem(name ": " position " of " size[name] " bytes listed")
    name = ""
}

BEGIN {
    count = split("receive_fixed call_fixed call_variadic return_eight return_sixteen", names, " ")
    for (i = 1; i <= count; i++) wanted[prefix names[i]] = 1
    target[prefix "call_fixed"] = prefix "fixed"
    target[prefix "call_variadic"] = prefix "variadic"
}

{ sub(/\r$/, "") }

# --- the symbol table
FNR == NR && $1 == "Section" && $2 == "length" {
    sub(/,$/, "", $3)
    section_length[section] = hex($3)
}
FNR == NR && $3 ~ /^SECT/ {
    section = $3
    if ($2 == "00000000" && $5 == "()" && $6 == "External") {
        size[$8] = section_length[section]
        if (!($8 in wanted)) problem($8 ": unexpected function in the object")
    }
}
FNR == NR { next }

# --- the listing
/^[^ ].*:$/ {
    end_function()
    name = substr($0, 1, length($0) - 1)
    position = 0
    if (!(name in wanted)) problem(name ": unexpected function in the listing")
    if (name in listed) problem(name ": listed twice")
    listed[name] = 1
    next
}
/^ *$/ { end_function(); next }
name == "" { next }
{
    first = 1
    if ($1 ~ /^[0-9A-F]+:$/) {
        if (hex(substr($1, 1, length($1) - 1)) != position)
            problem(name ": gap or overlap at byte " position)
        position = hex(substr($1, 1, length($1) - 1))
        first = 2
    }
    for (i = first; i <= NF && $i ~ /^[0-9A-F][0-9A-F]$/; i++) position++
    if (first == 1 && i > NF) next      # more bytes of the instruction above
    if (first == 1 || i == 2 || $i !~ /^[a-z]/) {
        problem(name ": unreadable line: " $0)
        next
    }
    operands = ""
    for (j = i + 1; j <= NF; j++) operands = operands $j
    text = operands
    if ($i ~ /^(ret|nop|leave|cdq|cqo|cwde)$/ && operands == "") next
    if (operands !~ /[]@0-9A-Za-z_]$/ || gsub(/\[/, "", text) != gsub(/\]/, "", text))
        problem(name ": incomplete instruction: " $0)
    if ($i == "call") {
        calls[name]++
        if (operands != target[name]) problem(name ": unexpected call: " $0)
    }
}

END {
    end_function()
    for (i = 1; i <= count; i++) {
        name = prefix names[i]
        if (!(name in size) || size[name] == 0) problem(name ": no length in the symbol table")
        if (!(name in listed)) problem(name ": not listed")
        if (name in target && calls[name] != 1) problem(name ": expected one call of " target[name] ", found " calls[name] + 0)
        name = ""
    }
    exit problems > 0
}
