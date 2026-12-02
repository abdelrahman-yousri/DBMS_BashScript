#!/usr/bin/bash
# Shebang: run this script using Bash

# ---- Results the executor will read ----------------------------------------
PARSE_ERROR=""
PARSED_TYPE=""
PARSED_DB=""
PARSED_TABLE=""
PARSED_COLUMNS=()
PARSED_COLTYPES=()
PARSED_PK=""
PARSED_VALUES=()
PARSED_VALUE_TYPES=()
PARSED_SET_COLS=()
PARSED_SET_VALUES=()
PARSED_SET_TYPES=()
PARSED_HAS_WHERE=0
PARSED_WHERE_COL=""
PARSED_WHERE_OP=""
PARSED_WHERE_VALUE=""
PARSED_WHERE_TYPE=""

# ---- Scratch globals used by helpers ---------------------------------------
SPLIT_RESULT=()
LIT_VALUE=""
LIT_TYPE=""
KW_POS=-1
FIRST_WORD=""
REST_TEXT=""
NORMALIZED_TYPE=""

# Reset all PARSED_* variables before parsing a new statement
function reset_parsed {
    PARSE_ERROR=""
    PARSED_TYPE=""
    PARSED_DB=""
    PARSED_TABLE=""
    PARSED_COLUMNS=()
    PARSED_COLTYPES=()
    PARSED_PK=""
    PARSED_VALUES=()
    PARSED_VALUE_TYPES=()
    PARSED_SET_COLS=()
    PARSED_SET_VALUES=()
    PARSED_SET_TYPES=()
    PARSED_HAS_WHERE=0
    PARSED_WHERE_COL=""
    PARSED_WHERE_OP=""
    PARSED_WHERE_VALUE=""
    PARSED_WHERE_TYPE=""
}

# Record an error message and return failure status 1
function parse_fail {
    PARSE_ERROR="$1"
    return 1
}

# Check that a name starts with a letter or underscore and uses letters/digits/_
function is_ident_name {
    local name="$1"
    local len i ch
    if [ -z "$name" ]; then
        return 1
    fi

    len=${#name}
    i=0
    while [ $i -lt $len ]
    do
        ch="${name:$i:1}"
        if [ $i -eq 0 ]; then
            case "$ch" in
                [a-zA-Z_]*) ;;
                *) return 1 ;;
            esac
        else
            case "$ch" in
                [a-zA-Z0-9_]*) ;;
                *) return 1 ;;
            esac
        fi
        i=$((i + 1))
    done

    return 0
}

