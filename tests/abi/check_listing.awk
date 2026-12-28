# Checks that a "dumpbin /disasm" listing of abi_calls.c is complete.
#
# usage: awk -v prefix=PREFIX -f check_listing.awk \
#            part=symbols SYMBOLS part=text TEXT part=bytes LISTING
#
# SYMBOLS and TEXT are the outputs of "dumpbin /symbols" and "dumpbin
# /disasm:nobytes" for the same object. PREFIX is what the compiler puts before
# C names: "_" for x86, nothing for x64. Each function has its own section, so
# SYMBOLS gives its length. The listing must show every byte of all five
# functions, an instruction for all bytes, the same instructions as TEXT, all
# operands, and the calls whose arguments are studied. Prints each problem and
# exits with 1 if there is one. Whether the arguments are in the right places
# is for the reader of the listing to decide.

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
    if (part == "bytes" && name != "" && position != size[name])
        problem(name ": " position " of " size[name] " bytes listed")
    name = ""
}

# Enough for the instructions of these functions. An instruction that is not
# named here needs two operands.
function operand_count(mnemonic)
{
    if (mnemonic ~ /^(ret|nop|leave|cdq|cqo|cwde)$/) return 0
    if (mnemonic ~ /^(call|push|pop|neg|not|inc|dec|j[a-z]+|set[a-z]+)$/) return 1
    return 2
}

function is_complete(mnemonic, operands, parts, count, i)
{
    count = operands == "" ? 0 : split(operands, parts, ",")
    if (count != operand_count(mnemonic)) return 0
    for (i = 1; i <= count; i++) {
        if (parts[i] !~ /[]@0-9A-Za-z_]$/) return 0
        if (gsub(/\[/, "", parts[i]) != gsub(/\]/, "", parts[i])) return 0
    }
    return 1
}

BEGIN {
    count = split("receive_fixed call_fixed call_variadic return_eight return_sixteen", names, " ")
    for (n = 1; n <= count; n++) wanted[prefix names[n]] = 1
    target[prefix "call_fixed"] = prefix "fixed"
    target[prefix "call_variadic"] = prefix "variadic"
}

{ sub(/\r$/, "") }

# --- the symbol table
part == "symbols" && $1 == "Section" && $2 == "length" {
    sub(/,$/, "", $3)
    section_length[section] = hex($3)
}
part == "symbols" && $3 ~ /^SECT/ {
    section = $3
    if ($2 == "00000000" && $5 == "()" && $6 == "External") {
        size[$8] = section_length[section]
        if (!($8 in wanted)) problem($8 ": unexpected function in the object")
    }
}
part == "symbols" { next }

# --- the two listings
/^[^ ].*:$/ {
    end_function()
    name = substr($0, 1, length($0) - 1)
    position = 0
    row = 0
    if (!(name in wanted)) problem(name ": unexpected function in the listing")
    if ((part, name) in listed) problem(name ": listed twice")
    listed[part, name] = 1
    next
}
/^ *$/ { end_function(); next }
name == "" { next }
{
    # "row" is the number of bytes in the row above. An instruction goes on in
    # the next row only if its own row is full, with 6 bytes.
    has_address = $1 ~ /^[0-9A-F]+:$/
    above = row
    row = 0
    for (i = 1 + has_address; i <= NF && $i ~ /^[0-9A-F][0-9A-F]$/; i++) row++
    if (part == "bytes" && !has_address && i > NF) {
        if (above != 6) problem(name ": bytes without an instruction: " $0)
        position += row
        next
    }
    if (!has_address || $i !~ /^[a-z]/ || (part == "bytes") != (row > 0)) {
        problem(name ": unreadable line: " $0)
        next
    }
    operands = ""
    for (j = i + 1; j <= NF; j++) operands = operands $j
    if (!is_complete($i, operands)) problem(name ": incomplete instruction: " $0)
    if (part == "text") {
        text[name, $1] = $i " " operands
        expected[name]++
        next
    }
    if (hex(substr($1, 1, length($1) - 1)) != position)
        problem(name ": gap or overlap at byte " position)
    position = hex(substr($1, 1, length($1) - 1)) + row
    if (text[name, $1] != $i " " operands) problem(name ": differs from the listing without bytes: " $0)
    found[name]++
    if ($i == "call") {
        calls[name]++
        if (operands != target[name]) problem(name ": unexpected call: " $0)
    }
}

END {
    end_function()
    for (n = 1; n <= count; n++) {
        name = prefix names[n]
        if (size[name] + 0 == 0) problem(name ": no length in the symbol table")
        if (!(("text", name) in listed)) problem(name ": not in the listing without bytes")
        if (!(("bytes", name) in listed)) problem(name ": not listed")
        if (found[name] + 0 != expected[name] + 0)
            problem(name ": " found[name] + 0 " of " expected[name] + 0 " instructions listed")
        if (name in target && calls[name] != 1)
            problem(name ": expected one call of " target[name] ", found " calls[name] + 0)
    }
    exit problems > 0
}
