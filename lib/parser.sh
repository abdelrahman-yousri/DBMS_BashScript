#!/usr/bin/bash
# Prevent direct execution or treating script arguments as SQL statements
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    echo "ERROR: parser.sh is a library and must be sourced by dbms.sh / repl.sh." >&2
    exit 1
fi

# ---- Results the executor will read ----------------------------------------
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

# Function for check if a word is a reserved SQL keyword (case-insensitive)
function is_reserved_keyword {
    case "$1" in
        [cC][rR][eE][aA][tT][eE] | [dD][aA][tT][aA][bB][aA][sS][eE] | [dD][aA][tT][aA][bB][aA][sS][eE][sS] | \
        [tT][aA][bB][lL][eE] | [tT][aA][bB][lL][eE][sS] | [dD][rR][oO][pP] | [uU][sS][eE] | \
        [sS][hH][oO][wW] | [lL][iI][sS][tT] | [iI][nN][sS][eE][rR][tT] | [iI][nN][tT][oO] | \
        [vV][aA][lL][uU][eE][sS] | [sS][eE][lL][eE][cC][tT] | [fF][rR][oO][mM] | \
        [wW][hH][eE][rR][eE] | [uU][pP][dD][aA][tT][eE] | [sS][eE][tT] | \
        [dD][eE][lL][eE][tT][eE] | [pP][rR][iI][mM][aA][rR][yY] | [kK][eE][yY] | \
        [iI][nN][tT] | [vV][aA][rR][cC][hH][aA][rR])
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Check that a name starts with a letter or underscore and uses letters/digits/_
function is_ident_name {
    local name="$1"
    local len i ch
    if [ -z "$name" ]; then
        return 1
    fi

    if is_reserved_keyword "$name"; then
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

# Parse a single WHERE condition: <column> <op> <value> (=, !=, <>, <, >, <=, >=)
function parse_where {
    local cond len i ch in_q op_pos op_len col op val
    trim "$1"
    cond="$TRIMMED"
    len=${#cond}
    in_q=0
    op_pos=-1
    op_len=0

    i=0
    while [ $i -lt $len ]
    do
        ch="${cond:$i:1}"
        if [ "$ch" = "'" ]; then
            toggle_quote
        elif [ $in_q -eq 0 ]; then
            if [ $((i + 1)) -lt $len ]; then
                case "${cond:$i:2}" in
                    "<=" | ">=" | "<>" | "!=")
                        op_pos=$i
                        op_len=2
                        break
                        ;;
                esac
            fi
            case "$ch" in
                "=" | "<" | ">")
                    op_pos=$i
                    op_len=1
                    break
                    ;;
            esac
        fi
        i=$((i + 1))
    done

    if [ $in_q -ne 0 ] || [ $op_pos -le 0 ]; then
        show_error "in WHERE: expected <column> <operator> <value>"
        return 1
    fi

    trim "${cond:0:$op_pos}"
    col="$TRIMMED"
    op="${cond:$op_pos:$op_len}"
    trim "${cond:$((op_pos + op_len))}"
    val="$TRIMMED"

    if ! is_ident_name "$col" || ! parse_literal "$val"; then
        show_error "in WHERE: expected <column> <operator> <value>"
        return 1
    fi

    if [ "$op" = "<>" ]; then
        op="!="
    fi

    PARSED_HAS_WHERE=1
    PARSED_WHERE_COL="$col"
    PARSED_WHERE_OP="$op"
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
        show_error "expected a table name."
        return 1
    fi

    if find_keyword "$text" "where"; then
        trim "${text:0:$KW_POS}"
        PARSED_TABLE="$TRIMMED"
        where_part="${text:$((KW_POS + 5))}"
        if ! is_ident_name "$PARSED_TABLE"; then
            show_error "invalid table name."
            return 1
        fi
        parse_where "$where_part"
        return $?
    fi

    if ! is_ident_name "$text"; then
        show_error "invalid table name."
        return 1
    fi

    PARSED_TABLE="$text"
    return 0
}

# Shared by CREATE DATABASE, DROP DATABASE and DROP TABLE: skip the first two words
# and check that the name left in REST_TEXT is valid ($2 is the error message)
function skip_two_words_and_check_name {
    split_first_word "$1"
    split_first_word "$REST_TEXT"

    if ! is_ident_name "$REST_TEXT"; then
        show_error "$2"
        return 1
    fi
    return 0
}

# Parse CREATE DATABASE <name>
function parse_create_database {
    if ! skip_two_words_and_check_name "$1" "expected CREATE DATABASE <name>"; then
        return 1
    fi

    PARSED_TYPE="CREATE_DATABASE"
    PARSED_DB="$REST_TEXT"
    return 0
}

# Parse DROP DATABASE <name>
function parse_drop_database {
    if ! skip_two_words_and_check_name "$1" "expected DROP DATABASE <name>"; then
        return 1
    fi

    PARSED_TYPE="DROP_DATABASE"
    PARSED_DB="$REST_TEXT"
    return 0
}

# Parse USE <database name>
function parse_use {
    split_first_word "$1"
    if ! is_ident_name "$REST_TEXT"; then
        show_error "expected USE <database name>"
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
        show_error "expected SHOW DATABASES or SHOW TABLES"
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
            show_error "expected SHOW DATABASES or SHOW TABLES"
            return 1
            ;;
    esac
}

# Parse DROP TABLE <name>
function parse_drop_table {
    if ! skip_two_words_and_check_name "$1" "expected DROP TABLE <name>"; then
        return 1
    fi

    PARSED_TYPE="DROP_TABLE"
    PARSED_TABLE="$REST_TEXT"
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
    local len i ch prev_ch s11
    HAS_PK=0
    CLEAN_COL_DEF="$text"
    len=${#text}

    if [ $len -lt 12 ]; then
        return 0
    fi

    s11="${text:$((len - 11)):11}"
    case "$s11" in
        [pP][rR][iI][mM][aA][rR][yY][\ \	][kK][eE][yY])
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
            ;;
    esac
}