# Split text into FIRST_WORD and REST_TEXT without globbing '*' or collapsing quoted spaces
function split_first_word {
    local text len i ch
    trim "$1"
    text="$TRIMMED"
    FIRST_WORD=""
    REST_TEXT=""

    if [ -z "$text" ]; then
        return 1
    fi

    len=${#text}
    i=0
    while [ $i -lt $len ]
    do
        ch="${text:$i:1}"
        if [ "$ch" = " " ] || [ "$ch" = "	" ]; then
            break
        fi
        FIRST_WORD="$FIRST_WORD$ch"
        i=$((i + 1))
    done

    trim "${text:$i}"
    REST_TEXT="$TRIMMED"
    return 0
}

# Split comma-separated items outside single quotes
function split_values {
    local input="$1"
    local i ch cur in_q len
    SPLIT_RESULT=()
    cur=""
    in_q=0
    len=${#input}

    i=0
    while [ $i -lt $len ]
    do
        ch="${input:$i:1}"
        if [ "$ch" = "'" ]; then
            toggle_quote
            cur="$cur$ch"
        elif [ "$ch" = "," ] && [ $in_q -eq 0 ]; then
            trim "$cur"
            if [ -z "$TRIMMED" ]; then
                return 1
            fi
            SPLIT_RESULT+=("$TRIMMED")
            cur=""
        else
            cur="$cur$ch"
        fi
        i=$((i + 1))
    done

    if [ $in_q -ne 0 ]; then
        return 1
    fi

    trim "$cur"
    if [ -z "$TRIMMED" ]; then
        return 1
    fi
    SPLIT_RESULT+=("$TRIMMED")
    return 0
}

# Check if text is a plain single-quoted string with no inner single quotes or '|'
function parse_string_literal {
    local t="$1"
    local len i ch body
    len=${#t}

    if [ $len -lt 2 ]; then
        return 1
    fi
    if [ "${t:0:1}" != "'" ] || [ "${t:$len-1:1}" != "'" ]; then
        return 1
    fi

    body=""
    i=1
    while [ $i -lt $((len - 1)) ]
    do
        ch="${t:$i:1}"
        if [ "$ch" = "'" ] || [ "$ch" = "|" ]; then
            return 1
        fi
        body="$body$ch"
        i=$((i + 1))
    done

    LIT_VALUE="$body"
    LIT_TYPE="STRING"
    return 0
}

# Check if text is a whole integer (e.g. 25 or -10)
function parse_number_literal {
    local t="$1"
    local len i ch digit_seen
    len=${#t}
    if [ $len -eq 0 ]; then
        return 1
    fi

    i=0
    digit_seen=0
    while [ $i -lt $len ]
    do
        ch="${t:$i:1}"
        if [ $i -eq 0 ] && [ "$ch" = "-" ]; then
            i=$((i + 1))
            continue
        fi
        case "$ch" in
            [0-9]*)
                digit_seen=1
                ;;
            *)
                return 1
                ;;
        esac
        i=$((i + 1))
    done

    if [ $digit_seen -eq 0 ]; then
        return 1
    fi

    LIT_VALUE="$t"
    LIT_TYPE="NUMBER"
    return 0
}

# Parse a literal value ('string' or integer) into LIT_VALUE and LIT_TYPE
function parse_literal {
    local t
    trim "$1"
    t="$TRIMMED"
    LIT_VALUE=""
    LIT_TYPE=""

    if parse_string_literal "$t"; then
        return 0
    fi

    if parse_number_literal "$t"; then
        return 0
    fi

    return 1
}

# Find a whole keyword (FROM or WHERE) outside single quotes, setting KW_POS
function find_keyword {
    local text="$1"
    local kw="$2"
    local len klen i ch in_q seg prev next
    len=${#text}
    klen=${#kw}
    KW_POS=-1
    in_q=0

    if [ $klen -eq 0 ] || [ $len -lt $klen ]; then
        return 1
    fi

    i=0
    while [ $i -le $((len - klen)) ]
    do
        ch="${text:$i:1}"
        if [ "$ch" = "'" ]; then
            toggle_quote
            i=$((i + 1))
            continue
        fi

        if [ $in_q -eq 1 ]; then
            i=$((i + 1))
            continue
        fi

        seg="${text:$i:$klen}"
        case "$seg" in
            [fF][rR][oO][mM] | [wW][hH][eE][rR][eE])
                ;;
            *)
                i=$((i + 1))
                continue
                ;;
        esac

        # Make sure the keyword matches what we asked for (case-insensitive)
        case "$kw:$seg" in
            [fF][rR][oO][mM]:[fF][rR][oO][mM] | [wW][hH][eE][rR][eE]:[wW][hH][eE][rR][eE])
                ;;
            *)
                i=$((i + 1))
                continue
                ;;
        esac

        prev=""
        if [ $i -gt 0 ]; then
            prev="${text:$((i - 1)):1}"
        fi

        next=""
        if [ $((i + klen)) -lt $len ]; then
            next="${text:$((i + klen)):1}"
        fi

        if [ -z "$prev" ] || [ "$prev" = " " ] || [ "$prev" = "	" ]; then
            if [ -z "$next" ] || [ "$next" = " " ] || [ "$next" = "	" ]; then
                KW_POS=$i
                return 0
            fi
        fi

        i=$((i + 1))
    done

    return 1
}

# Split "<left> = <right>" outside single quotes; sets LEFT_SIDE and RIGHT_SIDE
function split_on_equals {
    local text="$1"
    local len i ch in_q eq_pos
    LEFT_SIDE=""
    RIGHT_SIDE=""
    len=${#text}
    in_q=0
    eq_pos=-1

    i=0
    while [ $i -lt $len ]
    do
        ch="${text:$i:1}"
        if [ "$ch" = "'" ]; then
            toggle_quote
        elif [ $in_q -eq 0 ] && [ "$ch" = "=" ]; then
            eq_pos=$i
            break
        fi
        i=$((i + 1))
    done

    if [ $in_q -ne 0 ] || [ $eq_pos -le 0 ]; then
        return 1
    fi

    trim "${text:0:$eq_pos}"
    LEFT_SIDE="$TRIMMED"
    trim "${text:$((eq_pos + 1))}"
    RIGHT_SIDE="$TRIMMED"
    return 0
}

# Parse a single equality condition: <column> = <value>
function parse_where {
    local cond col val
    trim "$1"
    cond="$TRIMMED"

    if ! split_on_equals "$cond"; then
        parse_fail "Syntax error in WHERE: expected <column> = <value>"
        return 1
    fi

    col="$LEFT_SIDE"
    val="$RIGHT_SIDE"

    if ! is_ident_name "$col" || ! parse_literal "$val"; then
        parse_fail "Syntax error in WHERE: expected <column> = <value>"
        return 1
    fi

    PARSED_HAS_WHERE=1
    PARSED_WHERE_COL="$col"
    PARSED_WHERE_OP="="
    PARSED_WHERE_VALUE="$LIT_VALUE"
    PARSED_WHERE_TYPE="$LIT_TYPE"
    return 0
}

# Parse "<table> [WHERE <col> = <val>]" for SELECT and DELETE
function parse_table_and_where {
    local text where_part
    trim "$1"
    text="$TRIMMED"

    if [ -z "$text" ]; then
        parse_fail "Syntax error: expected a table name."
        return 1
    fi

    if find_keyword "$text" "where"; then
        trim "${text:0:$KW_POS}"
        PARSED_TABLE="$TRIMMED"
        where_part="${text:$((KW_POS + 5))}"
        if ! is_ident_name "$PARSED_TABLE"; then
            parse_fail "Syntax error: invalid table name."
            return 1
        fi
        parse_where "$where_part"
        return $?
    fi

    if ! is_ident_name "$text"; then
        parse_fail "Syntax error: invalid table name."
        return 1
    fi

    PARSED_TABLE="$text"
    return 0
}

# Parse CREATE DATABASE <name>
function parse_create_database {
    local rest
    split_first_word "$1"
    split_first_word "$REST_TEXT"
    rest="$REST_TEXT"

    if ! is_ident_name "$rest"; then
        parse_fail "Syntax error: expected CREATE DATABASE <name>"
        return 1
    fi

    PARSED_TYPE="CREATE_DATABASE"
    PARSED_DB="$rest"
    return 0
}

# Parse DROP DATABASE <name>
function parse_drop_database {
    local rest
    split_first_word "$1"
    split_first_word "$REST_TEXT"
    rest="$REST_TEXT"

    if ! is_ident_name "$rest"; then
        parse_fail "Syntax error: expected DROP DATABASE <name>"
        return 1
    fi

    PARSED_TYPE="DROP_DATABASE"
    PARSED_DB="$rest"
    return 0
}

# Parse USE <database name>
function parse_use {
    split_first_word "$1"
    if ! is_ident_name "$REST_TEXT"; then
        parse_fail "Syntax error: expected USE <database name>"
        return 1
    fi

    PARSED_TYPE="USE_DATABASE"
    PARSED_DB="$REST_TEXT"
    return 0
}

# Parse SHOW|LIST DATABASES|TABLES
function parse_list {
    local kw2 extra
    split_first_word "$1"
    split_first_word "$REST_TEXT"
    kw2="$FIRST_WORD"
    extra="$REST_TEXT"

    if [ -n "$extra" ]; then
        parse_fail "Syntax error: expected SHOW DATABASES or SHOW TABLES"
        return 1
    fi

    case "$kw2" in
        [dD][aA][tT][aA][bB][aA][sS][eE][sS])
            PARSED_TYPE="LIST_DATABASES"
            return 0
            ;;
        [tT][aA][bB][lL][eE][sS])
            PARSED_TYPE="LIST_TABLES"
            return 0
            ;;
        *)
            parse_fail "Syntax error: expected SHOW DATABASES or SHOW TABLES"
            return 1
            ;;
    esac
}