# Parse one column definition inside CREATE TABLE (...)
function parse_column_def {
    local item name type_part existing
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

    for existing in "${PARSED_COLUMNS[@]}"
    do
        if [ "$existing" = "$name" ]; then
            return 1
        fi
    done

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

# Parse CREATE TABLE <name> (<col> <type (int or varchar)> [PRIMARY KEY], ...)
function parse_create_table {
    local after tname body item err
    err="expected CREATE TABLE <name> (<col> <type (int or varchar)> [PRIMARY KEY], ...)"

    # Skip "CREATE" and "TABLE"
    split_first_word "$1"
    split_first_word "$REST_TEXT"
    after="$REST_TEXT"

    if ! extract_outer_parens "$after"; then
        show_error "$err"
        return 1
    fi

    tname="$PREFIX_TEXT"
    body="$INNER_PARENS"

    if ! is_ident_name "$tname"; then
        show_error "$err"
        return 1
    fi

    PARSED_TABLE="$tname"

    if ! split_values "$body"; then
        show_error "$err"
        return 1
    fi

    for item in "${SPLIT_RESULT[@]}"
    do
        if ! parse_column_def "$item"; then
            show_error "$err"
            return 1
        fi
    done

    PARSED_TYPE="CREATE_TABLE"
    return 0
}

# Parse INSERT INTO <table> VALUES (<value>, ...)
function parse_insert {
    local after tname vals_part body item err i ch in_q
    err="expected INSERT INTO <table> VALUES (<value>, ...)"

    # Skip "INSERT" and verify "INTO"
    split_first_word "$1"
    split_first_word "$REST_TEXT"
    case "$FIRST_WORD" in
        [iI][nN][tT][oO]) ;;
        *)
            show_error "$err"
            return 1
            ;;
    esac
    after="$REST_TEXT"

    split_first_word "$after"
    tname="$FIRST_WORD"
    after="$REST_TEXT"

    if ! is_ident_name "$tname"; then
        show_error "$err"
        return 1
    fi

    if ! extract_outer_parens "$after"; then
        show_error "$err"
        return 1
    fi

    vals_part="$PREFIX_TEXT"
    body="$INNER_PARENS"

    case "$vals_part" in
        [vV][aA][lL][uU][eE][sS]) ;;
        *)
            show_error "$err"
            return 1
            ;;
    esac

    # Reject extra parentheses outside single quotes (such as multiple value rows)
    in_q=0
    i=0
    while [ $i -lt ${#body} ]
    do
        ch="${body:$i:1}"
        if [ "$ch" = "'" ]; then
            toggle_quote
        elif [ $in_q -eq 0 ]; then
            case "$ch" in
                "(" | ")")
                    show_error "make sure one row is inserted only"
                    return 1
                    ;;
            esac
        fi
        i=$((i + 1))
    done

    if ! split_values "$body"; then
        show_error "$err"
        return 1
    fi

    PARSED_TABLE="$tname"
    for item in "${SPLIT_RESULT[@]}"
    do
        if ! parse_literal "$item"; then
            show_error "invalid value '$item' in VALUES."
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
    local rest cols_text after item
    split_first_word "$1"
    rest="$REST_TEXT"

    if ! find_keyword "$rest" "from"; then
        show_error "expected SELECT <columns | *> FROM <table> [WHERE ...]"
        return 1
    fi

    trim "${rest:0:$KW_POS}"
    cols_text="$TRIMMED"
    trim "${rest:$((KW_POS + 4))}"
    after="$TRIMMED"

    if ! split_values "$cols_text"; then
        show_error "expected SELECT <columns | *> FROM <table> [WHERE ...]"
        return 1
    fi

    if [ "${SPLIT_RESULT[0]}" = "*" ]; then
        if [ ${#SPLIT_RESULT[@]} -ne 1 ]; then
            show_error "expected SELECT <columns | *> FROM <table> [WHERE ...]"
            return 1
        fi
    else
        for item in "${SPLIT_RESULT[@]}"
        do
            if ! is_ident_name "$item"; then
                show_error "invalid column '$item'."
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
    local rest assign_text cond col val
    split_first_word "$1"
    rest="$REST_TEXT"

    split_first_word "$rest"
    PARSED_TABLE="$FIRST_WORD"
    rest="$REST_TEXT"

    if ! is_ident_name "$PARSED_TABLE"; then
        show_error "expected UPDATE <table> SET <col> = <val> [WHERE ...]"
        return 1
    fi

    split_first_word "$rest"
    case "$FIRST_WORD" in
        [sS][eE][tT]) ;;
        *)
            show_error "expected UPDATE <table> SET <col> = <val> [WHERE ...]"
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
        show_error "expected UPDATE <table> SET <col> = <val> [WHERE ...]"
        return 1
    fi

    col="$LEFT_SIDE"
    val="$RIGHT_SIDE"

    if ! is_ident_name "$col" || ! parse_literal "$val"; then
        show_error "expected UPDATE <table> SET <col> = <val> [WHERE ...]"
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
    local rest
    split_first_word "$1"
    rest="$REST_TEXT"

    split_first_word "$rest"
    case "$FIRST_WORD" in
        [fF][rR][oO][mM]) ;;
        *)
            show_error "expected DELETE FROM <table> [WHERE ...]"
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
                    show_error "expected CREATE DATABASE or CREATE TABLE."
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
                    show_error "expected DROP DATABASE or DROP TABLE."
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
            show_error "Unknown statement '$w1'."
            return 1
            ;;
    esac
}