# Parse DROP TABLE <name>
function parse_drop_table {
    local rest
    split_first_word "$1"
    split_first_word "$REST_TEXT"
    rest="$REST_TEXT"

    if ! is_ident_name "$rest"; then
        parse_fail "Syntax error: expected DROP TABLE <name>"
        return 1
    fi

    PARSED_TYPE="DROP_TABLE"
    PARSED_TABLE="$rest"
    return 0
}

# Validate column datatype: only exact 'int' or 'varchar' allowed
function normalize_column_type {
    local raw
    trim "$1"
    raw="$TRIMMED"
    NORMALIZED_TYPE=""

    case "$raw" in
        [iI][nN][tT])
            NORMALIZED_TYPE="int"
            return 0
            ;;
        [vV][aA][rR][cC][hH][aA][rR])
            NORMALIZED_TYPE="varchar"
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Strip trailing "PRIMARY KEY" (case-insensitive) separated by space or tab
function strip_primary_key {
    local text="$1"
    local len i ch prev_ch suffix
    HAS_PK=0
    CLEAN_COL_DEF="$text"
    len=${#text}

    if [ $len -lt 12 ]; then
        return 0
    fi

    suffix="${text:$((len - 11)):11}"
    case "$suffix" in
        [pP][rR][iI][mM][aA][rR][yY][[:space:]][kK][eE][yY]*) ;;
    esac

    # Check last 11 characters match "primary key" case-insensitively
    local s11
    s11="${text:$((len - 11)):11}"
    case "$s11" in
        [pP][rR][iI][mM][aA][rR][yY][ 	][kK][eE][yY])
            if [ $len -gt 11 ]; then
                prev_ch="${text:$((len - 12)):1}"
                if [ "$prev_ch" = " " ] || [ "$prev_ch" = "	" ]; then
                    HAS_PK=1
                    i=$((len - 12))
                    while [ $i -ge 0 ]
                    do
                        ch="${text:$i:1}"
                        if [ "$ch" != " " ] && [ "$ch" != "	" ]; then
                            break
                        fi
                        i=$((i - 1))
                    done
                    if [ $i -ge 0 ]; then
                        CLEAN_COL_DEF="${text:0:$((i + 1))}"
                    else
                        CLEAN_COL_DEF=""
                    fi
                fi
            fi
            ;;
    esac
}

# Parse one column definition inside CREATE TABLE (...)
function parse_column_def {
    local item name type_part
    trim "$1"
    item="$TRIMMED"

    strip_primary_key "$item"
    item="$CLEAN_COL_DEF"

    split_first_word "$item"
    name="$FIRST_WORD"
    type_part="$REST_TEXT"

    if ! is_ident_name "$name" || ! normalize_column_type "$type_part"; then
        return 1
    fi

    if [ $HAS_PK -eq 1 ]; then
        if [ -n "$PARSED_PK" ]; then
            return 1
        fi
        PARSED_PK="$name"
    fi

    PARSED_COLUMNS+=("$name")
    PARSED_COLTYPES+=("$NORMALIZED_TYPE")
    return 0
}

# Extract outer "(...)" from text by scanning characters; sets INNER_PARENS and PREFIX_TEXT
function extract_outer_parens {
    local text="$1"
    local len i ch open_pos close_pos
    INNER_PARENS=""
    PREFIX_TEXT=""
    len=${#text}
    open_pos=-1
    close_pos=-1

    i=0
    while [ $i -lt $len ]
    do
        ch="${text:$i:1}"
        if [ "$ch" = "(" ] && [ $open_pos -lt 0 ]; then
            open_pos=$i
        elif [ "$ch" = ")" ]; then
            close_pos=$i
        fi
        i=$((i + 1))
    done

    if [ $open_pos -le 0 ] || [ $close_pos -le $open_pos ]; then
        return 1
    fi

    # Ensure nothing non-whitespace follows the closing ')'
    if [ $close_pos -lt $((len - 1)) ]; then
        trim "${text:$((close_pos + 1))}"
        if [ -n "$TRIMMED" ]; then
            return 1
        fi
    fi

    trim "${text:0:$open_pos}"
    PREFIX_TEXT="$TRIMMED"
    INNER_PARENS="${text:$((open_pos + 1)):$((close_pos - open_pos - 1))}"
    return 0
}

# Parse CREATE TABLE <name> (<col> <type> [PRIMARY KEY], ...)
function parse_create_table {
    local stmt after tname body item
    trim "$1"
    stmt="$TRIMMED"

    # Skip "CREATE" and "TABLE"
    split_first_word "$stmt"
    split_first_word "$REST_TEXT"
    after="$REST_TEXT"

    if ! extract_outer_parens "$after"; then
        parse_fail "Syntax error: expected CREATE TABLE <name> (<col> <type> [PRIMARY KEY], ...)"
        return 1
    fi

    tname="$PREFIX_TEXT"
    body="$INNER_PARENS"

    if ! is_ident_name "$tname"; then
        parse_fail "Syntax error: expected CREATE TABLE <name> (<col> <type> [PRIMARY KEY], ...)"
        return 1
    fi

    if ! split_values "$body"; then
        parse_fail "Syntax error: expected CREATE TABLE <name> (<col> <type> [PRIMARY KEY], ...)"
        return 1
    fi

    PARSED_TABLE="$tname"
    for item in "${SPLIT_RESULT[@]}"
    do
        if ! parse_column_def "$item"; then
            parse_fail "Syntax error: expected CREATE TABLE <name> (<col> <type> [PRIMARY KEY], ...)"
            return 1
        fi
    done

    PARSED_TYPE="CREATE_TABLE"
    return 0
}

# Parse INSERT INTO <table> VALUES (<value>, ...)
function parse_insert {
    local stmt after tname vals_part body item
    trim "$1"
    stmt="$TRIMMED"

    # Skip "INSERT" and "INTO"
    split_first_word "$stmt"
    split_first_word "$REST_TEXT"
    after="$REST_TEXT"

    split_first_word "$after"
    tname="$FIRST_WORD"
    after="$REST_TEXT"

    if ! is_ident_name "$tname"; then
        parse_fail "Syntax error: expected INSERT INTO <table> VALUES (<value>, ...)"
        return 1
    fi

    if ! extract_outer_parens "$after"; then
        parse_fail "Syntax error: expected INSERT INTO <table> VALUES (<value>, ...)"
        return 1
    fi

    vals_part="$PREFIX_TEXT"
    body="$INNER_PARENS"

    case "$vals_part" in
        [vV][aA][lL][uU][eE][sS]) ;;
        *)
            parse_fail "Syntax error: expected INSERT INTO <table> VALUES (<value>, ...)"
            return 1
            ;;
    esac

    if ! split_values "$body"; then
        parse_fail "Syntax error: expected INSERT INTO <table> VALUES (<value>, ...)"
        return 1
    fi

    PARSED_TABLE="$tname"
    for item in "${SPLIT_RESULT[@]}"
    do
        if ! parse_literal "$item"; then
            parse_fail "Syntax error: invalid value '$item' in VALUES."
            return 1
        fi
        PARSED_VALUES+=("$LIT_VALUE")
        PARSED_VALUE_TYPES+=("$LIT_TYPE")
    done

    PARSED_TYPE="INSERT"
    return 0
}

# Parse SELECT <col>, ... | * FROM <table> [WHERE <col> = <val>]
function parse_select {
    local stmt rest cols_text after item
    trim "$1"
    stmt="$TRIMMED"

    split_first_word "$stmt"
    rest="$REST_TEXT"

    if ! find_keyword "$rest" "from"; then
        parse_fail "Syntax error: expected SELECT <columns | *> FROM <table> [WHERE ...]"
        return 1
    fi

    trim "${rest:0:$KW_POS}"
    cols_text="$TRIMMED"
    trim "${rest:$((KW_POS + 4))}"
    after="$TRIMMED"

    if ! split_values "$cols_text"; then
        parse_fail "Syntax error: expected SELECT <columns | *> FROM <table> [WHERE ...]"
        return 1
    fi

    if [ "${SPLIT_RESULT[0]}" = "*" ]; then
        if [ ${#SPLIT_RESULT[@]} -ne 1 ]; then
            parse_fail "Syntax error: expected SELECT <columns | *> FROM <table> [WHERE ...]"
            return 1
        fi
    else
        for item in "${SPLIT_RESULT[@]}"
        do
            if ! is_ident_name "$item"; then
                parse_fail "Syntax error: invalid column '$item'."
                return 1
            fi
        done
    fi

    PARSED_COLUMNS=("${SPLIT_RESULT[@]}")

    if ! parse_table_and_where "$after"; then
        return 1
    fi

    PARSED_TYPE="SELECT"
    return 0
}

# Parse UPDATE <table> SET <col> = <val> [WHERE <col> = <val>]
function parse_update {
    local stmt rest assign_text cond col val
    trim "$1"
    stmt="$TRIMMED"

    split_first_word "$stmt"
    rest="$REST_TEXT"

    split_first_word "$rest"
    PARSED_TABLE="$FIRST_WORD"
    rest="$REST_TEXT"

    if ! is_ident_name "$PARSED_TABLE"; then
        parse_fail "Syntax error: expected UPDATE <table> SET <col> = <val> [WHERE ...]"
        return 1
    fi

    split_first_word "$rest"
    case "$FIRST_WORD" in
        [sS][eE][tT]) ;;
        *)
            parse_fail "Syntax error: expected UPDATE <table> SET <col> = <val> [WHERE ...]"
            return 1
            ;;
    esac

    rest="$REST_TEXT"
    if find_keyword "$rest" "where"; then
        assign_text="${rest:0:$KW_POS}"
        cond="${rest:$((KW_POS + 5))}"
        if ! parse_where "$cond"; then
            return 1
        fi
    else
        assign_text="$rest"
    fi

    if ! split_on_equals "$assign_text"; then
        parse_fail "Syntax error: expected UPDATE <table> SET <col> = <val> [WHERE ...]"
        return 1
    fi

    col="$LEFT_SIDE"
    val="$RIGHT_SIDE"

    if ! is_ident_name "$col" || ! parse_literal "$val"; then
        parse_fail "Syntax error: expected UPDATE <table> SET <col> = <val> [WHERE ...]"
        return 1
    fi

    PARSED_SET_COLS+=("$col")
    PARSED_SET_VALUES+=("$LIT_VALUE")
    PARSED_SET_TYPES+=("$LIT_TYPE")

    PARSED_TYPE="UPDATE"
    return 0
}

# Parse DELETE FROM <table> [WHERE <col> = <val>]
function parse_delete {
    local stmt rest
    trim "$1"
    stmt="$TRIMMED"

    split_first_word "$stmt"
    rest="$REST_TEXT"

    split_first_word "$rest"
    case "$FIRST_WORD" in
        [fF][rR][oO][mM]) ;;
        *)
            parse_fail "Syntax error: expected DELETE FROM <table> [WHERE ...]"
            return 1
            ;;
    esac

    if ! parse_table_and_where "$REST_TEXT"; then
        return 1
    fi

    PARSED_TYPE="DELETE"
    return 0
}

# Classify statement and call the matching parser function
function parse_statement {
    local stmt w1 w2
    reset_parsed
    stmt="$1"

    if [ -z "$stmt" ]; then
        parse_fail "Empty statement."
        return 1
    fi

    split_first_word "$stmt"
    w1="$FIRST_WORD"
    split_first_word "$REST_TEXT"
    w2="$FIRST_WORD"

    case "$w1" in
        [cC][rR][eE][aA][tT][eE])
            case "$w2" in
                [dD][aA][tT][aA][bB][aA][sS][eE])
                    parse_create_database "$stmt"
                    return $?
                    ;;
                [tT][aA][bB][lL][eE])
                    parse_create_table "$stmt"
                    return $?
                    ;;
                *)
                    parse_fail "Syntax error: expected CREATE DATABASE or CREATE TABLE."
                    return 1
                    ;;
            esac
            ;;
        [dD][rR][oO][pP])
            case "$w2" in
                [dD][aA][tT][aA][bB][aA][sS][eE])
                    parse_drop_database "$stmt"
                    return $?
                    ;;
                [tT][aA][bB][lL][eE])
                    parse_drop_table "$stmt"
                    return $?
                    ;;
                *)
                    parse_fail "Syntax error: expected DROP DATABASE or DROP TABLE."
                    return 1
                    ;;
            esac
            ;;
        [uU][sS][eE])
            parse_use "$stmt"
            return $?
            ;;
        [sS][hH][oO][wW] | [lL][iI][sS][tT])
            parse_list "$stmt"
            return $?
            ;;
        [iI][nN][sS][eE][rR][tT])
            parse_insert "$stmt"
            return $?
            ;;
        [sS][eE][lL][eE][cC][tT])
            parse_select "$stmt"
            return $?
            ;;
        [uU][pP][dD][aA][tT][eE])
            parse_update "$stmt"
            return $?
            ;;
        [dD][eE][lL][eE][tT][eE])
            parse_delete "$stmt"
            return $?
            ;;
        *)
            parse_fail "Unknown statement '$w1'."
            return 1
            ;;
    esac
}

# Temporary display of what the parser understood
function print_parsed {
    local idx
    echo "Parsed:"
    echo "  type    : $PARSED_TYPE"
    if [ -n "$PARSED_DB" ]; then
        echo "  database: $PARSED_DB"
    fi
    if [ -n "$PARSED_TABLE" ]; then
        echo "  table   : $PARSED_TABLE"
    fi

    if [ "$PARSED_TYPE" = "CREATE_TABLE" ]; then
        idx=0
        for col in "${PARSED_COLUMNS[@]}"
        do
            if [ "$col" = "$PARSED_PK" ]; then
                echo "  column  : $col ${PARSED_COLTYPES[$idx]}  (PRIMARY KEY)"
            else
                echo "  column  : $col ${PARSED_COLTYPES[$idx]}"
            fi
            idx=$((idx + 1))
        done
    else
        for col in "${PARSED_COLUMNS[@]}"
        do
            echo "  column  : $col"
        done
    fi

    idx=0
    for val in "${PARSED_VALUES[@]}"
    do
        echo "  value   : [${PARSED_VALUE_TYPES[$idx]}] $val"
        idx=$((idx + 1))
    done

    idx=0
    for col in "${PARSED_SET_COLS[@]}"
    do
        echo "  set     : $col = [${PARSED_SET_TYPES[$idx]}] ${PARSED_SET_VALUES[$idx]}"
        idx=$((idx + 1))
    done

    if [ $PARSED_HAS_WHERE -eq 1 ]; then
        echo "  where   : $PARSED_WHERE_COL $PARSED_WHERE_OP [$PARSED_WHERE_TYPE] $PARSED_WHERE_VALUE"
    fi
}